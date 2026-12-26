import CoreText
import SwiftUI

/// Every colour and font in the app. Amber marks the script and your place in it,
/// red means recording, paper is the main button.
enum Theme {
    static let ink = Color(hex: 0x0C1A1D)
    static let panel = Color(hex: 0x14282C)
    static let raised = Color(hex: 0x2A4347)
    static let paper = Color(hex: 0xF6F4EF)
    static let dim = Color(hex: 0x93A8AB)
    static let next = Color(hex: 0xC3D0D1)
    static let amber = Color(hex: 0xFFB547)
    static let amberText = Color(hex: 0x4A3209)
    static let red = Color(hex: 0xFF4D4D)
    static let wall = Color(hex: 0x2B6B6E)

    /// Headings and script text.
    static func display(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "BricolageGrotesque-Bold" : "BricolageGrotesque-SemiBold", size: size)
    }

    static func registerFonts() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct RoundIconButton: View {
    let label: String
    let symbol: String
    var size: CGFloat = 44
    var background: Color = Theme.panel
    var foreground: Color = Theme.paper
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(background, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

struct WideButton: View {
    let title: String
    var background: Color = Theme.paper
    var foreground: Color = Theme.ink
    var showsRecordDot = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if showsRecordDot {
                    Circle().fill(Color(hex: 0xD92D2D)).frame(width: 16, height: 16)
                }
                Text(title).font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(background, in: Capsule())
        }
    }
}
