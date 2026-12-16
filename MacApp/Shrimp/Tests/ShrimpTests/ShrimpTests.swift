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

    func testDiscussionWithoutNewMessage() throws {
        var room = Room(title: "", members: pair)
        try room.begin("hedef")
        try room.accept("öneri", from: .claude)
        XCTAssertThrowsError(try room.continueDiscussion())
        try room.accept("eleştiri", from: .gpt)
        room.rounds = 3
        try room.continueDiscussion()
        XCTAssertEqual(room.lines.count, 3)
        XCTAssertEqual(room.pending.count, 6)
        XCTAssertTrue(try room.prompt().contains("eleştiri"))
        for index in 0..<6 {
            XCTAssertEqual(room.roundNumber, 1 + index / 2)
            try room.accept("yeni", from: index % 2 == 0 ? .claude : .gpt)
        }
        XCTAssertEqual(room.lines.filter { $0.service == nil }.count, 1)
        XCTAssertTrue(room.pending.isEmpty)
    }

    func testClaudeVisibleOnly() throws {
        let data = Data("""
        {"type":"custom-title","customTitle":"Deneme"}
        {"type":"user","message":{"content":"Başla"}}
        {"type":"user","isMeta":true,"message":{"content":"hidden"}}
        {"type":"user","message":{"content":[{"type":"tool_result","text":"private"}]}}
        {"type":"assistant","message":{"content":[{"type":"thinking","text":"private"},{"type":"text","text":"Sonuç"}]}}
        {"bad"
        """.utf8)
        let entry = try XCTUnwrap(History.parse(data, service: .claude, key: "test"))
        XCTAssertEqual(entry.title,"Deneme")
        XCTAssertEqual(entry.lines.map(\.text), ["Başla","Sonuç"])
    }

    func testCodexVisibleOnly() throws {
        let data = Data("""
        {"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"duplicate"}]}}
        {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","content":[{"type":"text","text":"görev"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","phase":"commentary","content":[{"type":"Text","text":"ara"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","phase":"final_answer","content":[{"type":"Text","text":"yanıt"}]}}}
        """.utf8)
        XCTAssertEqual(History.parse(data, service: .gpt, key: "x")?.lines.map(\.text), ["görev","yanıt"])
    }

    func testArchiveZip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let json = Data(#"[{"uuid":"id","name":"Test","chat_messages":[{"sender":"human","text":"Girdi"}]}]"#.utf8)
        let file = root.appendingPathComponent("conversations-000.json")
        let extra = root.appendingPathComponent("other.json")
        try json.write(to: file)
        try json.write(to: extra)
        let zip = root.appendingPathComponent("data.zip")
        _ = try History.pipe("/usr/bin/zip", ["-j",zip.path,file.path,extra.path])
        let rows = try Importer.read([zip])
        XCTAssertEqual(rows.count,1)
        XCTAssertEqual(rows.first?.title,"Test")
    }

    func testLocalIndex() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent(".claude/projects/sample")
        let side = project.appendingPathComponent("agent/subagents")
        try FileManager.default.createDirectory(at: side, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let data = Data(#"{"type":"user","message":{"content":"Başla"}}"#.utf8)
        for dir in [project, side] {
            try data.write(to: dir.appendingPathComponent(UUID().uuidString + ".jsonl"))
        }
        let index = History.scan(home: root)
        XCTAssertEqual(index.chats.count,1)
        XCTAssertEqual(index.chats.first?.title,"Başla")
        XCTAssertEqual(index.warnings,[])
    }

    func testContinuousMigrationNoCap() throws {
        var room = Room(title: "", members: pair)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(room)) as? [String:Any])
        old.removeValue(forKey:"automatic")
        room = try JSONDecoder().decode(Room.self, from: JSONSerialization.data(withJSONObject:old))
        XCTAssertTrue(room.isAutomatic)
        try room.begin("incele")
        for i in 0..<50 {
            XCTAssertEqual(room.roundNumber, i / 2 + 1)
            try room.accept("onay",from: i % 2 == 0 ? .claude : .gpt)
        }
        XCTAssertEqual(room.lines.count,51)
        XCTAssertEqual(room.pending,[.claude,.gpt])
    }

    @MainActor func testContinuousStopsOnlyOnUserStop() async throws {
        let disk = Disk(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let store = Workspace(disk:disk) { service,prompt in
            try await Task.sleep(for: .milliseconds(5))
            if service == .claude && prompt.contains("Tur 2.") { XCTAssertTrue(prompt.contains("denetim")) }
            return service == .gpt ? "denetim" : "düzeltme"
        }
        let room = Room(title:"",members:pair,automatic:true)
        store.start(room,input:"tek mesaj")
        for _ in 0..<200 {
            try await Task.sleep(for: .milliseconds(5))
            if (store.rooms.first?.lines.count ?? 0) > 15 { break }
        }
        XCTAssertEqual(store.running,room.id)
        store.stop()
        let final = try XCTUnwrap(store.rooms.first)
        XCTAssertGreaterThan(final.lines.count,15)
        XCTAssertEqual(final.lines.filter { $0.service == nil }.count,1)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(store.rooms.first?.lines.count,final.lines.count)
        XCTAssertNil(store.running)
    }

    func testDecisionOnAndOff() throws {
        var room = Room(title:"",members:pair,automatic:true)
        try room.begin("görev")
        try room.accept("Bütçe artsın mı?\n[[SHRIMP_ASK]]",from:.claude,ask:true)
        XCTAssertEqual(room.awaitingDecision,true)
        XCTAssertEqual(room.pending.first,.gpt)
        XCTAssertEqual(room.lines.last?.text,"Bütçe artsın mı?")
        try room.decide("bütçeyi koru")
        XCTAssertTrue(try room.prompt().contains("bütçeyi koru"))
        try room.accept("Plan?\n[[SHRIMP_ASK]]",from:.gpt,ask:false)
        XCTAssertEqual(room.awaitingDecision,false)
        XCTAssertEqual(room.roundNumber,2)
        XCTAssertFalse(try room.prompt(ask:false).contains("[[SHRIMP_ASK]]"))
    }

    @MainActor func testModelOverridePerRoom() throws {
        let disk = Disk(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let store = Workspace(disk:disk)
        let one = Room(title:"bir", members:pair)
        let two = Room(title:"iki", members:pair)
        try store.save(one); try store.save(two)
        var members = pair
        members[0].selectedModel = "sonnet"
        members[1].selectedModel = "gpt-5.4"
        try store.applyModels(members,to:one.id)
        let restored = Workspace(disk: disk)
        XCTAssertEqual(restored.rooms.first(where: { $0.id == one.id })?.members,members)
        XCTAssertEqual(restored.rooms.first(where: { $0.id == two.id })?.members,pair)
        members[0].selectedModel = "--help"
        XCTAssertThrowsError(try store.applyModels(members,to:one.id))
    }

    func testQuotaSources() throws {
        let c = try Quota.claude(Data(#"{"samples":[{"t":15000,"u":{"fh":11,"sd":22}},{"t":10000,"u":{"fh":10}}]}"#.utf8))
        XCTAssertEqual(c.windows.map(\.percent),[11,22])
        let g = try Quota.codex(["rateLimits":["primary":["windowDurationMins":300,"usedPercent":25.0],"secondary":["usedPercent":120.0]]])
        XCTAssertEqual(g.windows.map(\.percent),[25])
        XCTAssertEqual(g.windows.first?.label,"5 saat")
        XCTAssertThrowsError(try Quota.codex([:]))
    }
}
