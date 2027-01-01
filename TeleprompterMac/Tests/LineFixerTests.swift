import AVFoundation
import XCTest

/// Makes small videos with beeps in place of spoken lines, then swaps one.
final class LineFixerTests: XCTestCase {
    func testFixesALineInAWideTake() async throws { try await fixMiddleLine(width: 320, height: 180) }
    func testFixesALineInAVerticalTake() async throws { try await fixMiddleLine(width: 180, height: 320) }

    func testRefusesAClipOfAnotherShape() async throws {
        let take = try await movie(width: 320, height: 180, length: 3, beeps: [0.5..<2.5])
        let clip = try await movie(width: 180, height: 320, length: 2, beeps: [0.5..<1.5])
        do {
            _ = try await LineFixer.fix(line: 0, of: [SpokenLine(text: "One", start: 0)], in: take, with: clip, to: newFile())
            XCTFail("Expected an error")
        } catch LineFixer.FixError.differentPicture {}
    }

    private func fixMiddleLine(width: Int, height: Int) async throws {
        let take = try await movie(width: width, height: height, length: 7, beeps: [0.5..<2, 3..<4, 5..<6.5])
        let clip = try await movie(width: width, height: height, length: 4, beeps: [1..<3])
        let lines = [SpokenLine(text: "One", start: 0), SpokenLine(text: "Two", start: 3.2), SpokenLine(text: "Three", start: 5.2)]
        let output = newFile()
        let result = try await LineFixer.fix(line: 1, of: lines, in: take, with: clip, to: output)

        // Cut at about 2.5 and 4.5 s, and the new line lasts 2.5 s including its breaths.
        XCTAssertEqual(result.duration, 7.5, accuracy: 0.3)
        XCTAssertEqual(result.lines.map(\.text), ["One", "Two", "Three"])
        XCTAssertEqual(result.lines[1].start, 2.5, accuracy: 0.2)
        XCTAssertEqual(result.lines[2].start, 5.7, accuracy: 0.3)
        let track = try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first
        let size = try await XCTUnwrap(track).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: width, height: height))
    }

    private func newFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func movie(width: Int, height: Int, length: Double, beeps: [Range<Double>]) async throws -> URL {
        let url = newFile()
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
        ])
        // Otherwise the writer makes picture and sound wait for each other.
        video.expectsMediaDataInRealTime = true
        audio.expectsMediaDataInRealTime = true
        writer.add(video)
        writer.add(audio)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        var image: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &image)
        let format = try AVAudioFormat(settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]).unwrapped()
        for part in 0..<Int(length * 10) {
            for frame in 0..<3 {
                while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
                pixels.append(image!, withPresentationTime: CMTime(value: CMTimeValue(part * 3 + frame), timescale: 30))
            }
            let samples: [Int16] = (0..<4410).map { index in
                let moment = Double(part * 4410 + index) / 44_100
                return beeps.contains { $0.contains(moment) } ? Int16(12_000 * sin(moment * 2 * .pi * 440)) : 0
            }
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: 8820, blockAllocator: nil,
                                               customBlockSource: nil, offsetToData: 0, dataLength: 8820, flags: 0, blockBufferOut: &block)
            CMBlockBufferReplaceDataBytes(with: samples, blockBuffer: block!, offsetIntoDestination: 0, dataLength: 8820)
            var buffer: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: block!, formatDescription: format.formatDescription, sampleCount: 4410,
                presentationTimeStamp: CMTime(value: CMTimeValue(part * 4410), timescale: 44_100), packetDescriptions: nil, sampleBufferOut: &buffer)
            while !audio.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            audio.append(buffer!)
        }
        video.markAsFinished()
        audio.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }
}

private extension Optional {
    func unwrapped() throws -> Wrapped { try XCTUnwrap(self) }
}
