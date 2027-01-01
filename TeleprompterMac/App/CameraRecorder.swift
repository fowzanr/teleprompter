import AppKit
import AVFoundation
import OSLog
import SwiftUI

/// The Mac's version of the iPhone app's CameraRecorder, with the same functions, so PrompterSession
/// works with either. It opens the microphone once, and shares the audio with SpeechFollower.
/// Everything except `session` and the choices below is only touched on `queue`.
final class CameraRecorder: NSObject {
    enum CameraError: LocalizedError {
        case noCamera, noMicrophone

        var errorDescription: String? {
            switch self {
            case .noCamera: return "No camera found. Connect one, or check that no other app is using it."
            case .noMicrophone: return "No microphone found. Connect one and try again."
            }
        }
    }

    let session = AVCaptureSession()
    /// Set before start(). Called on the camera's queue.
    var onAudio: ((CMSampleBuffer) -> Void)?
    /// Set before start(). Called on the main thread when the camera or microphone goes away,
    /// for example when it is unplugged or the Mac goes to sleep.
    var onInterrupted: (() -> Void)?

    // Set these before start().
    var shape = VideoShape.wide
    /// The exact size to film at. Used when fixing a line, so the new line fits the take.
    var exactSize: CGSize?
    var cameraID: String?
    var microphoneID: String?

    private static let log = Logger(subsystem: "com.fowzanrazak.teleprompter.mac", category: "camera")
    private let queue = DispatchQueue(label: "teleprompter.camera")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var isConfigured = false

    private var isRecording = false
    private var fileURL: URL?
    private var writer: AVAssetWriter?
    private var videoWriter: AVAssetWriterInput?
    private var audioWriter: AVAssetWriterInput?
    private var firstFrame = CMTime.zero
    private var lastFrame = CMTime.zero
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    override init() {
        super.init()
        let center = NotificationCenter.default
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            observe(name, in: center, object: session) { recorder, _ in
                // A passing error that leaves the camera running shouldn't end the take.
                name != AVCaptureSession.runtimeErrorNotification || !recorder.session.isRunning
            }
        }
        observe(AVCaptureDevice.wasDisconnectedNotification, in: center) { recorder, note in
            guard let device = note.object as? AVCaptureDevice else { return false }
            return recorder.session.inputs.contains { ($0 as? AVCaptureDeviceInput)?.device.uniqueID == device.uniqueID }
        }
        observe(NSWorkspace.willSleepNotification, in: NSWorkspace.shared.notificationCenter) { _, _ in true }
    }

    private func observe(
        _ name: Notification.Name, in center: NotificationCenter, object: Any? = nil,
        when matters: @escaping (CameraRecorder, Notification) -> Bool
    ) {
        observers.append((center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
            guard let self, matters(self, note) else { return }
            self.onInterrupted?()
        }))
    }

    deinit {
        observers.forEach { $0.0.removeObserver($0.1) }
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configureAndRun()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            if self.isRecording { self.discard() }
            self.session.stopRunning()
        }
    }

    func startRecording() {
        queue.async {
            let name = "take-\(UUID().uuidString).mov"
            self.fileURL = Take.folder.appendingPathComponent(name)
            self.isRecording = true
        }
    }

    /// Returns the finished video, or nil if nothing was recorded.
    func stopRecording() async -> (url: URL, duration: Double)? {
        await withCheckedContinuation { continuation in
            queue.async {
                self.isRecording = false
                guard let writer = self.writer, let url = self.fileURL else {
                    self.discard()
                    continuation.resume(returning: nil)
                    return
                }
                let duration = CMTimeGetSeconds(CMTimeSubtract(self.lastFrame, self.firstFrame))
                guard writer.status == .writing else {
                    self.resetWriter()
                    Task { continuation.resume(returning: await Self.salvage(url)) }
                    return
                }
                self.videoWriter?.markAsFinished()
                self.audioWriter?.markAsFinished()
                writer.finishWriting {
                    let succeeded = writer.status == .completed
                    self.queue.async { self.resetWriter() }
                    if succeeded {
                        continuation.resume(returning: (url: url, duration: duration))
                    } else {
                        Task { continuation.resume(returning: await Self.salvage(url)) }
                    }
                }
            }
        }
    }

    /// The file is written in one-second pieces, so it can still be played when it is cut short.
    private static func salvage(_ url: URL) async -> (url: URL, duration: Double)? {
        let asset = AVURLAsset(url: url)
        if let (playable, length) = try? await asset.load(.isPlayable, .duration), playable, length.seconds > 0 {
            return (url: url, duration: length.seconds)
        }
        try? FileManager.default.removeItem(at: url)
        return nil
    }

    // MARK: Set-up

    private func configureAndRun() throws {
        guard !isConfigured else { return session.startRunning() }
        guard let microphone = Devices.microphone(withID: microphoneID) else { throw CameraError.noMicrophone }
        guard let camera = Devices.camera(withID: cameraID) else { throw CameraError.noCamera }
        let microphoneInput = try AVCaptureDeviceInput(device: microphone)
        let cameraInput = try AVCaptureDeviceInput(device: camera)

        session.beginConfiguration()
        guard session.canAddInput(cameraInput) else {
            session.commitConfiguration()
            throw CameraError.noCamera
        }
        session.addInput(cameraInput)
        guard session.canAddInput(microphoneInput) else {
            session.removeInput(cameraInput)
            session.commitConfiguration()
            throw CameraError.noMicrophone
        }
        session.addInput(microphoneInput)

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        // Mac microphones come in many formats. One plain format suits both the video and speech recognition.
        audioOutput.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        session.commitConfiguration()
        isConfigured = true

        // A Mac goes back to its own choice of format unless the camera stays locked until it is running.
        if shape == .vertical, let format = Self.verticalFormat(of: camera), (try? camera.lockForConfiguration()) != nil {
            camera.activeFormat = format
            // Without a size, macOS can shrink the tall picture to fit inside a wide one.
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferWidthKey as String: 1080,
                kCVPixelBufferHeightKey as String: 1920,
                AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            ]
            session.startRunning()
            camera.unlockForConfiguration()
        } else {
            session.startRunning()
        }
        let filming = CMVideoFormatDescriptionGetDimensions(camera.activeFormat.formatDescription)
        Self.log.notice("Camera is filming at \(filming.width)x\(filming.height)")
    }

    /// Some cameras can film tall video directly, at full quality.
    private static func verticalFormat(of camera: AVCaptureDevice) -> AVCaptureDevice.Format? {
        camera.formats.first { format in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return size.width == 1080 && size.height == 1920
                && format.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 29 }
        }
    }

    // MARK: Writing

    private func openWriter(for frame: CMSampleBuffer) {
        guard let fileURL, let image = CMSampleBufferGetImageBuffer(frame),
              let writer = try? AVAssetWriter(outputURL: fileURL, fileType: .mov) else {
            isRecording = false
            return
        }
        writer.movieFragmentInterval = CMTime(value: 1, timescale: 1) // see salvage()

        let camera = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        let size = exactSize ?? shape.outputSize(from: camera)
        Self.log.notice("Received \(Int(camera.width))x\(Int(camera.height)), saving \(Int(size.width))x\(Int(size.height))")
        var videoSettings = videoOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov)
            ?? [AVVideoCodecKey: AVVideoCodecType.h264]
        videoSettings[AVVideoWidthKey] = Int(size.width)
        videoSettings[AVVideoHeightKey] = Int(size.height)
        videoSettings[AVVideoScalingModeKey] = AVVideoScalingModeResizeAspectFill // keeps the middle
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        video.expectsMediaDataInRealTime = true

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 128_000,
        ]
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audio.expectsMediaDataInRealTime = true

        if writer.canAdd(video) { writer.add(video) }
        if writer.canAdd(audio) { writer.add(audio) }
        guard writer.startWriting() else {
            isRecording = false
            return
        }
        firstFrame = CMSampleBufferGetPresentationTimeStamp(frame)
        lastFrame = firstFrame
        writer.startSession(atSourceTime: firstFrame)
        self.writer = writer
        videoWriter = video
        audioWriter = audio
    }

    private func discard() {
        isRecording = false
        writer?.cancelWriting()
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        resetWriter()
    }

    private func resetWriter() {
        writer = nil
        videoWriter = nil
        audioWriter = nil
        fileURL = nil
    }
}

extension CameraRecorder: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let isVideo = output === videoOutput
        if !isVideo { onAudio?(sampleBuffer) }
        guard isRecording else { return }

        if isVideo {
            if writer == nil { openWriter(for: sampleBuffer) }
            guard let videoWriter, writer?.status == .writing, videoWriter.isReadyForMoreMediaData else { return }
            videoWriter.append(sampleBuffer)
            lastFrame = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        } else {
            guard let audioWriter, writer?.status == .writing, audioWriter.isReadyForMoreMediaData,
                  CMSampleBufferGetPresentationTimeStamp(sampleBuffer) >= firstFrame else { return }
            audioWriter.append(sampleBuffer)
        }
    }
}

/// The live camera picture, mirrored like a mirror. The saved video isn't mirrored.
struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: NSView {
        let previewLayer: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            previewLayer = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            previewLayer.videoGravity = .resizeAspectFill
            layer = previewLayer
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func mirror() {
            guard let connection = previewLayer.connection, connection.isVideoMirroringSupported, !connection.isVideoMirrored else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    func makeNSView(context: Context) -> PreviewView { PreviewView(session: session) }

    // The connection only exists once the camera has started, so this runs again on each change of screen state.
    func updateNSView(_ view: PreviewView, context: Context) { view.mirror() }
}
