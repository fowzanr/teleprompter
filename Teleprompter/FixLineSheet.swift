import SwiftUI

/// Picks the line of a take to record again. The amber card is where playback was paused.
struct FixLineSheet: View {
    let take: Take
    let playedTo: Double
    let choose: (Int) -> Void

    private var lines: [SpokenLine] { take.lines ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Fix a line").font(Theme.display(34, bold: true)).accessibilityAddTraits(.isHeader)
                Text(lines.isEmpty
                    ? "This take can’t be fixed line by line. It needs to be recorded in Voice mode from start to finish, with this version of the app or later."
                    : "Tap the line to record again. You get a new take, and this one is kept.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.next)
                    .padding(.bottom, 8)
                ForEach(lines.indices, id: \.self, content: card)
            }
            .foregroundStyle(Theme.paper)
            .padding(20)
            .padding(.top, 8)
        }
        .presentationDetents(lines.isEmpty ? [.height(220)] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.ink)
    }

    private func card(_ index: Int) -> some View {
        let isHere = index == lines.lastIndex { $0.start <= playedTo }
        return Button { choose(index) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(lines[index].text)
                    .font(Theme.display(21))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(timeLabel(lines[index].start))
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isHere ? Theme.amberText : Theme.dim)
            }
            .foregroundStyle(isHere ? Theme.ink : Theme.paper)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHere ? Theme.amber : Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
