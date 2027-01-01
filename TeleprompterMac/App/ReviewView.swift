import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Plays a take, with its lines beside it. Wide and vertical takes are laid out differently.
struct ReviewView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var filming: FilmingChoices
    @StateObject private var playback = Playback()
    /// Filled in as each take is opened.
    @State private var sizes: [UUID: CGSize] = [:]
    @State private var chosenLine: Int?
    @State private var saveState: SaveState = .idle
    @State private var confirmsDelete = false

    private enum SaveState: Equatable { case idle, saving, saved, failed }

    var body: some View {
        if let take = model.selectedTake {
            Group {
                if let size = sizes[take.id] {
                    if VideoShape(of: size) == .wide { wideLayout(take) } else { verticalLayout(take) }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: take.id) {
                playback.load(take.url)
                chosenLine = nil
                saveState = .idle
                if sizes[take.id] == nil { sizes[take.id] = await Self.size(of: take.url) ?? CGSize(width: 16, height: 9) }
            }
            .onDisappear { playback.pause() }
            .alert("The video wasn't saved", isPresented: saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try another folder. Your take is still here.")
            }
            .alert("The line wasn’t fixed", isPresented: fixFailed, presenting: model.fixProblem) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
            .alert("Recording was interrupted", isPresented: $model.takeWasInterrupted) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your take was kept up to that point.")
            }
            .confirmationDialog("Delete take \(take.number)?", isPresented: $confirmsDelete) {
                Button("Delete take", role: .destructive) { model.deleteTake(take) }
            } message: {
                Text("This can’t be undone.")
            }
        }
    }

    private static func size(of url: URL) async -> CGSize? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first else { return nil }
        return try? await track.load(.naturalSize)
    }

    private var saveFailed: Binding<Bool> {
        Binding(get: { saveState == .failed }, set: { if !$0 { saveState = .idle } })
    }

    private var fixFailed: Binding<Bool> {
        Binding(get: { model.fixProblem != nil }, set: { if !$0 { model.fixProblem = nil } })
    }

    // MARK: Layouts

    private func wideLayout(_ take: Take) -> some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 14) {
                backButton
                video.aspectRatio(16 / 9, contentMode: .fit)
                HStack(spacing: 18) {
                    playButton
                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            title(take, size: 28)
                            Spacer()
                            clock(take)
                        }
                        scrubber(take)
                    }
                }
                thumbnails(take)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Fix a line").font(Theme.display(28, bold: true)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    deleteButton
                }
                lines(take, isNarrow: true)
                buttons(take)
            }
            .frame(width: 330)
        }
        .padding(.top, 16)
        .padding([.horizontal, .bottom], 24)
    }

    private func verticalLayout(_ take: Take) -> some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 12) {
                backButton
                video.aspectRatio(9 / 16, contentMode: .fit)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    title(take, size: 36)
                    Spacer()
                    deleteButton
                }
                HStack(spacing: 18) {
                    playButton
                    scrubber(take)
                    clock(take)
                }
                Text("Fix a line").font(Theme.display(24, bold: true)).accessibilityAddTraits(.isHeader)
                lines(take, isNarrow: false)
                thumbnails(take)
                buttons(take)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 16)
        .padding([.horizontal, .bottom], 24)
    }

    // MARK: Parts

    private var backButton: some View {
        Button { model.closeReview() } label: {
            Label("Scripts", systemImage: "chevron.left")
                .font(.system(size: 15, weight: .semibold))
                .frame(height: 36)
                .contentShape(Rectangle())
        }
        .keyboardShortcut(.cancelAction)
        .padding(.leading, 76) // beside the window's own buttons
        .padding(.top, -10)
    }

    private var video: some View {
        PlayerView(player: playback.player)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onTapGesture { play() }
            .accessibilityHidden(true)
    }

    private func title(_ take: Take, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Take \(take.number)").font(Theme.display(size, bold: true)).fixedSize()
            Text(take.caption).font(.system(size: 15)).foregroundStyle(Theme.next).lineLimit(1)
        }
    }

    private func clock(_ take: Take) -> some View {
        Text("\(timeLabel(playback.time)) / \(timeLabel(take.duration))")
            .font(.system(size: 14, weight: .medium))
            .monospacedDigit()
            .fixedSize()
    }

    private var playButton: some View {
        RoundIconButton(
            label: playback.isPlaying ? "Pause take" : "Play take",
            symbol: playback.isPlaying ? "pause.fill" : "play.fill",
            size: 56, background: Theme.paper, foreground: Theme.ink
        ) { play() }
        .keyboardShortcut(.space, modifiers: [])
    }

    private func play() {
        chosenLine = nil
        playback.toggle()
    }

    private func scrubber(_ take: Take) -> some View {
        Slider(
            value: Binding(get: { min(playback.time, take.duration) }, set: { chosenLine = nil; playback.seek(to: $0) }),
            in: 0...max(take.duration, 0.1)
        ) { Text("Position") }
            .labelsHidden()
            .tint(Theme.paper)
    }

    private var deleteButton: some View {
        RoundIconButton(label: "Delete take", symbol: "trash") { confirmsDelete = true }.help("Delete take")
    }

    private func thumbnails(_ take: Take) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(model.takes) { item in
                        TakeThumbnail(take: item, isSelected: item.id == take.id) { model.selectedTakeID = item.id }
                            .id(item.id)
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 120)
            .onAppear { proxy.scrollTo(take.id, anchor: .trailing) }
        }
    }

    // MARK: Lines

    private func lines(_ take: Take, isNarrow: Bool) -> some View {
        let spoken = take.lines ?? []
        let current = chosenLine ?? spoken.lastIndex { $0.start <= playback.time } ?? 0
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(spoken.isEmpty
                    ? "This take can’t be fixed line by line. It needs to be recorded in Voice mode from start to finish."
                    : "Click a line to hear it. Recording it again makes a new take and keeps this one.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.next)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
                ForEach(spoken.indices, id: \.self) { index in
                    line(index, of: take, spoken, isCurrent: index == current, isNarrow: isNarrow)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        .frame(maxHeight: .infinity)
    }

    private func line(_ index: Int, of take: Take, _ spoken: [SpokenLine], isCurrent: Bool, isNarrow: Bool) -> some View {
        let again = Button { fix(index, of: take) } label: {
            Text("Record this line again")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.paper)
                .padding(.horizontal, 18)
                .frame(maxWidth: isNarrow ? .infinity : nil, minHeight: 44)
                .background(Theme.ink, in: Capsule())
        }
        let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            Button { hear(index, of: take, spoken) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(spoken[index].text)
                        .font(Theme.display(17))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(timeLabel(spoken[index].start))
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isCurrent ? Theme.amberText : Theme.dim)
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            if isCurrent { again }
        }
        .foregroundStyle(isCurrent ? Theme.ink : Theme.paper)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(isCurrent ? Theme.amber : Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func hear(_ index: Int, of take: Take, _ spoken: [SpokenLine]) {
        chosenLine = index
        // A line is noted once its first word has been recognised, so it really starts a little earlier.
        let end = index + 1 < spoken.count ? spoken[index + 1].start - 0.4 : take.duration
        playback.play(from: max(0, spoken[index].start - 0.6), to: end)
    }

    private func fix(_ index: Int, of take: Take) {
        filming.match(sizes[take.id], exactly: true)
        model.fixLine(index, of: take)
    }

    // MARK: Retake and save

    private func buttons(_ take: Take) -> some View {
        HStack(spacing: 10) {
            WideButton(title: "Retake", background: Theme.raised, foreground: Theme.paper) {
                filming.match(sizes[take.id], exactly: false)
                model.retake(take)
            }
            .disabled(!model.canRetake(take))
            .opacity(model.canRetake(take) ? 1 : 0.4)
            .help(model.canRetake(take) ? "" : "The script for this take was deleted")
            WideButton(title: saveTitle) { save(take) }
                .disabled(saveState == .saving)
        }
    }

    private var saveTitle: String {
        switch saveState {
        case .saving: return "Saving…"
        case .saved: return "Saved"
        default: return "Save video"
        }
    }

    private func save(_ take: Take) {
        playback.pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.quickTimeMovie]
        panel.nameFieldStringValue = "\(take.scriptTitle), take \(take.number)".replacingOccurrences(of: "/", with: "-")
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        saveState = .saving
        Task {
            let succeeded = await Task.detached { Self.copy(take.url, to: destination) }.value
            guard model.selectedTake?.id == take.id else { return }
            saveState = succeeded ? .saved : .failed
        }
    }

    /// The save panel has already asked before replacing a file.
    private nonisolated static func copy(_ source: URL, to destination: URL) -> Bool {
        let files = FileManager.default
        do {
            if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
            try files.copyItem(at: source, to: destination)
            return true
        } catch {
            return false
        }
    }
}

private struct TakeThumbnail: View {
    let take: Take
    let isSelected: Bool
    let action: () -> Void
    @State private var image: CGImage?

    var body: some View {
        // Each thumbnail keeps the shape of its video.
        let width: CGFloat = image.map { $0.height > $0.width ? 53 : 167 } ?? 167
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Theme.raised
                    .frame(width: width, height: 94)
                    .overlay {
                        if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? Theme.amber : Color.clear, lineWidth: 3)
                    }
                HStack(spacing: 8) {
                    Text("Take \(take.number)")
                    Text(timeLabel(take.duration)).monospacedDigit().foregroundStyle(isSelected ? Theme.amber : Theme.dim)
                }
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: take.url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 400)
            image = try? await generator.image(at: CMTime(seconds: take.duration / 2, preferredTimescale: 600)).image
        }
    }
}

@MainActor
private final class Playback: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var time = 0.0
    let player = AVPlayer()
    private var stopAt: Double?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init() {
        let step = CMTime(value: 1, timescale: 20)
        timeObserver = player.addPeriodicTimeObserver(forInterval: step, queue: .main) { [weak self] now in
            MainActor.assumeIsolated { self?.moved(to: now.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pause()
                self?.seek(to: 0)
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    private func moved(to now: Double) {
        guard now.isFinite else { return }
        time = max(0, now)
        if let stopAt, isPlaying, now >= stopAt { pause() }
    }

    func load(_ url: URL) {
        pause()
        time = 0
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    func toggle() {
        if isPlaying { return pause() }
        player.play()
        isPlaying = true
    }

    func play(from start: Double, to end: Double) {
        pause()
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] arrived in
            MainActor.assumeIsolated {
                guard let self, arrived else { return }
                self.stopAt = end
                self.player.play()
                self.isPlaying = true
            }
        }
    }

    func seek(to seconds: Double) {
        stopAt = nil
        time = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func pause() {
        stopAt = nil
        player.pause()
        isPlaying = false
    }
}

private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    final class LayerView: NSView {
        init(player: AVPlayer) {
            super.init(frame: .zero)
            let playerLayer = AVPlayerLayer(player: player)
            playerLayer.videoGravity = .resizeAspectFill
            layer = playerLayer
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    }

    func makeNSView(context: Context) -> LayerView { LayerView(player: player) }
    func updateNSView(_ view: LayerView, context: Context) {}
}
