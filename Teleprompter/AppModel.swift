import SwiftUI

struct ScriptDocument: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var body: String
    var editedAt = Date()

    var displayTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : title }

    var isBlank: Bool { (title + body).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var wordCount: Int {
        ScriptText(body).words.filter { $0.text.contains { $0.isLetter || $0.isNumber } }.count
    }

    /// For example "36 words · about 15 s".
    func summary(wordsPerMinute pace: Double) -> String {
        let count = wordCount
        let seconds = Int((Double(count) / pace * 60).rounded(.up))
        let length = seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min \(seconds % 60) s"
        return "\(count) \(count == 1 ? "word" : "words") · about \(length)"
    }

    static let sample = ScriptDocument(
        title: "Project intro",
        body: "Hi, I'm [YOUR NAME]. Today I'll walk you through three things I learned while building this project. First, start smaller than you think. Second, show your work early. And third, keep a script — like this one."
    )
}

struct PrompterSettings: Codable, Equatable {
    var speed: Double = 1.0
    /// 1 to 4.
    var textSize: Double = 3
    var mirrored = false
    var countdown = true
    var followsVoice = true

    static let baseWordsPerMinute = 150.0

    var wordsPerMinute: Double { Self.baseWordsPerMinute * speed }
    var speedLabel: String { String(format: "%.1f×", speed) }
    var fontSize: CGFloat { [22, 26, 30, 36][sizeIndex] }
    var textSizeLabel: String { ["Small", "Medium", "Large", "Extra large"][sizeIndex] }

    private var sizeIndex: Int { min(max(Int(textSize.rounded()) - 1, 0), 3) }
}

struct Take: Codable, Identifiable, Equatable {
    let id: UUID
    let number: Int
    let fileName: String
    let duration: Double
    let scriptTitle: String
    /// The script it was recorded from. That script may have been deleted since.
    var scriptID: UUID?

    var url: URL { Take.folder.appendingPathComponent(fileName) }

    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}

func timeLabel(_ seconds: Double, padded: Bool = false) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    return String(format: padded ? "%02d:%02d" : "%d:%02d", total / 60, total % 60)
}

@MainActor
final class AppModel: ObservableObject {
    enum Screen { case scripts, setup, record, review }

    @Published var screen: Screen = .setup {
        didSet { if screen == .review { openedTakesFromList = oldValue == .scripts } }
    }
    private var openedTakesFromList = false
    @Published private(set) var scripts: [ScriptDocument] { didSet { save(scripts, key: "scripts") } }
    @Published private(set) var currentScriptID: UUID? { didSet { save(currentScriptID, key: "currentScriptID") } }
    @Published var settings: PrompterSettings { didSet { save(settings, key: "settings") } }
    @Published private(set) var takes: [Take] { didSet { save(takes, key: "takes") } }
    @Published var selectedTakeID: UUID?
    /// Shows a short explanation on the review screen.
    @Published var takeWasInterrupted = false

    init() {
        settings = Self.load("settings") ?? PrompterSettings()
        var stored: [Take] = Self.load("takes") ?? []
        stored.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }

        if let saved: [ScriptDocument] = Self.load("scripts") {
            let kept = saved.filter { !$0.isBlank }
            let lastOpened: UUID? = Self.load("currentScriptID")
            scripts = kept
            currentScriptID = kept.contains { $0.id == lastOpened } ? lastOpened : kept.first?.id
            takes = stored
            if kept.isEmpty { screen = .scripts }
        } else {
            // First launch, or the first launch since the app held a single script.
            let old: SingleScript? = Self.load("script")
            let first = old.map { ScriptDocument(title: $0.title, body: $0.body) } ?? .sample
            for index in stored.indices { stored[index].scriptID = first.id }
            scripts = [first]
            currentScriptID = first.id
            takes = stored
            // Property observers don't run inside init.
            save(scripts, key: "scripts")
            save(currentScriptID, key: "currentScriptID")
            save(takes, key: "takes")
        }
    }

    /// How the script was saved before there was a list.
    private struct SingleScript: Decodable {
        let title: String
        let body: String
    }

    // MARK: Scripts

    /// The open script.
    var script: ScriptDocument {
        get { scripts.first { $0.id == currentScriptID } ?? ScriptDocument(title: "", body: "") }
        set {
            guard let index = scripts.firstIndex(where: { $0.id == newValue.id }), scripts[index] != newValue else { return }
            var edited = newValue
            edited.editedAt = Date()
            scripts[index] = edited
        }
    }

    var scriptsByLastEdit: [ScriptDocument] { scripts.sorted { $0.editedAt > $1.editedAt } }

    func open(_ script: ScriptDocument) {
        currentScriptID = script.id
        screen = .setup
    }

    func addScript(title: String = "", body: String = "") {
        let script = ScriptDocument(title: title, body: body)
        scripts = scripts.filter { !$0.isBlank } + [script]
        open(script)
    }

    /// Its takes are kept.
    func deleteScript(_ script: ScriptDocument) {
        scripts.removeAll { $0.id == script.id }
        if currentScriptID == script.id { currentScriptID = scriptsByLastEdit.first?.id }
    }

    /// Goes back to the list. A new script that was never filled in is dropped.
    func showScripts() {
        if script.isBlank { deleteScript(script) }
        screen = .scripts
    }

    // MARK: Takes

    func showTakes() {
        screen = .review
    }

    func closeReview() {
        screen = scripts.isEmpty || openedTakesFromList ? .scripts : .setup
    }

    func canRetake(_ take: Take) -> Bool {
        scripts.contains { $0.id == take.scriptID }
    }

    /// Records again with the script this take came from.
    func retake(_ take: Take) {
        guard canRetake(take) else { return }
        currentScriptID = take.scriptID
        screen = .record
    }

    var selectedTake: Take? {
        takes.first { $0.id == selectedTakeID } ?? takes.last
    }

    func addTake(url: URL, duration: Double) {
        let take = Take(
            id: UUID(),
            number: (takes.map(\.number).max() ?? 0) + 1,
            fileName: url.lastPathComponent,
            duration: duration,
            scriptTitle: script.displayTitle,
            scriptID: script.id
        )
        takes.append(take)
        selectedTakeID = take.id
    }

    func deleteTake(_ take: Take) {
        try? FileManager.default.removeItem(at: take.url)
        takes.removeAll { $0.id == take.id }
        selectedTakeID = takes.last?.id
        if takes.isEmpty { closeReview() }
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
