import SwiftUI

@main
struct TeleprompterApp: App {
    @StateObject private var model = AppModel()

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            switch model.screen {
            case .scripts:
                ScriptsView()
            case .setup:
                SetupView()
            case .record:
                RecordView(script: ScriptText(model.lineFix?.text ?? model.script.body), settings: model.settings)
            case .review:
                ReviewView()
            }
        }
        // The amber setup page needs dark status bar text, the other screens need light.
        .preferredColorScheme(model.screen == .setup ? .light : .dark)
    }
}
