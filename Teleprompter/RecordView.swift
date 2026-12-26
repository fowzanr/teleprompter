import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session: PrompterSession
    @State private var showsSettings = false
    @State private var confirmsClose = false

    init(script: ScriptText, settings: PrompterSettings) {
        _session = StateObject(wrappedValue: PrompterSession(script: script, settings: settings))
    }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                topBar
                content
                bottomBar
            }
        }
        .task { await session.start(countdown: model.settings.countdown) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session.close()
        }
        .onChange(of: scenePhase) {
            // Only a real exit counts. Control Center and notifications make the app inactive, not background.
            if scenePhase == .background, session.phase != .preparing { session.interrupt() }
        }
        .onChange(of: session.wasInterrupted) { finishTake() }
        .onChange(of: model.settings.speed) { session.wordsPerMinute = model.settings.wordsPerMinute }
        .sheet(isPresented: $showsSettings) {
            PrompterControls(settings: $model.settings, showsCountdown: false)
                .padding(20)
                .presentationDetents([.height(260)])
                .presentationBackground(Theme.ink)
        }
        .confirmationDialog("Discard this take?", isPresented: $confirmsClose, titleVisibility: .visible) {
            Button("Discard take", role: .destructive) { model.cancelRecording() }
            Button("Keep recording", role: .cancel) {}
        }
    }

    private var background: some View {
        ZStack {
            Theme.wall
            CameraPreview(session: session.camera.session)
            VStack(spacing: 0) {
                LinearGradient(
                    stops: [
                        .init(color: Theme.ink.opacity(0.95), location: 0),
                        .init(color: Theme.ink.opacity(0.88), location: 0.72),
                        .init(color: Theme.ink.opacity(0), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .containerRelativeFrame(.vertical) { height, _ in height * 0.66 }
                Spacer(minLength: 0)
            }
            VStack {
                Spacer()
                LinearGradient(colors: [Theme.ink.opacity(0), Theme.ink.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 280)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack {
            RoundIconButton(label: "Close", symbol: "xmark") {
                if session.phase == .recording { confirmsClose = true } else { model.cancelRecording() }
            }
            Spacer()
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
            Spacer()
            RoundIconButton(label: "Prompter settings", symbol: "slider.horizontal.3") { showsSettings = true }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .preparing, .saving:
            ProgressView().tint(Theme.paper).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .countdown(let number):
            Text("\(number)")
                .font(Theme.display(160, bold: true))
                .foregroundStyle(Theme.amber)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 16) {
                Text(message)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.paper)
                    .multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .frame(minHeight: 44)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .recording:
            VStack(spacing: 0) {
                if let leadIn = model.lineFix?.leadIn {
                    Text("After “\(leadIn)”")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(2)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 40)
                        .padding(.trailing, 20)
                        .padding(.bottom, 14)
                }
                if session.usesVoice && session.follow == .lost {
                    LostPanel(session: session)
                } else {
                    PrompterText(session: session, settings: model.settings)
                    if session.usesVoice { followStatus }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var followStatus: some View {
        HStack {
            if session.isPaused {
                Text("Paused").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.paper)
                Spacer()
            } else if session.follow == .waiting {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Waiting for you").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.paper)
                    if let cue = cueWord {
                        Text("Say “\(cue)” to carry on").font(.system(size: 14)).foregroundStyle(Theme.next)
                    }
                }
                Spacer()
                Button("Skip line") { session.skipLine() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.paper)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Theme.raised, in: Capsule())
            } else {
                Label("Following your voice", systemImage: "waveform")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Theme.amber, in: Capsule())
                Spacer()
            }
        }
        .frame(height: 48)
        .padding(.leading, 40)
        .padding(.trailing, 20)
        .padding(.top, 12)
    }

    /// The next word that can be matched, without its punctuation.
    private var cueWord: String? {
        session.script.words.dropFirst(session.position).first { !$0.key.isEmpty }?
            .text.trimmingCharacters(in: .punctuationCharacters)
    }

    private var bottomBar: some View {
        VStack(spacing: 20) {
            if session.phase == .recording { scrollMode }
            HStack {
                RoundIconButton(
                    label: session.isPaused ? "Resume scrolling" : "Pause scrolling",
                    symbol: session.isPaused ? "play.fill" : "pause.fill",
                    size: 60, background: Theme.raised
                ) { session.togglePause() }
                Spacer()
                stopButton
                Spacer()
                RoundIconButton(label: "Flip camera", symbol: "arrow.triangle.2.circlepath", size: 60, background: Theme.raised) {
                    session.camera.flip()
                }
            }
            .disabled(session.phase != .recording)
            .opacity(session.phase == .recording ? 1 : 0.4)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }

    private var stopButton: some View {
        Button(action: finishTake) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.red)
                .frame(width: 32, height: 32)
                .frame(width: 84, height: 84)
                .background(Theme.ink.opacity(0.72), in: Circle())
                .overlay(Circle().strokeBorder(Theme.paper, lineWidth: 5))
        }
        .accessibilityLabel("Stop recording")
    }

    /// Used by the stop button and by interruptions, whichever comes first.
    private func finishTake() {
        guard session.phase == .recording else { return }
        // Asks iOS for time to finish the file if the app has just left the screen.
        let extraTime = UIApplication.shared.beginBackgroundTask()
        Task {
            defer { UIApplication.shared.endBackgroundTask(extraTime) }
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

    private var scrollMode: some View {
        HStack(spacing: 4) {
            if session.voiceAvailable {
                modeButton("Voice", isOn: session.usesVoice) { setVoice(true) }
                modeButton("Auto \(model.settings.speedLabel)", isOn: !session.usesVoice) { setVoice(false) }
            } else {
                Text("Auto \(model.settings.speedLabel) · voice unavailable")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.paper)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
            }
        }
        .padding(4)
        .background(Theme.ink.opacity(0.82), in: Capsule())
    }

    private func setVoice(_ on: Bool) {
        session.setUsesVoice(on)
        model.settings.followsVoice = on
    }

    private func modeButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isOn ? Theme.ink : Theme.paper)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(isOn ? Theme.paper : Color.clear, in: Capsule())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The scrolling script, with the current line near the lens.
private struct PrompterText: View {
    @ObservedObject var session: PrompterSession
    let settings: PrompterSettings

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(session.script.lines.indices, id: \.self) { index in
                        line(index).id(index)
                    }
                    Color.clear.frame(height: 300) // lets the last line reach the top
                }
                .padding(.leading, 40)
                .padding(.trailing, 20)
            }
            .scrollDisabled(true)
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(max(session.currentLine - 1, 0), anchor: .top) }
            .onChange(of: session.currentLine) { _, current in
                withAnimation(.easeInOut(duration: 0.45)) {
                    proxy.scrollTo(max(current - 1, 0), anchor: .top) // keeps one spoken line in view
                }
            }
        }
        .frame(maxHeight: 340)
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Lost your place").font(Theme.display(34, bold: true))
                Text("Still recording. Read any line aloud, or tap it.")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.amberText)
            }
            .padding(.horizontal, 8)

            VStack(spacing: 8) {
                ForEach(session.lostChoices, id: \.self) { line in
                    choice(line, isBest: line == session.bestLine)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 14)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .padding(.horizontal, 12)
    }

    private func choice(_ line: Int, isBest: Bool) -> some View {
        Button { session.jump(toLine: line) } label: {
            VStack(alignment: .leading, spacing: 4) {
                if isBest {
                    Text("Best match").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.amber)
                }
                Text(session.script.text(ofLine: line))
                    .font(Theme.display(21))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
            .foregroundStyle(isBest ? Theme.paper : Theme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isBest ? Theme.ink : Color.clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if !isBest {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Theme.ink.opacity(0.28), lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
    }
}
