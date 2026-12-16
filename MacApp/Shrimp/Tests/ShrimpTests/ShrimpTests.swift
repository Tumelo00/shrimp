import XCTest
@testable import Shrimp

final class ShrimpTests: XCTestCase {
    let pair = [Member(service: .claude, role: "Yazılımcı"), Member(service: .gpt, role: "Müdür")]

    func testRounds() throws {
        var room = Room(title: "", members: pair, rounds: 2)
        try room.begin("Süre hesapla")
        XCTAssertEqual(room.pending, [.claude,.gpt,.claude,.gpt])
        XCTAssertThrowsError(try room.accept("yanlış sıra", from: .gpt))
        try room.accept("12 gün", from: .claude)
        XCTAssertTrue(try room.prompt().contains("12 gün"))
        XCTAssertTrue(try room.prompt().contains("rolün Müdür"))
        try room.accept("azalt", from: .gpt)
        try room.accept("10 gün", from: .claude)
        XCTAssertTrue(try room.prompt().contains("Son söz sende"))
        try room.accept("tamam", from: .gpt)
        XCTAssertThrowsError(try room.prompt())
        XCTAssertEqual(room.lines.count, 5)
    }

    func testInvalidJobs() {
        var room = Room(title: "", members: pair)
        XCTAssertThrowsError(try room.begin("    "))
        room.rounds = 6
        XCTAssertThrowsError(try room.begin("x"))
        room.rounds = 1
        room.members[0] = room.members[1]
        XCTAssertThrowsError(try room.begin("x"))
    }

    func testBoundedMemory() throws {
        var room = Room(title: "", members: pair)
        try room.begin("hedef")
        try room.accept(String(repeating: "ç", count: 60000) + "son", from: .claude)
        XCTAssertTrue(room.context().contains("son"))
        XCTAssertLessThan(room.context().count, 48100)
        XCTAssertTrue(try room.prompt().hasSuffix("hedef"))
    }

    func testActiveBranchOnly() throws {
        let json = """
        [{"title":"Test","id":"abc","current_node":"b","mapping":{
        "a":{"message":{"author":{"role":"user"},"content":{"parts":["Merhaba"]}}},
        "b":{"parent":"a","message":{"author":{"role":"assistant"},"content":{"parts":["Selam"]}}},
        "c":{"parent":"a","message":{"author":{"role":"assistant"},"content":{"parts":["Eski"]}}}}}]
        """
        let result = try Importer.parse(Data(json.utf8))
        XCTAssertEqual(result.first?.lines.map(\.text), ["Merhaba", "Selam"])
        XCTAssertEqual(result.first?.service, .gpt)
    }

    func testClaudeExport() throws {
        let data = Data(#"[{"uuid":"id","name":"Önceki","chat_messages":[{"sender":"human","text":"Test"},{"sender":"assistant","content":[{"type":"text","text":"Yanıt"}]}]}]"#.utf8)
        let result = try Importer.parse(data)
        XCTAssertEqual(result.first?.lines.map(\.text), ["Test","Yanıt"])
        XCTAssertEqual(result.first?.service, .claude)
    }

    func testAPIEnvelopes() throws {
        for (service, json) in [(Service.claude, #"{"content":[{"text":"ok"}]}"#),
                                (.gpt, #"{"output":[{"type":"message","content":[{"text":"ok"}]}]}"#),
                                (.gemini, #"{"candidates":[{"content":{"parts":[{"thought":true,"text":"hidden"},{"text":"ok"}]}}]}"#)] {
            let req = try API.request(service, model: service.defaultModel, key: "dummy-secret", prompt: "hi")
            XCTAssertEqual(req.url?.scheme, "https")
            XCTAssertFalse(req.url!.absoluteString.contains("dummy-secret"))
            XCTAssertEqual(try API.parse(service, data: Data(json.utf8)), "ok")
            XCTAssertThrowsError(try API.parse(service, data: Data("{}".utf8)))
        }
    }

    func testLocalProcess() async throws {
        let data = "Özel veri 💬 " + String(repeating: "a", count: 70000)
        let result = try await LocalCLI.call(URL(fileURLWithPath: "/bin/cat"), [], input: data, timeout: 5)
        XCTAssertEqual(result.text, data)
        XCTAssertEqual(result.code, 0)
    }

    func testTimeout() async {
        do {
            _ = try await LocalCLI.call(URL(fileURLWithPath: "/bin/sleep"), ["3"], timeout: 0.1)
            XCTFail("Unexpected result")
        } catch { XCTAssertTrue(error.localizedDescription.contains("zaman")) }
    }

    @MainActor func testAutoAndPersistence() async throws {
        let disk = Disk(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let store = Workspace(disk: disk) { service, prompt in
            if service == .gpt { XCTAssertTrue(prompt.contains("Öneri")) }
            return service == .claude ? "Öneri" : "Onay"
        }
        let room = Room(title: "", members: pair, rounds: 2)
        store.start(room, input: "Test")
        while store.running != nil { try await Task.sleep(for: .milliseconds(5)) }
        let restored = Workspace(disk: disk)
        XCTAssertEqual(restored.rooms.first?.lines.map(\.text), ["Test","Öneri","Onay","Öneri","Onay"])
        XCTAssertEqual(restored.rooms.first?.pending, [])
    }

    @MainActor func testFailResumeCancel() async throws {
        let disk = Disk(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let store = Workspace(disk: disk) { service, _ in
            if service == .gpt { throw Problem("limit") }
            return "bir"
        }
        store.start(Room(title: "", members: pair), input: "Test")
        while store.running != nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(store.issue, "limit")
        let restored = Workspace(disk: disk) { _,_ in
            try? await Task.sleep(for: .milliseconds(100))
            return "geç yanıt"
        }
        let room = try XCTUnwrap(restored.rooms.first)
        XCTAssertEqual(room.pending, [.gpt])
        restored.start(room)
        try await Task.sleep(for: .milliseconds(10))
        restored.stop()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(restored.rooms.first?.lines.count, 2)
        let retry = Workspace(disk: disk) { _,_ in "iki" }
        retry.start(try XCTUnwrap(retry.rooms.first))
        while retry.running != nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(retry.rooms.first?.lines.map(\.text), ["Test","bir","iki"])
    }

    @MainActor func testFilesDeduplicated() throws {
        let disk = Disk(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let store = Workspace(disk: disk)
        let urls = [disk.root, disk.root.appendingPathComponent("test.txt")]
        store.addFiles(urls)
        store.addFiles([urls[1]])
        XCTAssertEqual(store.files, urls.reversed())
        XCTAssertEqual(Workspace(disk: disk).files, store.files)
    }

    @MainActor func testCorruptStorePreserved() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("rooms.json")
        try Data("broken".utf8).write(to: url)
        let store = Workspace(disk: Disk(root: dir))
        XCTAssertThrowsError(try store.save(Room(title: "x", members: pair)))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "broken")
    }

    @MainActor func testSingleChatIntoGroup() async throws {
        let disk = Disk(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let store = Workspace(disk: disk) { _, prompt in
            XCTAssertFalse(prompt.contains("Son söz sende"))
            return "taslak"
        }
        store.newChat(.gpt)
        let single = try XCTUnwrap(store.rooms.first)
        store.start(single, input: "plan")
        while store.running != nil { try await Task.sleep(for: .milliseconds(5)) }
        let source = try XCTUnwrap(store.localSources.first)
        var group = Room(title: source.title, members: pair, lines: source.lines)
        try group.begin("incele")
        XCTAssertTrue(try group.prompt().contains("taslak"))
        XCTAssertEqual(source.lines.count, 2)
        XCTAssertEqual(group.lines.count, 3)
        store.togglePin(single.id)
        XCTAssertEqual(Workspace(disk: disk).pinned, [single.id])
        store.remove(single.id)
        XCTAssertTrue(store.pinned.isEmpty)
    }

    func testExternalSites() {
        XCTAssertEqual(Service.allCases.map { $0.home.host }, ["claude.ai", "chatgpt.com", "gemini.google.com"])
        XCTAssertTrue(Service.allCases.allSatisfy { $0.home.scheme == "https" })
    }
}
