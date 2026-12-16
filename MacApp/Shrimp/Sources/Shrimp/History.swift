import Foundation
import SQLite3

// Keep local transcripts in memory. Only an explicit continuation makes a Shrimp copy.
struct HistoryIndex {
    var chats = [Archive]()
    var warnings = [String]()
    var scannedAt: Date?
}

enum History {
    typealias Object = [String: Any]
    static let limit = 150_000_000

    static func pipe(_ executable: String, _ args: [String], maxBytes: Int = limit) throws -> Data {
        let job = Process()
        let pipe = Pipe()
        job.executableURL = URL(fileURLWithPath: executable)
        job.arguments = args
        job.standardInput = FileHandle.nullDevice
        job.standardError = FileHandle.nullDevice
        job.standardOutput = pipe
        job.environment = ["PATH": "/usr/bin:/bin", "LANG":"en_US.UTF-8"]
        try job.run()
        defer {
            try? pipe.fileHandleForReading.close()
            if job.isRunning { job.terminate() }
        }
        var data = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            try Task.checkCancellation()
            guard data.count + chunk.count <= maxBytes else { throw Problem("Açılan dosya boyut sınırını aşıyor.") }
            data.append(chunk)
        }
        job.waitUntilExit()
        guard job.terminationStatus == 0 else { throw Problem("Sıkıştırılmış dosya okunamadı.") }
        return data
    }

    static func exportedZIP(_ url: URL) throws -> [Archive] {
        let listing = try pipe("/usr/bin/unzip", ["-Z1", url.path], maxBytes: 16_000_000)
        let entries = String(decoding: listing, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init).filter {
            $0.range(of: #"^(?:[a-zA-Z0-9 _.-]+/)*conversations(?:[-_]?[0-9]+)?\.json$"#, options: .regularExpression) != nil
        }
        guard !entries.isEmpty, entries.count <= 256 else { throw Problem("ZIP içinde conversations JSON dosyası bulunamadı veya parça sayısı çok fazla.") }
        var imported = [Archive]()
        var left = 500_000_000
        for entry in entries {
            let data = try pipe("/usr/bin/unzip", ["-p", url.path, entry], maxBytes: min(left, limit))
            left -= data.count
            imported += try autoreleasepool { try Importer.parse(data) }
        }
        return imported
    }

    static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> HistoryIndex {
        var result = HistoryIndex()
        let fm = FileManager.default
        let zstd = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"].first { fm.isExecutableFile(atPath: $0) }
        let names = codexNames(home.appendingPathComponent(".codex"))
        var failures = 0, compressed = 0
        var files: [(Date, Service, URL, String)] = []
        for (dir, service) in [(".claude/projects",Service.claude),(".codex/sessions",.gpt),(".codex/archived_sessions",.gpt)] {
            let root = home.appendingPathComponent(dir).resolvingSymlinksInPath()
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey], options: [.skipsHiddenFiles,.skipsPackageDescendants], errorHandler: { _,_ in failures += 1; return true }) else { failures += 1; continue }
            for case let url as URL in enumerator {
                if service == .claude && enumerator.level == 2 && url.hasDirectoryPath { enumerator.skipDescendants(); continue }
                let name = url.lastPathComponent
                guard (service == .claude ? enumerator.level == 2 : name.hasPrefix("rollout-")),
                      name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"),
                      let properties = try? url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey]),
                      properties.isRegularFile == true, properties.isSymbolicLink != true else { continue }
                let stem = name.components(separatedBy: ".jsonl")[0]
                let id = String(stem.suffix(36)).lowercased()
                guard UUID(uuidString: id) != nil else { continue }
                files.append((properties.contentModificationDate ?? .distantPast, service, url, id))
            }
        }
        var seen = Set<String>()
        for (date,service,url,id) in files.sorted(by: { $0.0 > $1.0 }) {
            if Task.isCancelled { break }
            let key = service.client + ":" + id
            if seen.contains(key) { continue }
            do {
                let data: Data
                if url.pathExtension == "zst" {
                    guard let zstd else { compressed += 1; continue }
                    data = try pipe(zstd, ["-q","-d","-c","-M128MB","--",url.path])
                } else {
                    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { failures += 1; continue }
                    data = try Data(contentsOf: url, options: .mappedIfSafe)
                }
                if let chat = parse(data, service: service, key: key, name: service == .gpt ? names[id] : nil, date: date) {
                    result.chats.append(chat)
                    seen.insert(key)
                }
            } catch { failures += 1 }
        }
        if compressed > 0 { result.warnings.append("\(compressed) Codex kaydı için zstd bulunamadı.") }
        if failures > 0 { result.warnings.append("\(failures) yerel kayıt okunamadı.") }
        result.scannedAt = Date()
        return result
    }

    private static func codexNames(_ root: URL) -> [String:String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var names = [String:String]()
        for file in files where file.lastPathComponent.range(of: #"^state_[0-9]+\.sqlite$"#, options: .regularExpression) != nil {
            guard (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
            var db: OpaquePointer?
            defer { sqlite3_close(db) }
            guard sqlite3_open_v2(file.absoluteString + "?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { continue }
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, "SELECT id, title FROM threads WHERE title IS NOT NULL", -1, &statement, nil) == SQLITE_OK else { continue }
            while sqlite3_step(statement) == SQLITE_ROW {
                if let id = sqlite3_column_text(statement,0), let title = sqlite3_column_text(statement,1) {
                    names[String(cString: id).lowercased()] = String(cString: title)
                }
            }
        }
        return names
    }

    static func parse(_ data: Data, service: Service, key: String, name: String? = nil, date: Date = Date()) -> Archive? {
        var lines = [Line](), fallback = [Line]()
        var title = name ?? ""
        var seen = Set<String>()
        var offset = data.startIndex
        while offset < data.endIndex {
            let end = data[offset...].firstIndex(of: 10) ?? data.endIndex
            let start = offset
            offset = end + 1
            if end <= start || end - start > 12_000_000 { continue }
            autoreleasepool {
                guard let row = (try? JSONSerialization.jsonObject(with: data[start..<end])) as? Object,
                      let kind = row["type"] as? String else { return }
                if service == .claude {
                    if kind == "custom-title", let value = row["customTitle"] as? String { title = value }
                    guard ["user","assistant"].contains(kind), row["isMeta"] as? Bool != true,
                          row["isSidechain"] as? Bool != true, row["isCompactSummary"] as? Bool != true,
                          row["toolUseResult"] == nil, let message = row["message"] as? Object,
                          let body = visibleText(message["content"], service: service) else { return }
                    if let uuid = row["uuid"] as? String, !seen.insert(uuid).inserted { return }
                    lines.append(Importer.line(service, kind == "user", body))
                } else if let payload = row["payload"] as? Object {
                    if kind == "event_msg", payload["type"] as? String == "item_completed",
                       let item = payload["item"] as? Object, let type = item["type"] as? String,
                       ["UserMessage","AgentMessage"].contains(type),
                       (item["phase"] as? String ?? "final_answer") == "final_answer",
                       let body = visibleText(item["content"], service: service) {
                        if let uuid = item["id"] as? String, !seen.insert(uuid).inserted { return }
                        lines.append(Importer.line(service, type == "UserMessage", body))
                    } else if kind == "response_item", payload["type"] as? String == "message",
                              let role = payload["role"] as? String, ["user","assistant"].contains(role),
                              (payload["phase"] as? String ?? "final_answer") == "final_answer",
                              let body = visibleText(payload["content"], service: service) {
                        fallback.append(Importer.line(service, role == "user", body))
                    }
                }
            }
        }
        if lines.isEmpty { lines = fallback }
        guard let first = lines.first(where: { $0.service == nil }) else { return nil }
        if title.clean.isEmpty || title.hasPrefix("# AGENTS.md") { title = first.text }
        return Archive(id: key, service: service, title: String(title.clean.prefix(110)).replacingOccurrences(of: "\n", with: " "),
                       lines: lines, modified: date)
    }

    static func visibleText(_ raw: Any?, service: Service) -> String? {
        let body = (raw as? String ?? (raw as? [Object] ?? []).compactMap { part -> String? in
            guard let type = part["type"] as? String, ["text","Text","input_text","output_text"].contains(type) else { return nil }
            return part["text"] as? String
        }.joined(separator: "\n")).clean
        let hidden = ["<environment_context>", "<permissions instructions>", "<system-reminder>", "<local-command-", "<command-name>", "<turn_aborted>", "# AGENTS.md instructions", "<user_instructions>", "<app-context>", "<ide_opened_file>", "<task-notification>"]
        guard !body.isEmpty, !hidden.contains(where: { body.hasPrefix($0) }) else { return nil }
        return body
    }
}
