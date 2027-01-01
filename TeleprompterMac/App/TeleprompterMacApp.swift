import SwiftUI

@main
struct TeleprompterMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var model = AppModel()
    @StateObject private var filming = FilmingChoices()

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        Window("Teleprompter", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(filming)
                .frame(minWidth: 1060, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Script") { model.addScript() }
                    .keyboardShortcut("n")
                    .disabled(model.screen == .record)
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var filming: FilmingChoices

    var body: some View {
        ZStack {
            Theme.ink
            switch model.screen {
            case .scripts, .setup:
                ScriptsView()
            case .record:
                RecordView(
                    script: ScriptText(model.lineFix?.text ?? model.script.body),
                    settings: model.settings,
                    filming: filming
                )
            case .review:
                ReviewView()
            }
        }
        .ignoresSafeArea()
        .buttonStyle(.plain)
        .foregroundStyle(Theme.paper)
        .preferredColorScheme(.dark)
    }
}

/// Finishes a running recording before the app quits, so the take isn't lost.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the recording screen while there is something to save.
    @MainActor static var finishBeforeQuitting: (() async -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let finish = Self.finishBeforeQuitting else { return .terminateNow }
        Task { @MainActor in
            await finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// How to film: the choices beside the record button, and what the next recording has to match.
@MainActor
final class FilmingChoices: ObservableObject {
    @Published var shape: VideoShape { didSet { defaults.set(shape.rawValue, forKey: "videoShape") } }
    @Published var cameraID: String? { didSet { defaults.set(cameraID, forKey: "cameraID") } }
    @Published var microphoneID: String? { didSet { defaults.set(microphoneID, forKey: "microphoneID") } }
    /// The size of the take being recorded again or fixed. Nil for a new recording.
    var takeSize: CGSize?
    /// A fixed line has to fit the take exactly. A retake only needs the same shape.
    var mustMatchExactly = false
    /// The microphone shown when Start recording was clicked, so that is the one used.
    var shownMicrophoneID: String?

    private let defaults = UserDefaults.standard

    init() {
        shape = defaults.string(forKey: "videoShape").flatMap(VideoShape.init) ?? .wide
        cameraID = defaults.string(forKey: "cameraID")
        microphoneID = defaults.string(forKey: "microphoneID")
    }

    var nextShape: VideoShape { takeSize.map(VideoShape.init(of:)) ?? shape }

    func startFresh(microphoneID: String?) {
        shownMicrophoneID = microphoneID
        takeSize = nil
        mustMatchExactly = false
    }

    func match(_ size: CGSize?, exactly: Bool) {
        shownMicrophoneID = nil
        takeSize = size
        mustMatchExactly = exactly
    }
}
