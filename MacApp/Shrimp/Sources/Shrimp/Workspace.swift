import SwiftUI
import UniformTypeIdentifiers

enum Page: Hashable { case home, web(Service), room(UUID), files, accounts, archive, settings, usage }
enum Sheet: Identifiable {
    case group(Archive?), source(Archive), models(Room)
    var id: String {
        switch self {
        case .group(let source): return "group" + (source?.id ?? "")
        case .source(let source): return source.id
        case .models(let room): return room.id.uuidString
        }
    }
}

struct Disk {
    let root: URL
    static let live: Disk = {
        let support = URL.applicationSupportDirectory
        let previous = support.appendingPathComponent("Shrimp Groups")
        let root = FileManager.default.fileExists(atPath: previous.path) ? previous : support.appendingPathComponent("Shrimp")
        return Disk(root: root)
    }()
    func load<T:Decodable>(_ name: String, as: T.Type, fallback: T) throws -> T {
        let path = root.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: path.path) else { return fallback }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: path))
    }
    func save<T:Encodable>(_ value: T, _ name: String) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: root.appendingPathComponent(name), options: .atomic)
    }
}

@MainActor
final class Workspace: ObservableObject {
    @Published var page: Page? = .home
    @Published var sheet: Sheet?
    @Published var issue: String?
    @Published var rooms: [Room] = []
    @Published var sources: [Archive] = []
    @Published var files: [URL] = []
    @Published var preview: URL?
    @Published var importing = false
    @Published var history = HistoryIndex()
    @Published var scanning = false
    var combined: [Archive] { history.chats + sources }

    func refreshHistory(force: Bool = false) {
        guard !scanning, force || (history.scannedAt?.timeIntervalSinceNow ?? -120) < -60 else { return }
        scanning = true
        Task {
            let result = await Task.detached(priority: .utility) { History.scan() }.value
            history = result
            scanning = false
        }
    }

    func continueChat(_ source: Archive) {
        let room = Room(title: source.title, members: [Member(service: source.service, role: "Asistan")], lines: source.lines)
        do { try save(room); sheet = nil; page = .room(room.id) }
        catch { issue = error.localizedDescription }
    }

    func configure(_ original: Room, automatic: Bool, rounds: Int) {
        guard running != original.id, (1...5).contains(rounds) else { return }
        var room = original
        room.pending = []
        room.awaitingDecision = false
        room.automatic = automatic
        room.rounds = rounds
        do { try save(room) } catch { issue = error.localizedDescription }
    }

    func discuss(_ original: Room) {
        guard running == nil else { return }
        var room = original
        do { try room.continueDiscussion(); start(room) }
        catch { issue = error.localizedDescription }
    }
    @Published var running: UUID?
    @Published var revision = 0
    @Published var drafts: [UUID:String] = [:]
    @Published var manual: [UUID:String] = [:]
    private var worker: Task<Void,Never>?
    private var generation = UUID()
    private var locked = Set<String>()
    private let disk: Disk
    @Published var pinned: [UUID] = []
    @Published var current: Service = .claude
    var localSources: [Archive] {
        rooms.compactMap { room in
            guard !room.lines.isEmpty, let agent = room.members.first else { return nil }
            return Archive(id: room.id.uuidString, service: agent.id, title: room.title, lines: room.lines, team: room.members)
        }
    }
    typealias Respond = (Service, String) async throws -> String
    private let respond: Respond?

    var askImportant: Bool { UserDefaults.standard.object(forKey: "askImportant") as? Bool ?? true }

    func reply(_ service: Service, prompt: String, model: String?) async throws -> String {
        if let respond { return try await respond(service, prompt) }
        switch service.mode {
        case .subscription: return try await LocalCLI.answer(service, prompt: prompt, model: model)
        case .api: return try await API.answer(service, prompt: prompt, model: model)
        case .manual: throw Problem("Elle aktarım seçili.")
        }
    }

    func answerDecision(_ original: Room, choice: String) {
        guard running == nil else { return }
        var room = original
        do { try room.decide(choice); start(room) }
        catch { issue = error.localizedDescription }
    }

    func applyModels(_ members: [Member], to id: UUID) throws {
        guard var room = rooms.first(where: { $0.id == id }), members.map(\.id) == room.members.map(\.id),
              members.allSatisfy({ $0.selectedModel.map(validModel) ?? true }) else {
            throw Problem("Model kimliğini kontrol et.")
        }
        room.members = members
        try save(room)
    }

    init(disk: Disk = .live, respond: Respond? = nil) {
        self.disk = disk
        self.respond = respond
        rooms = read("rooms.json")
        for index in rooms.indices where rooms[index].automatic == nil && !rooms[index].pending.isEmpty {
            rooms[index].automatic = false
        }
        sources = read("imports.json")
        files = read("files.json")
        pinned = read("pins.json")
    }

    private func read<T:Decodable>(_ name: String) -> [T] {
        do { return try disk.load(name, as: [T].self, fallback: []) }
        catch {
            locked.insert(name)
            issue = "\(name) okunamadı. Veriyi korumak için bu listeye yazma kapatıldı."
            return []
        }
    }

    private func write<T:Encodable>(_ value: T, _ name: String) throws {
        guard !locked.contains(name) else { throw Problem("\(name) okunamadığı için kayıt engellendi.") }
        try disk.save(value, name)
    }

    func openWebsite(_ service: Service) {
        if !NSWorkspace.shared.open(service.home) { issue = "Varsayılan tarayıcı açılamadı." }
    }

    func togglePin(_ id: UUID) {
        let ids = pinned.contains(id) ? pinned.filter { $0 != id } : pinned + [id]
        do { try write(ids, "pins.json"); pinned = ids } catch { issue = error.localizedDescription }
    }

    func newChat(_ service: Service) {
        let room = Room(title: "", members: [Member(service: service, role: "Asistan")])
        do { try save(room); page = .room(room.id); current = service }
        catch { issue = error.localizedDescription }
    }

    func save(_ room: Room) throws {
        var updated = rooms.filter { $0.id != room.id }
        updated.insert(room, at: 0)
        try write(updated, "rooms.json")
        rooms = updated
    }

    func remove(_ id: UUID) {
        guard running != id else { return }
        do {
            let updated = rooms.filter { $0.id != id }
            try write(updated, "rooms.json")
            if page == .room(id) { page = .home }
            rooms = updated
            if pinned.contains(id) { togglePin(id) }
            drafts[id] = nil
            manual[id] = nil
        } catch { issue = error.localizedDescription }
    }

    func start(_ original: Room, input: String? = nil, manualText: String? = nil) {
        guard running == nil else { return }
        var room = original
        do {
            if let input { try room.begin(input) }
            if room.awaitingDecision == true { return }
            if let manualText, let next = room.pending.first {
                try room.accept(manualText, from: next, ask: askImportant)
            }
            try save(room)
            if input != nil { drafts[room.id] = nil }
            manual[room.id] = nil
        } catch { issue = error.localizedDescription; return }
        let token = UUID()
        generation = token
        running = room.id
        worker = Task {
            defer { if token == generation { running = nil; worker = nil } }
            do {
                while let service = room.pending.first {
                    try Task.checkCancellation()
                    if service.mode == .manual { return }
                    if let latest = rooms.first(where: { $0.id == room.id }) { room.members = latest.members }
                    let selected = room.members.first(where: { $0.id == service })?.selectedModel
                    let model = selected ?? (service.mode == .api ? service.model : nil)
                    let answer = try await reply(service, prompt: room.prompt(ask: askImportant), model: model)
                    try Task.checkCancellation()
                    guard token == generation else { return }
                    if let latest = rooms.first(where: { $0.id == room.id }) { room.members = latest.members }
                    try room.accept(answer, from: service, ask: askImportant, model: model)
                    try save(room)
                    if room.awaitingDecision == true { return }
                    await Task.yield()
                    if room.isAutomatic && room.pending.count == room.members.count && respond == nil {
                        try await Task.sleep(for: .seconds(2))
                    }
                }
            } catch {
                if token == generation && !Task.isCancelled { issue = error.localizedDescription }
            }
        }
    }

    func stop() {
        generation = UUID()
        worker?.cancel()
        worker = nil
        running = nil
    }

    func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .zip]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        importing = true
        Task {
            defer { importing = false }
            do {
                let entries = try await Task.detached { try Importer.read(urls) }.value
                var seen = Set<String>()
                let merged = (entries + sources).filter { seen.insert($0.id).inserted }
                try write(merged, "imports.json")
                sources = merged
                page = .archive
            } catch { issue = error.localizedDescription }
        }
    }

    func forget(_ source: Archive) {
        let kept = sources.filter { $0.id != source.id }
        do { try write(kept, "imports.json"); sources = kept } catch { issue = error.localizedDescription }
    }

    func chooseFiles(downloads: Bool = false) {
        let panel = NSOpenPanel()
        if downloads { panel.directoryURL = URL.downloadsDirectory }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { addFiles(panel.urls) }
    }

    func addFiles(_ urls: [URL]) {
        guard let url = urls.first else { return }
        var seen = Set<URL>()
        let updated = (urls + files).filter { seen.insert($0).inserted }
        do { try write(updated, "files.json"); files = updated; preview = url; page = .files }
        catch { issue = error.localizedDescription }
    }

    func forgetFile(_ url: URL) {
        let updated = files.filter { $0 != url }
        do {
            try write(updated, "files.json")
            files = updated
            if preview == url { preview = updated.first }
        } catch { issue = error.localizedDescription }
    }
}
