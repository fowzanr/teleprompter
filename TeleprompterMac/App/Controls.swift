import SwiftUI

/// Speed, text size and toggles. Used under the script and in the recording settings.
struct PrompterControls: View {
    @Binding var settings: PrompterSettings
    var showsCountdown = true

    var body: some View {
        sliderTile("Scroll speed", value: settings.speedLabel) {
            Slider(value: $settings.speed, in: 0.5...2) { Text("Scroll speed") }
                .onChange(of: settings.speed) { settings.speed = (settings.speed * 10).rounded() / 10 }
        }
        sliderTile("Text size", value: settings.textSizeLabel) {
            Slider(value: $settings.textSize, in: 1...4) { Text("Text size") }
                .onChange(of: settings.textSize) { settings.textSize = settings.textSize.rounded() }
        }
        toggleTile("Mirror text", isOn: $settings.mirrored)
        if showsCountdown { toggleTile("3-second countdown", isOn: $settings.countdown) }
    }

    private func sliderTile(_ title: String, value: String, @ViewBuilder slider: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 14)).foregroundStyle(Theme.dim)
                Spacer(minLength: 4)
                Text(value).font(Theme.display(20, bold: true))
            }
            .lineLimit(1)
            slider().labelsHidden().tint(Theme.amber)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func toggleTile(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(Theme.amber)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Two choices in a capsule, such as Wide / Vertical.
struct ChoicePair<Value: Hashable>: View {
    struct Choice {
        let value: Value
        let title: String
        var symbol: String?
    }

    let label: String
    let choices: [Choice]
    let selected: Value
    var background: Color = Theme.panel
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let isOn = choice.value == selected
                Button { choose(choice.value) } label: {
                    HStack(spacing: 8) {
                        if let symbol = choice.symbol { Image(systemName: symbol) }
                        Text(choice.title)
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isOn ? Theme.ink : Theme.paper)
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                    .background(isOn ? Theme.paper : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(4)
        .background(background, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Gives access to the window a view is in.
struct WindowReader: NSViewRepresentable {
    let found: (NSWindow) -> Void

    final class Finder: NSView {
        var found: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            guard let window else { return }
            // Waits for SwiftUI to finish this update before the window is moved or resized.
            DispatchQueue.main.async { [found] in found?(window) }
        }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.found = found
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}
