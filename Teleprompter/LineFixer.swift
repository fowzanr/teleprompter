import AVFoundation

/// A sentence as it was spoken in a take, and roughly when it began.
struct SpokenLine: Codable, Equatable {
    let text: String
    var start: Double
}

/// Swaps one line of a take for a new recording of it. The result is a new file, the originals aren't changed.
enum LineFixer {
    enum FixError: Error { case differentPicture, exportFailed }

    struct Result {
        let duration: Double
        let lines: [SpokenLine]
    }

    /// Loudness is measured in steps this long, in seconds.
    static let step = 0.02
    /// A line is noted once its first word has been recognised, so the pause is always before that.
    private static let searchBefore = 1.4
    /// Kept on each side of the new line, so it doesn't sound clipped.
    private static let breath = 0.25

    static func fix(line index: Int, of lines: [SpokenLine], in original: URL, with clip: URL, to output: URL) async throws -> Result {
        let originalAsset = AVURLAsset(url: original)
        let clipAsset = AVURLAsset(url: clip)
        guard let oldPicture = try await originalAsset.loadTracks(withMediaType: .video).first,
              let newPicture = try await clipAsset.loadTracks(withMediaType: .video).first,
              try await oldPicture.load(.naturalSize) == newPicture.load(.naturalSize) else { throw FixError.differentPicture }

        let duration = try await originalAsset.load(.duration).seconds
        let cut = cutRange(line: index, of: lines, duration: duration, levels: try await loudness(of: originalAsset))
        let clipLength = try await clipAsset.load(.duration).seconds
        let speech = speechRange(in: try await loudness(of: clipAsset), duration: clipLength)

        let movie = AVMutableComposition()
        var joins: [Double] = []
        var length = 0.0
        for (asset, range) in [(originalAsset, 0..<cut.lowerBound), (clipAsset, speech), (originalAsset, cut.upperBound..<duration)]
        where range.upperBound - range.lowerBound > 0.05 {
            if length > 0 { joins.append(length) }
            try await movie.insertTimeRange(CMTimeRange(start: time(range.lowerBound), end: time(range.upperBound)), of: asset, at: time(length))
            length += range.upperBound - range.lowerBound
        }

        guard let export = AVAssetExportSession(asset: movie, presetName: AVAssetExportPresetHighestQuality) else { throw FixError.exportFailed }
        export.outputURL = output
        export.outputFileType = .mov
        export.audioMix = softened(joins, in: movie)
        await export.export()
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: output)
            throw export.error ?? FixError.exportFailed
        }

        var updated = lines
        updated[index].start = cut.lowerBound
        let shift = (speech.upperBound - speech.lowerBound) - (cut.upperBound - cut.lowerBound)
        for later in updated.indices where later > index { updated[later].start += shift }
        return Result(duration: length, lines: updated)
    }

    // MARK: Where to cut

    /// The part of the take to replace, from the pause before the line to the pause after it.
    static func cutRange(line index: Int, of lines: [SpokenLine], duration: Double, levels: [Float]) -> Range<Double> {
        func pause(before next: Int) -> Double {
            guard next > 0 else { return 0 }
            guard next < lines.count else { return duration }
            let noted = lines[next].start
            let following = next + 1 < lines.count ? lines[next + 1].start : duration
            let from = max(noted - searchBefore, lines[next - 1].start + 0.2)
            let to = min(noted, following - 0.1)
            return from < to ? quietMoment(in: levels, from: from, to: to) : noted
        }
        let start = pause(before: index)
        return start..<max(pause(before: index + 1), start + 0.1)
    }

    /// The middle of the longest quiet stretch.
    static func quietMoment(in levels: [Float], from: Double, to: Double) -> Double {
        let first = max(0, Int(from / step)), last = min(levels.count, Int(to / step))
        guard first < last else { return (from + to) / 2 }
        let part = levels[first..<last]
        let quiet = part.min()! + (part.max()! - part.min()!) * 0.1
        var best = first..<first, run = first
        for i in first...last where i == last || levels[i] > quiet {
            if i - run > best.count { best = run..<i }
            run = i + 1
        }
        return Double(best.lowerBound + best.upperBound) / 2 * step
    }

    /// Leaves out the silence and the tap on the stop button around the new line.
    static func speechRange(in levels: [Float], duration: Double) -> Range<Double> {
        let sorted = levels.sorted()
        guard sorted.count > 10 else { return 0..<duration }
        let floor = sorted[sorted.count / 10], loud = sorted[sorted.count * 95 / 100]
        let limit = floor + (loud - floor) * 0.1
        var start: Int?, end = 0, run = 0
        for (i, level) in levels.enumerated() {
            run = level > limit ? run + 1 : 0
            if run >= 5 { // a tenth of a second, longer than a tap
                if start == nil { start = i - run + 1 }
                end = i + 1
            }
        }
        guard let start else { return 0..<duration }
        return max(0, Double(start) * step - breath)..<min(duration, Double(end) * step + breath)
    }

    // MARK: Sound

    static func loudness(of asset: AVAsset) async throws -> [Float] {
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let rate = 16_000
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? FixError.exportFailed }

        let size = Int(Double(rate) * step)
        var levels: [Float] = [], sum: Float = 0, count = 0
        var isFirst = true
        while let buffer = output.copyNextSampleBuffer() {
            if isFirst {
                // Sound can begin slightly after the picture.
                let late = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
                levels = [Float](repeating: 0, count: max(0, Int(late / step)))
                isFirst = false
            }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var samples = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 2, destination: &samples)
            for sample in samples {
                let value = Float(sample) / 32_768
                sum += value * value
                count += 1
                if count == size {
                    levels.append((sum / Float(size)).squareRoot())
                    sum = 0
                    count = 0
                }
            }
        }
        return levels
    }

    /// Very short fades at each join, so the cuts don't click.
    private static func softened(_ joins: [Double], in movie: AVMutableComposition) -> AVAudioMix {
        let fade = 0.015
        let mix = AVMutableAudioMix()
        mix.inputParameters = movie.tracks(withMediaType: .audio).map { track in
            let volume = AVMutableAudioMixInputParameters(track: track)
            for join in joins {
                volume.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: time(join - fade), end: time(join)))
                volume.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: time(join), end: time(join + fade)))
            }
            return volume
        }
        return mix
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 6000) }
}
