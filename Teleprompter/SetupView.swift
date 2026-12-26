import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isImporting = false
    @FocusState private var isEditing: Bool

    private var wordCount: Int { model.script.wordCount }

    private var summary: String {
        let pace = model.settings.wordsPerMinute
        return "\(model.script.summary(wordsPerMinute: pace)) at \(Int(pace.rounded())) words a minute"
    }

    var body: some View {
        VStack(spacing: 0) {
            scriptPage
            if !isEditing { controls }
        }
        .animation(.snappy, value: isEditing)
        .scriptImporter(isPresented: $isImporting)
    }

    private var scriptPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                RoundIconButton(label: "Back to scripts", symbol: "chevron.left", background: Theme.ink, foreground: Theme.amber) {
                    model.showScripts()
                }
                Spacer()
                Text("Script").font(.system(size: 15, weight: .semibold))
                Spacer()
                if isEditing {
                    Button("Done") { isEditing = false }
                        .font(.system(size: 17, weight: .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                } else {
                    RoundIconButton(label: "Import script", symbol: "square.and.arrow.down", background: Theme.ink, foreground: Theme.amber) {
                        isImporting = true
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                TextField("Title", text: $model.script.title)
                    .font(Theme.display(44, bold: true))
                    .minimumScaleFactor(0.6)
                    .focused($isEditing)
                Text(summary)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.amberText)
            }

            TextEditor(text: $model.script.body)
                .font(Theme.display(28))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, -5) // lines the text up with the title
                .focused($isEditing)
                .accessibilityLabel("Script text")
                .overlay(alignment: .topLeading) {
                    if model.script.body.isEmpty {
                        Text("Write or paste your script")
                            .font(Theme.display(28))
                            .foregroundStyle(Theme.amberText.opacity(0.7))
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxHeight: .infinity)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous)
                .fill(Theme.amber)
                .ignoresSafeArea(edges: .top)
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            PrompterControls(settings: $model.settings, showsCountdown: true)
            WideButton(title: "Start recording", showsRecordDot: true) {
                model.screen = .record
            }
            .disabled(wordCount == 0)
            .opacity(wordCount == 0 ? 0.4 : 1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }
}

/// Speed, text size and toggles. Used on the setup page and in the recording settings sheet.
struct PrompterControls: View {
    @Binding var settings: PrompterSettings
    var showsCountdown: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                sliderTile("Scroll speed", value: settings.speedLabel, slider:
                    Slider(value: $settings.speed, in: 0.5...2, step: 0.1) { Text("Scroll speed") })
                sliderTile("Text size", value: settings.textSizeLabel, slider:
                    Slider(value: $settings.textSize, in: 1...4, step: 1) { Text("Text size") })
            }
            HStack(spacing: 10) {
                toggleTile("Mirror text", isOn: $settings.mirrored)
                if showsCountdown {
                    toggleTile("3-second countdown", isOn: $settings.countdown)
                }
            }
        }
        .foregroundStyle(Theme.paper)
    }

    private func sliderTile(_ title: String, value: String, slider: some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14)).foregroundStyle(Theme.dim)
            Text(value).font(Theme.display(26, bold: true)).lineLimit(1).minimumScaleFactor(0.7)
            slider.tint(Theme.amber)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func toggleTile(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(2)
                .minimumScaleFactor(0.8) // iOS 26 switches are wider, so shrink rather than split a word
        }
        .tint(Theme.amber)
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
