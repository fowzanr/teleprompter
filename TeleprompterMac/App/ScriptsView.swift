import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Every script on the left, the open one on the right, and how to film it below.
struct ScriptsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var filming: FilmingChoices
    @StateObject private var devices = Devices()
    @State private var isImporting = false
    @State private var importFailed = false
    @State private var scriptToDelete: ScriptDocument?

    private var summary: String {
        let pace = model.settings.wordsPerMinute
        return "\(model.script.summary(wordsPerMinute: pace)) at \(Int(pace.rounded())) words a minute"
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 300)
            VStack(spacing: 0) {
                scriptPage
                controls
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText], onCompletion: importScript)
        .alert("That file couldn't be opened", isPresented: $importFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose a plain text (.txt) file.")
        }
        .confirmationDialog(
            "Delete “\(scriptToDelete?.displayTitle ?? "")”?",
            isPresented: Binding(get: { scriptToDelete != nil }, set: { if !$0 { scriptToDelete = nil } }),
            presenting: scriptToDelete
        ) { script in
            Button("Delete script", role: .destructive) {
                withAnimation { model.deleteScript(script) }
            }
        } message: { _ in
            Text("This can’t be undone. Takes you recorded with it are kept.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text("Scripts")
                    .font(Theme.display(32, bold: true))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !model.takes.isEmpty {
                    RoundIconButton(label: "Your takes", symbol: "film") { model.showTakes() }
                        .help("Your takes")
                }
                RoundIconButton(label: "Import script", symbol: "square.and.arrow.down") { isImporting = true }
                    .help("Import a text file")
            }
            .padding(.horizontal, 20)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.scriptsByLastEdit) { script in
                        card(script)
                    }
                    if model.scripts.isEmpty {
                        Text("No scripts yet. Write a new one, or import a text file.")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.next)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
            }

            Button { model.addScript() } label: {
                Text("New script")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.raised, in: Capsule())
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 52)
        .padding(.bottom, 20)
    }

    private func card(_ script: ScriptDocument) -> some View {
        let isCurrent = script.id == model.currentScriptID
        return Button { open(script) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(script.displayTitle).font(Theme.display(21, bold: true)).lineLimit(2)
                if !script.body.isEmpty {
                    Text(script.body)
                        .font(.system(size: 14))
                        .foregroundStyle(isCurrent ? Theme.amberText : Theme.next)
                        .lineLimit(2)
                }
                Text(script.summary(wordsPerMinute: model.settings.wordsPerMinute))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isCurrent ? Theme.amberText : Theme.dim)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(isCurrent ? Theme.ink : Theme.paper)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isCurrent ? Theme.amber : Theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .contextMenu {
            Button("Delete script…", role: .destructive) { scriptToDelete = script }
        }
    }

    /// Opening another script drops a new one that was never filled in.
    private func open(_ script: ScriptDocument) {
        let previous = model.script
        guard previous.id != script.id else { return }
        model.open(script)
        if previous.isBlank { model.deleteScript(previous) }
    }

    private func importScript(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            importFailed = true
            return
        }
        model.addScript(title: url.deletingPathExtension().lastPathComponent, body: text)
    }

    // MARK: Script

    private var scriptPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.scripts.isEmpty {
                TextField("Title", text: $model.script.title, prompt: Text("Title").foregroundStyle(Theme.amberText.opacity(0.7)))
                    .textFieldStyle(.plain)
                    .font(Theme.display(48, bold: true))
                Text(summary)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.amberText)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                TextEditor(text: $model.script.body)
                    .font(Theme.display(30))
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .padding(.leading, -5) // lines the text up with the title
                    .frame(maxWidth: 800)
                    .accessibilityLabel("Script text")
                    .overlay(alignment: .topLeading) {
                        if model.script.body.isEmpty {
                            Text("Write or paste your script")
                                .font(Theme.display(30))
                                .foregroundStyle(Theme.amberText.opacity(0.7))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .id(model.currentScriptID) // so undo never crosses from one script to another
            }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .environment(\.colorScheme, .light)
        .padding(.leading, 56)
        .padding(.trailing, 40)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.amber, in: UnevenRoundedRectangle(bottomLeadingRadius: 36, style: .continuous))
    }

    // MARK: Filming

    private var controls: some View {
        let microphone = Devices.microphone(withID: filming.microphoneID)
        return VStack(spacing: 12) {
            HStack(spacing: 10) { PrompterControls(settings: $model.settings) }
            HStack(spacing: 10) {
                ChoicePair(
                    label: "Video shape",
                    choices: [
                        .init(value: VideoShape.wide, title: "Wide", symbol: "rectangle"),
                        .init(value: .vertical, title: "Vertical", symbol: "rectangle.portrait"),
                    ],
                    selected: filming.shape
                ) { filming.shape = $0 }
                DevicePicker(label: "Camera", symbol: "video", devices: devices.cameras, current: Devices.camera(withID: filming.cameraID)) { filming.cameraID = $0 }
                DevicePicker(label: "Microphone", symbol: "mic", devices: devices.microphones, current: microphone) { filming.microphoneID = $0 }
                Button {
                    filming.startFresh(microphoneID: microphone?.uniqueID)
                    model.startRecording()
                } label: {
                    HStack(spacing: 12) {
                        Circle().fill(Theme.red).frame(width: 14, height: 14)
                        Text("Start recording").font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(width: 220, height: 54)
                    .background(Theme.paper, in: Capsule())
                }
                .disabled(model.script.wordCount == 0)
                .opacity(model.script.wordCount == 0 ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
    }
}

/// Shows the camera or microphone in use. Clicking it lists the others.
private struct DevicePicker: View {
    let label: String
    let symbol: String
    let devices: [AVCaptureDevice]
    let current: AVCaptureDevice?
    let choose: (String) -> Void
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                Text(current?.localizedName ?? "No \(label.lowercased())").lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.panel, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel("\(label): \(current?.localizedName ?? "none")")
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            VStack(spacing: 2) {
                ForEach(devices, id: \.uniqueID) { device in
                    row(device)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.paper)
            .frame(width: 280)
            .padding(10)
            .background(Theme.ink)
        }
    }

    private func row(_ device: AVCaptureDevice) -> some View {
        let isCurrent = device.uniqueID == current?.uniqueID
        return Button {
            choose(device.uniqueID)
            isOpen = false
        } label: {
            HStack {
                Text(device.localizedName).lineLimit(1)
                Spacer(minLength: 8)
                if isCurrent { Image(systemName: "checkmark").foregroundStyle(Theme.amber) }
            }
            .font(.system(size: 15, weight: isCurrent ? .semibold : .regular))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isCurrent ? Theme.panel : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(device.localizedName)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
