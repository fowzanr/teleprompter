import AVFoundation
import SwiftUI

/// One recording: the countdown, the camera, and where you are in the script.
@MainActor
final class PrompterSession: ObservableObject {
    enum Phase: Equatable {
        case preparing
        case countdown(Int)
        case recording
        case saving
        case failed(String)
    }

    enum Follow { case listening, waiting, lost }

    @Published private(set) var phase: Phase = .preparing
    @Published private(set) var follow: Follow = .listening
    /// Index of the next word to be spoken.
    @Published private(set) var position = 0
    @Published private(set) var elapsed = 0.0
    @Published private(set) var isPaused = false
    @Published private(set) var usesVoice: Bool
    @Published private(set) var voiceAvailable = true
    @Published private(set) var lostChoices: [Int] = []
    @Published private(set) var bestLine: Int?
    /// True once iOS has cut a running recording short. The take should be finished and kept.
    @Published private(set) var wasInterrupted = false
    var wordsPerMinute: Double

    let script: ScriptText
    let camera = CameraRecorder()

    /// How long a pause lasts before the script says it is waiting.
    private let waitingAfter = 1.5
    /// "Lost your place" covers the script, so it needs both time and a run of unmatched words.
    private let lostAfter = 6.0
    private let lostWords = 8

    private let matcher: ScriptMatcher
    private let speech = SpeechFollower()
    private var autoProgress = 0.0
    /// When the first word of each sentence was heard, in seconds from the start of the recording.
    private var spoken: [(sentence: Int, start: Double)] = []
    /// Auto-scroll says nothing about when a line was really spoken.
    private var followedVoiceThroughout = true
    private var lastMatch = Date()
    private var lastHeard: [String] = []
    private var unmatchedWords = 0
    private var recordingStart = Date()
    private var clock: Task<Void, Never>?
    private var hasStarted = false
    private var isClosed = false

    init(script: ScriptText, settings: PrompterSettings) {
        self.script = script
        matcher = ScriptMatcher(script)
        usesVoice = settings.followsVoice
        wordsPerMinute = settings.wordsPerMinute
    }

    var currentLine: Int { script.lineIndex(forWord: position) }

    /// The sentences in the order they were spoken, for fixing one later. Nil if the times can't be trusted.
    var spokenLines: [SpokenLine]? {
        guard followedVoiceThroughout, !script.sentences.isEmpty else { return nil }
        var kept: [(sentence: Int, start: Double)] = []
        for (index, item) in spoken.enumerated() {
            let end = index + 1 < spoken.count ? spoken[index + 1].start : .infinity
            // Passing over a line for a moment isn't reading it.
            if end - item.start < 0.5 || kept.last?.sentence == item.sentence { continue }
            kept.append(item)
        }
        return kept.enumerated().map { index, item in
            SpokenLine(text: script.text(ofSentence: item.sentence), start: index == 0 ? 0 : item.start)
        }
    }

    /// Goes by the last word heard, not the next one. A sentence can come up on screen long before it is spoken.
    private func noteSentence() {
        guard !script.sentences.isEmpty else { return }
        let sentence = script.sentenceIndex(forWord: max(position - 1, 0))
        if spoken.last?.sentence != sentence { spoken.append((sentence, Date().timeIntervalSince(recordingStart))) }
    }

    // MARK: Start and stop

    func start(countdown: Bool) async {
        guard !hasStarted else { return }
        hasStarted = true

        guard await AVCaptureDevice.requestAccess(for: .video), await AVCaptureDevice.requestAccess(for: .audio) else {
            phase = .failed("Teleprompter needs the camera and microphone. You can allow them in Settings.")
            return
        }
        let mayListen = await SpeechFollower.requestPermission()
        guard !isClosed else { return }
        if !mayListen { voiceBecameUnavailable() }

        speech.onWords = { [weak self] words in
            MainActor.assumeIsolated { self?.heard(words) }
        }
        speech.onUnavailable = { [weak self] in
            MainActor.assumeIsolated { self?.voiceBecameUnavailable() }
        }
        camera.onAudio = { [speech] buffer in speech.append(buffer) }
        camera.onInterrupted = { [weak self] in
            MainActor.assumeIsolated { self?.interrupt() }
        }

        do {
            try await camera.start()
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        guard !isClosed else { return }

        if countdown {
            for number in [3, 2, 1] {
                guard !isClosed else { return }
                phase = .countdown(number)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        guard !isClosed else { return }

        camera.startRecording()
        recordingStart = Date()
        lastMatch = Date()
        phase = .recording
        noteSentence()
        if usesVoice { speech.start() } else { followedVoiceThroughout = false }
        runClock()
    }

    func finish() async -> (url: URL, duration: Double)? {
        guard phase == .recording else { return nil }
        phase = .saving
        clock?.cancel()
        speech.stop()
        return await camera.stopRecording()
    }

    /// A phone call, another app using the microphone, or leaving the app.
    func interrupt() {
        switch phase {
        case .recording:
            wasInterrupted = true
        case .preparing, .countdown:
            close()
            phase = .failed("Something else needed the camera or microphone, so recording didn't start. Close this and try again.")
        case .saving, .failed:
            break
        }
    }

    /// Stops everything. An unfinished recording is thrown away.
    func close() {
        isClosed = true
        clock?.cancel()
        speech.stop()
        camera.stop()
    }

    // MARK: Controls

    func togglePause() {
        isPaused.toggle()
        lastMatch = Date()
        unmatchedWords = 0
    }

    func setUsesVoice(_ on: Bool) {
        guard on != usesVoice, !on || voiceAvailable else { return }
        usesVoice = on
        if on {
            settle()
            if phase == .recording { speech.start() }
        } else {
            speech.stop()
            followedVoiceThroughout = false
            autoProgress = Double(position)
            follow = .listening
        }
    }

    func skipLine() {
        guard !script.lines.isEmpty else { return }
        move(to: script.lines[currentLine].upperBound)
    }

    func jump(toLine line: Int) {
        move(to: script.lines[line].lowerBound)
    }

    // MARK: Following

    private func heard(_ words: [String]) {
        guard phase == .recording, usesVoice, !isPaused, words != lastHeard else { return }
        unmatchedWords += max(1, words.count - lastHeard.count)
        lastHeard = words
        if let next = matcher.nextWord(after: words, from: position) {
            move(to: next)
            noteSentence()
        }
    }

    private func move(to word: Int) {
        position = min(max(word, 0), script.words.count)
        autoProgress = Double(position)
        settle()
    }

    private func settle() {
        lastMatch = Date()
        unmatchedWords = 0
        follow = .listening
    }

    private func voiceBecameUnavailable() {
        voiceAvailable = false
        setUsesVoice(false)
    }

    private func runClock() {
        clock = Task { [weak self] in
            var previous = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                let now = Date()
                self.tick(now: now, step: now.timeIntervalSince(previous))
                previous = now
            }
        }
    }

    private func tick(now: Date, step: Double) {
        elapsed = now.timeIntervalSince(recordingStart)
        guard !isPaused, position < script.words.count else { return }

        guard usesVoice else {
            autoProgress += step * wordsPerMinute / 60
            let word = min(Int(autoProgress), script.words.count)
            if word != position { position = word }
            return
        }

        let quiet = now.timeIntervalSince(lastMatch)
        if follow != .lost, quiet > lostAfter, unmatchedWords >= lostWords {
            showLost()
        } else if follow == .listening, quiet > waitingAfter {
            follow = .waiting
        }
    }

    private func showLost() {
        let guess = matcher.bestGuess(for: lastHeard).map(script.lineIndex(forWord:))
        let centre = guess ?? currentLine
        let first = max(0, min(centre - 1, script.lines.count - 3))
        lostChoices = Array(first..<min(first + 3, script.lines.count))
        bestLine = guess
        follow = .lost
    }
}
