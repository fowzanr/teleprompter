import AVFoundation
import SwiftUI

/// Runs the camera and microphone, writes the video file, and shares the audio
/// with SpeechFollower. Everything except `session` is only touched on `queue`.
final class CameraRecorder: NSObject {
    enum CameraError: LocalizedError {
        case noCamera, noMicrophone

        var errorDescription: String? {
            switch self {
            case .noCamera: return "No camera found. The iPhone simulator has no camera, so run the app on a real iPhone."
            case .noMicrophone: return "No microphone found."
            }
        }
    }

    let session = AVCaptureSession()
    /// Set before start(). Called on the camera's queue.
    var onAudio: ((CMSampleBuffer) -> Void)?
    /// Set before start(). Called on the main thread when iOS takes the camera or microphone
    /// away, for example for a phone call or when the app leaves the screen.
    var onInterrupted: (() -> Void)?

    private let queue = DispatchQueue(label: "teleprompter.camera")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var cameraInput: AVCaptureDeviceInput?
    private var position: AVCaptureDevice.Position = .front

    private var isRecording = false
    private var fileURL: URL?
    private var writer: AVAssetWriter?
    private var videoWriter: AVAssetWriterInput?
    private var audioWriter: AVAssetWriterInput?
    private var firstFrame = CMTime.zero
    private var lastFrame = CMTime.zero
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: .main) { [weak self] _ in
                guard let self else { return }
                // A passing error that leaves the camera running shouldn't end the take.
                if name == AVCaptureSession.runtimeErrorNotification, self.session.isRunning { return }
                self.onInterrupted?()
            })
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configure()
                    self.session.startRunning()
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

    /// The file is written in one-second pieces, so it can still be played when iOS cuts it short.
    private static func salvage(_ url: URL) async -> (url: URL, duration: Double)? {
        let asset = AVURLAsset(url: url)
        if let (playable, length) = try? await asset.load(.isPlayable, .duration), playable, length.seconds > 0 {
            return (url: url, duration: length.seconds)
        }
        try? FileManager.default.removeItem(at: url)
        return nil
    }

    func flip() {
        queue.async {
            let previous = self.position
            self.position = previous == .front ? .back : .front
            self.session.beginConfiguration()
            do {
                try self.setCamera()
            } catch {
                self.position = previous
                try? self.setCamera()
            }
            self.session.commitConfiguration()
        }
    }

    // MARK: Set-up

    private func configure() throws {
        guard cameraInput == nil else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        guard let microphone = AVCaptureDevice.default(for: .audio) else { throw CameraError.noMicrophone }
        let microphoneInput = try AVCaptureDeviceInput(device: microphone)
        if session.canAddInput(microphoneInput) { session.addInput(microphoneInput) }

        videoOutput.setSampleBufferDelegate(self, queue: queue)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }

        try setCamera()
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
    }

    private func setCamera() throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            throw CameraError.noCamera
        }
        let input = try AVCaptureDeviceInput(device: camera)
        if let old = cameraInput { session.removeInput(old) }
        guard session.canAddInput(input) else { throw CameraError.noCamera }
        session.addInput(input)
        cameraInput = input

        // Portrait video.
        if let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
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

        var videoSettings = videoOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov)
            ?? [AVVideoCodecKey: AVVideoCodecType.h264]
        videoSettings[AVVideoWidthKey] = CVPixelBufferGetWidth(image)
        videoSettings[AVVideoHeightKey] = CVPixelBufferGetHeight(image)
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

/// The live camera picture.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}
