import AVFoundation
import Photos
import SwiftUI

struct ReviewView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var playback = Playback()
    @State private var saveState: SaveState = .idle
    @State private var confirmsDelete = false
    @State private var picksLine = false

    private enum SaveState: Equatable { case idle, saving, saved, failed }

    var body: some View {
        if let take = model.selectedTake {
            VStack(spacing: 0) {
                video(take)
                details(take)
            }
            .onAppear { playback.load(take.url) }
            .onChange(of: take.id) {
                playback.load(take.url)
                saveState = .idle
            }
            .onDisappear { playback.pause() }
            .alert("The video wasn't saved", isPresented: saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Allow Teleprompter to add to Photos in Settings, then try again. Your take is still here.")
            }
            .alert("The line wasn’t fixed", isPresented: fixFailed, presenting: model.fixProblem) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
            .sheet(isPresented: $picksLine) {
                FixLineSheet(take: take, playedTo: playback.time) { index in
                    picksLine = false
                    model.fixLine(index, of: take)
                }
            }
            .alert("Recording was interrupted", isPresented: $model.takeWasInterrupted) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your take was kept up to that point.")
            }
            .confirmationDialog("Delete take \(take.number)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete take", role: .destructive) { model.deleteTake(take) }
            }
        }
    }

    private var saveFailed: Binding<Bool> {
        Binding(get: { saveState == .failed }, set: { if !$0 { saveState = .idle } })
    }

    private var fixFailed: Binding<Bool> {
        Binding(get: { model.fixProblem != nil }, set: { if !$0 { model.fixProblem = nil } })
    }

    private func video(_ take: Take) -> some View {
        // Color sets the size, so a tall video can't push the layout around.
        Color.black
            .overlay { PlayerView(player: playback.player) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Theme.ink.opacity(0), Theme.ink.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 260)
            }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous))
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) {
                HStack {
                    RoundIconButton(label: "Close", symbol: "xmark", background: Theme.ink.opacity(0.82)) {
                        model.closeReview()
                    }
                    Spacer()
                    Text("Review")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Theme.ink.opacity(0.82), in: Capsule())
                    Spacer()
                    RoundIconButton(label: "Delete take", symbol: "trash", background: Theme.ink.opacity(0.82)) {
                        confirmsDelete = true
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
            .overlay(alignment: .bottom) { playerControls(take) }
            .foregroundStyle(Theme.paper)
    }

    private func playerControls(_ take: Take) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Take \(take.number)").font(Theme.display(48, bold: true))
                    Text("\(timeLabel(take.duration)) · \(take.caption)")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.next)
                        .lineLimit(1)
                }
                Spacer()
                RoundIconButton(
                    label: playback.isPlaying ? "Pause take" : "Play take",
                    symbol: playback.isPlaying ? "pause.fill" : "play.fill",
                    size: 68, background: Theme.paper, foreground: Theme.ink
                ) { playback.toggle() }
            }
            HStack(spacing: 10) {
                Text(timeLabel(playback.time))
                ProgressView(value: min(playback.time, take.duration), total: max(take.duration, 0.1))
                    .tint(Theme.amber)
                Text(timeLabel(take.duration))
            }
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 22)
    }

    private func details(_ take: Take) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Takes").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button {
                    playback.pause()
                    picksLine = true
                } label: {
                    Label("Fix a line", systemImage: "scissors")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(.vertical, -12) // a full-size tap target without pushing the thumbnails down
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(model.takes) { item in
                            TakeThumbnail(take: item, isSelected: item.id == take.id) {
                                model.selectedTakeID = item.id
                            }
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -20)
                .onAppear { proxy.scrollTo(take.id, anchor: .trailing) }
            }
            HStack(spacing: 10) {
                WideButton(title: "Retake", background: Theme.raised, foreground: Theme.paper) {
                    model.retake(take)
                }
                .disabled(!model.canRetake(take))
                .opacity(model.canRetake(take) ? 1 : 0.4)
                WideButton(title: saveTitle) { save(take) }
                    .disabled(saveState == .saving || saveState == .saved)
            }
            .padding(.top, 4)
        }
        .foregroundStyle(Theme.paper)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var saveTitle: String {
        switch saveState {
        case .saving: return "Saving…"
        case .saved: return "Saved to Photos"
        default: return "Save video"
        }
    }

    private func save(_ take: Take) {
        saveState = .saving
        Task {
            let succeeded = await Self.addToPhotos(take.url)
            guard model.selectedTake?.id == take.id else { return }
            saveState = succeeded ? .saved : .failed
        }
    }

    private static func addToPhotos(_ url: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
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
    @State private var image: UIImage?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Theme.raised
                    .frame(width: 107, height: 92)
                    .overlay {
                        if let image { Image(uiImage: image).resizable().scaledToFill() }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isSelected ? Theme.amber : Color.clear, lineWidth: 3)
                    }
                HStack {
                    Text("Take \(take.number)")
                    Spacer()
                    Text(timeLabel(take.duration)).monospacedDigit().foregroundStyle(isSelected ? Theme.amber : Theme.dim)
                }
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .frame(width: 107)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: take.url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 400)
            let moment = CMTime(seconds: take.duration / 2, preferredTimescale: 600)
            if let frame = try? await generator.image(at: moment).image {
                image = UIImage(cgImage: frame)
            }
        }
    }
}

@MainActor
private final class Playback: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var time = 0.0
    let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init() {
        let step = CMTime(value: 1, timescale: 20)
        timeObserver = player.addPeriodicTimeObserver(forInterval: step, queue: .main) { [weak self] now in
            MainActor.assumeIsolated { self?.time = max(0, now.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isPlaying = false
                self?.player.seek(to: .zero)
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func load(_ url: URL) {
        pause()
        time = 0
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    func toggle() {
        if isPlaying {
            pause()
        } else {
            // Play through the speaker even when the ring switch is on silent.
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            isPlaying = true
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }
}

private struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}
}
