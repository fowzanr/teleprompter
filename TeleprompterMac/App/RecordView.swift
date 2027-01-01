import AVFoundation
import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @StateObject private var session: PrompterSession
    @State private var showsSettings = false
    @State private var confirmsDiscard = false
    @State private var window = RecordingWindow()
    private let shape: VideoShape

    init(script: ScriptText, settings: PrompterSettings, filming: FilmingChoices) {
        shape = filming.nextShape
        _session = StateObject(wrappedValue: {
            let session = PrompterSession(script: script, settings: settings)
            session.camera.shape = filming.nextShape
            session.camera.exactSize = filming.mustMatchExactly ? filming.takeSize : nil
            session.camera.cameraID = filming.cameraID
            session.camera.microphoneID = filming.shownMicrophoneID ?? filming.microphoneID
            return session
        }())
    }

    var body: some View {
        GeometryReader { space in
            let pictureWidth = shape == .wide ? space.size.width : min(space.size.width, space.size.height * shape.ratio)
            let textWidth = shape == .wide ? 680 : pictureWidth
            ZStack {
                picture(height: space.size.height).frame(width: pictureWidth)
                content(textHeight: space.size.height * (shape == .wide ? 0.27 : 0.33))
                    .frame(width: textWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                statusCorner
                bottomBar
            }
            .frame(width: space.size.width, height: space.size.height)
        }
        .background(WindowReader { window.prepare($0, for: shape) })
        .task { await session.start(countdown: model.settings.countdown) }
        .onAppear {
            window.listen(handleKey)
            AppDelegate.finishBeforeQuitting = { await finishTake() }
        }
        .onDisappear {
            window.restore()
            AppDelegate.finishBeforeQuitting = nil
            session.close()
        }
        .onChange(of: session.wasInterrupted) { stop() }
        .onChange(of: model.settings.speed) { session.wordsPerMinute = model.settings.wordsPerMinute }
        .confirmationDialog("Discard this take?", isPresented: $confirmsDiscard) {
            Button("Discard take", role: .destructive) { model.cancelRecording() }
            Button("Keep recording", role: .cancel) {}
        }
    }

    // MARK: Picture

    private func picture(height: CGFloat) -> some View {
        ZStack {
            Theme.wall
            // Drawn again when the phase changes, which is when the camera has just started.
            CameraPreview(session: session.camera.session).id(session.phase == .preparing)
            VStack(spacing: 0) {
                if !(session.usesVoice && session.follow == .lost) {
                    LinearGradient(
                        stops: [
                            .init(color: Theme.ink.opacity(0.95), location: 0),
                            .init(color: Theme.ink.opacity(0.88), location: 0.58),
                            .init(color: Theme.ink.opacity(0), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: height * 0.56)
                }
                Spacer(minLength: 0)
                LinearGradient(colors: [Theme.ink.opacity(0), Theme.ink.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                    .frame(height: height * 0.28)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: Script

    @ViewBuilder
    private func content(textHeight: CGFloat) -> some View {
        switch session.phase {
        case .preparing, .saving:
            ProgressView().controlSize(.large).frame(maxHeight: .infinity)
        case .countdown(let number):
            Text("\(number)")
                .font(Theme.display(160, bold: true))
                .foregroundStyle(Theme.amber)
                .frame(maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 16) {
                Text(message)
                    .font(.system(size: 17, weight: .medium))
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    textButton("Close") { model.cancelRecording() }
                    textButton("Open Settings") {
                        // Opens the list for whichever of the two is still missing.
                        let missing = AVCaptureDevice.authorizationStatus(for: .video) == .authorized ? "Microphone" : "Camera"
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(missing)") { openURL(url) }
                    }
                }
            }
            .padding(32)
            .frame(maxHeight: .infinity)
        case .recording:
            VStack(spacing: 0) {
                if let leadIn = model.lineFix?.leadIn {
                    Text("After “\(leadIn)”")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 40)
                        .padding(.trailing, 20)
                        .padding(.bottom, 10)
                }
                if session.usesVoice && session.follow == .lost {
                    LostPanel(session: session)
                } else {
                    PrompterText(session: session, settings: model.settings)
                        .frame(height: textHeight)
                    followStatus
                }
            }
            .padding(.top, 36) // any higher and the hidden title bar makes macOS shift the script up
        }
    }

    private var followStatus: some View {
        HStack(spacing: 24) {
            if session.isPaused {
                Text("Script paused. Still recording.").font(.system(size: 17, weight: .semibold))
            } else if session.usesVoice, session.follow == .waiting {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Waiting for you").font(.system(size: 17, weight: .semibold))
                    if let cue = cueWord {
                        Text("Say “\(cue)” to carry on").font(.system(size: 14)).foregroundStyle(Theme.next)
                    }
                }
                textButton("Skip line") { session.skipLine() }
            } else if session.usesVoice {
                Label("Following your voice", systemImage: "waveform")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Theme.amber, in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .frame(height: 48)
        .padding(.leading, 40)
        .padding(.trailing, 20)
        .padding(.top, 8)
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Theme.raised, in: Capsule())
        }
    }

    /// The next word that can be matched, without its punctuation.
    private var cueWord: String? {
        session.script.words.dropFirst(session.position).first { !$0.key.isEmpty }?
            .text.trimmingCharacters(in: .punctuationCharacters)
    }

    // MARK: Controls

    private var statusCorner: some View {
        HStack(spacing: 12) {
            if session.phase == .recording || session.phase == .saving {
                HStack(spacing: 8) {
                    Circle().fill(Theme.ink).frame(width: 8, height: 8)
                    Text(timeLabel(session.elapsed, padded: true)).monospacedDigit()
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Theme.red, in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Recording, \(timeLabel(session.elapsed))")
            }
            RoundIconButton(label: "Prompter settings", symbol: "slider.horizontal.3") { showsSettings = true }
                .popover(isPresented: $showsSettings, arrowEdge: .bottom) {
                    VStack(spacing: 10) {
                        PrompterControls(settings: $model.settings, showsCountdown: false)
                        if session.phase == .recording {
                            Button {
                                showsSettings = false
                                confirmsDiscard = true
                            } label: {
                                Text("Discard take…")
                                    .font(.system(size: 15, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.paper)
                    .frame(width: 280)
                    .padding(16)
                    .background(Theme.ink)
                }
        }
        .padding(.top, 16)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private var bottomBar: some View {
        ZStack {
            keyHints.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 24) {
                RoundIconButton(
                    label: session.isPaused ? "Resume scrolling" : "Pause scrolling",
                    symbol: session.isPaused ? "play.fill" : "pause.fill",
                    size: 56, background: Theme.raised
                ) { session.togglePause() }
                stopButton
                Color.clear.frame(width: 56, height: 1) // keeps the stop button in the middle
            }
            .disabled(session.phase != .recording)
            .opacity(session.phase == .recording ? 1 : 0.4)
            if session.phase == .recording { scrollMode.frame(maxWidth: .infinity, alignment: .trailing) }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    @ViewBuilder
    private var keyHints: some View {
        let hints = Group {
            if session.phase == .recording {
                keyHint("Space", session.isPaused ? "Resume" : "Pause")
                keyHint("↑ ↓", "Move a line")
            }
            keyHint("Esc", session.phase == .recording ? "Stop" : "Cancel")
        }
        if shape == .wide {
            HStack(spacing: 16) { hints }
                .padding(.leading, 12)
                .padding(.trailing, 18)
                .frame(height: 52)
                .background(Theme.ink.opacity(0.82), in: Capsule())
        } else {
            VStack(alignment: .leading, spacing: 12) { hints }
        }
    }

    private func keyHint(_ key: String, _ action: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.paper)
                .padding(.horizontal, 8)
                .frame(minWidth: shape == .wide ? nil : 56, minHeight: 26)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(action).font(.system(size: 14)).foregroundStyle(Theme.next)
        }
        .fixedSize()
    }

    private var stopButton: some View {
        Button(action: stop) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.red)
                .frame(width: 28, height: 28)
                .frame(width: 76, height: 76)
                .background(Theme.ink.opacity(0.72), in: Circle())
                .overlay(Circle().strokeBorder(Theme.paper, lineWidth: 5))
                .contentShape(Circle())
        }
        .accessibilityLabel("Stop recording")
    }

    @ViewBuilder
    private var scrollMode: some View {
        let background = shape == .wide ? Theme.ink.opacity(0.82) : Theme.panel
        if session.voiceAvailable {
            ChoicePair(
                label: "Scroll mode",
                choices: [.init(value: true, title: "Voice"), .init(value: false, title: "Auto \(model.settings.speedLabel)")],
                selected: session.usesVoice,
                background: background
            ) { on in
                session.setUsesVoice(on)
                model.settings.followsVoice = on
            }
        } else {
            Text("Auto \(model.settings.speedLabel) · voice unavailable")
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(background, in: Capsule())
        }
    }

    // MARK: Keys

    /// Returns true if the key was used.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard !showsSettings, !confirmsDiscard,
              event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let isEscape = event.keyCode == 53
        guard session.phase == .recording else {
            if isEscape, session.phase != .saving { model.cancelRecording() }
            return isEscape
        }
        switch event.keyCode {
        case 53: if !event.isARepeat { stop() }
        case 49: if !event.isARepeat { session.togglePause() }
        case 126: session.jump(toLine: max(session.currentLine - 1, 0))
        case 125: session.skipLine()
        default:
            guard session.usesVoice, session.follow == .lost,
                  let number = Int(event.charactersIgnoringModifiers ?? ""),
                  session.lostChoices.indices.contains(number - 1) else { return false }
            session.jump(toLine: session.lostChoices[number - 1])
        }
        return true
    }

    // MARK: Finishing

    private func stop() {
        Task { await finishTake() }
    }

    /// Used by the stop button, Esc, interruptions and quitting, whichever comes first.
    private func finishTake() async {
        guard session.phase == .recording else { return }
        let video = await session.finish()
        if let video, model.lineFix != nil {
            await model.finishFix(with: video.url, wasInterrupted: session.wasInterrupted)
        } else if let video {
            model.addTake(url: video.url, duration: video.duration, lines: session.spokenLines)
            model.takeWasInterrupted = session.wasInterrupted
            model.screen = .review
        } else {
            model.cancelRecording()
        }
    }
}

/// Puts the window under the camera while recording, listens for keys, and undoes it all afterwards.
@MainActor
private final class RecordingWindow {
    private weak var window: NSWindow?
    private var previousFrame: NSRect?
    private var keys: Any?
    private var staysAwake: NSObjectProtocol?

    func prepare(_ window: NSWindow, for shape: VideoShape) {
        guard self.window == nil else { return }
        self.window = window
        staysAwake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Recording a take")
        window.standardWindowButton(.closeButton)?.isEnabled = false // closing would lose the take
        guard !window.styleMask.contains(.fullScreen), let room = window.screen?.visibleFrame else { return }
        previousFrame = window.frame
        var size = window.frame.size
        if shape == .wide { // shows the whole picture that is being filmed
            size.width = min(max(size.width, 1200), room.width, room.height * shape.ratio)
            size.height = size.width / shape.ratio
        } else {
            size.height = min(max(size.height, 780), room.height)
        }
        window.setFrame(NSRect(x: room.midX - size.width / 2, y: room.maxY - size.height, width: size.width, height: size.height), display: true, animate: false)
    }

    func listen(_ handle: @escaping (NSEvent) -> Bool) {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { handle($0) ? nil : $0 }
    }

    func restore() {
        if let keys { NSEvent.removeMonitor(keys) }
        if let staysAwake { ProcessInfo.processInfo.endActivity(staysAwake) }
        keys = nil
        staysAwake = nil
        guard let window else { return }
        window.standardWindowButton(.closeButton)?.isEnabled = true
        if let previousFrame, !window.styleMask.contains(.fullScreen) { window.setFrame(previousFrame, display: true, animate: false) }
        self.window = nil
    }
}

/// The scrolling script, with the current line near the lens.
private struct PrompterText: View {
    @ObservedObject var session: PrompterSession
    let settings: PrompterSettings

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(session.script.lines.indices, id: \.self) { index in
                        line(index).id(index)
                    }
                    Color.clear.frame(height: 400) // lets the last line reach the top
                }
                .padding(.leading, 40)
                .padding(.trailing, 20)
            }
            .scrollDisabled(true)
            .scrollIndicators(.never)
            .onAppear { proxy.scrollTo(max(session.currentLine - 1, 0), anchor: .top) }
            .onChange(of: session.currentLine) { _, current in
                withAnimation(.easeInOut(duration: 0.45)) {
                    proxy.scrollTo(max(current - 1, 0), anchor: .top) // keeps one spoken line in view
                }
            }
        }
        .scaleEffect(x: settings.mirrored ? -1 : 1)
    }

    private func line(_ index: Int) -> some View {
        let isCurrent = index == session.currentLine
        return Text(styled(index, isCurrent: isCurrent))
            .font(Theme.display(settings.fontSize))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if isCurrent {
                    Image(systemName: "arrowtriangle.right.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.amber)
                        .offset(x: -28, y: settings.fontSize * 0.32)
                        .accessibilityHidden(true)
                }
            }
    }

    private func styled(_ index: Int, isCurrent: Bool) -> AttributedString {
        let isWaiting = session.usesVoice && session.follow == .waiting
        var result = AttributedString()
        for word in session.script.lines[index] {
            var piece = AttributedString(session.script.words[word].text)
            if word < session.position {
                piece.foregroundColor = Theme.dim
            } else if word == session.position && session.usesVoice {
                piece.foregroundColor = isWaiting ? Theme.ink : Theme.amber
                if isWaiting { piece.backgroundColor = Theme.amber }
            } else {
                piece.foregroundColor = isCurrent ? Color.white : Theme.next
            }
            result += piece
            result += AttributedString(" ")
        }
        return result
    }
}

private struct LostPanel: View {
    @ObservedObject var session: PrompterSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Lost your place").font(Theme.display(32, bold: true))
                Text("Still recording. Read any line aloud, click it, or press its number.")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.amberText)
            }
            VStack(spacing: 8) {
                ForEach(Array(session.lostChoices.enumerated()), id: \.element) { index, line in
                    choice(line, number: index + 1, isBest: line == session.bestLine)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 12)
    }

    private func choice(_ line: Int, number: Int, isBest: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { session.jump(toLine: line) } label: {
            HStack(spacing: 14) {
                Text("\(number)").font(.system(size: 14, weight: .semibold))
                Text(session.script.text(ofLine: line))
                    .font(Theme.display(21))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if isBest {
                    Text("Best match").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.amber).fixedSize()
                }
            }
            .foregroundStyle(isBest ? Theme.paper : Theme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(isBest ? Theme.ink : Color.clear, in: shape)
            .overlay { if !isBest { shape.strokeBorder(Theme.ink.opacity(0.28), lineWidth: 2) } }
            .contentShape(Rectangle())
        }
    }
}
