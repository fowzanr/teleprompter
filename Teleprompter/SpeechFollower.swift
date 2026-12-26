import AVFoundation
import Speech

/// Turns the camera's microphone audio into words, using Apple's speech recogniser.
/// It gets its audio from CameraRecorder, so the microphone is only ever opened once.
final class SpeechFollower {
    /// Called on the main thread with every word heard in the current stretch of speech.
    var onWords: (([String]) -> Void)?
    /// Called on the main thread when recognition can't run on this phone.
    var onUnavailable: (() -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var isRunning = false
    private var generation = 0
    private var quickFailures = 0

    static func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    /// Call on the main thread.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        quickFailures = 0
        beginTask()
    }

    /// Call on the main thread.
    func stop() {
        isRunning = false
        generation += 1
        endTask()
    }

    /// Safe to call from the camera's queue.
    func append(_ buffer: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        request?.appendAudioSampleBuffer(buffer)
    }

    private func beginTask() {
        guard isRunning else { return }
        guard let recognizer, recognizer.isAvailable else {
            isRunning = false
            onUnavailable?()
            return
        }

        generation += 1
        let current = generation
        let startedAt = Date()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // On-device recognition is private and isn't cut off after a minute.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        lock.lock()
        self.request = request
        lock.unlock()

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let words = result?.bestTranscription.segments.map(\.substring)
            let isDone = error != nil || (result?.isFinal ?? false)
            DispatchQueue.main.async {
                guard let self, self.isRunning, self.generation == current else { return }
                if let words, !words.isEmpty {
                    self.quickFailures = 0
                    self.onWords?(words)
                }
                if isDone { self.restart(startedAt: startedAt) }
            }
        }
    }

    /// The recogniser stops by itself after silence, so it is restarted until stop() is called.
    private func restart(startedAt: Date) {
        endTask()
        generation += 1
        let waiting = generation
        if Date().timeIntervalSince(startedAt) < 1 { quickFailures += 1 }
        guard quickFailures < 5 else {
            isRunning = false
            onUnavailable?()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.generation == waiting else { return }
            self.beginTask()
        }
    }

    private func endTask() {
        lock.lock()
        request?.endAudio()
        request = nil
        lock.unlock()
        task?.cancel()
        task = nil
    }
}
