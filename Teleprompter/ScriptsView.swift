import SwiftUI
import UniformTypeIdentifiers

/// Every script, most recently edited first. The amber card is the one you had open last.
struct ScriptsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isImporting = false
    @State private var scriptToDelete: ScriptDocument?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if model.scripts.isEmpty { emptyMessage } else { list }
            WideButton(title: "New script") { model.addScript() }
                .padding(.horizontal, 20)
        }
        .foregroundStyle(Theme.paper)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .scriptImporter(isPresented: $isImporting)
        .confirmationDialog(
            "Delete “\(scriptToDelete?.displayTitle ?? "")”?",
            isPresented: Binding(get: { scriptToDelete != nil }, set: { if !$0 { scriptToDelete = nil } }),
            titleVisibility: .visible,
            presenting: scriptToDelete
        ) { script in
            Button("Delete script", role: .destructive) {
                withAnimation { model.deleteScript(script) }
            }
        } message: { _ in
            Text("This can’t be undone. Takes you recorded with it are kept.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if !model.takes.isEmpty {
                    RoundIconButton(label: "Your takes", symbol: "film") { model.showTakes() }
                }
                Spacer()
                RoundIconButton(label: "Import script", symbol: "square.and.arrow.down") { isImporting = true }
            }
            Text("Scripts")
                .font(Theme.display(44, bold: true))
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 20)
    }

    private var list: some View {
        List {
            ForEach(model.scriptsByLastEdit) { script in
                ScriptCard(
                    script: script,
                    summary: script.summary(wordsPerMinute: model.settings.wordsPerMinute),
                    isCurrent: script.id == model.currentScriptID
                ) { model.open(script) }
                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions(allowsFullSwipe: false) {
                        // Not a destructive role: the row must stay until the question is answered.
                        Button("Delete", systemImage: "trash") { scriptToDelete = script }
                            .tint(Theme.red)
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var emptyMessage: some View {
        Text("No scripts yet. Write a new one, or import a text file.")
            .font(.system(size: 17))
            .foregroundStyle(Theme.next)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ScriptCard: View {
    let script: ScriptDocument
    let summary: String
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(script.displayTitle)
                    .font(Theme.display(26, bold: true))
                    .lineLimit(2)
                if !script.body.isEmpty {
                    Text(script.body)
                        .font(.system(size: 15))
                        .foregroundStyle(isCurrent ? Theme.amberText : Theme.next)
                        .lineLimit(2)
                }
                Text(summary)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isCurrent ? Theme.amberText : Theme.dim)
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(isCurrent ? Theme.ink : Theme.paper)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isCurrent ? Theme.amber : Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

extension View {
    /// Picks a text file and opens it as a new script. Existing scripts are never replaced.
    func scriptImporter(isPresented: Binding<Bool>) -> some View {
        modifier(ScriptImporter(isPresented: isPresented))
    }
}

private struct ScriptImporter: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Binding var isPresented: Bool
    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.plainText], onCompletion: importScript)
            .alert("That file couldn't be opened", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Choose a plain text (.txt) file.")
            }
    }

    private func importScript(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            failed = true
            return
        }
        model.addScript(title: url.deletingPathExtension().lastPathComponent, body: text)
    }
}
