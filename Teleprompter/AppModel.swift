import SwiftUI

struct ScriptDocument: Codable, Equatable {
    var title: String
    var body: String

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
    enum Screen { case setup, record, review }

    @Published var screen: Screen = .setup
    @Published var script: ScriptDocument { didSet { save(script, key: "script") } }
    @Published var settings: PrompterSettings { didSet { save(settings, key: "settings") } }
    @Published private(set) var takes: [Take] { didSet { save(takes, key: "takes") } }
    @Published var selectedTakeID: UUID?
    /// Shows a short explanation on the review screen.
    @Published var takeWasInterrupted = false

    init() {
        script = Self.load("script") ?? .sample
        settings = Self.load("settings") ?? PrompterSettings()
        let stored: [Take] = Self.load("takes") ?? []
        takes = stored.filter { FileManager.default.fileExists(atPath: $0.url.path) }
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
            scriptTitle: script.title
        )
        takes.append(take)
        selectedTakeID = take.id
    }

    func deleteTake(_ take: Take) {
        try? FileManager.default.removeItem(at: take.url)
        takes.removeAll { $0.id == take.id }
        selectedTakeID = takes.last?.id
        if takes.isEmpty { screen = .setup }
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
