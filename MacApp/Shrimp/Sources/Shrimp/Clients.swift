import Foundation
import Security

func validModel(_ id: String) -> Bool {
    id.count <= 120 && id.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]*$"#, options: .regularExpression) != nil
}

enum Mode: String, CaseIterable, Identifiable {
    case subscription = "Abonelik", api = "API", manual = "Elle aktar"
    var id: String { rawValue }
}

extension Service {
    var modes: [Mode] { self == .gemini ? [.manual, .api] : Mode.allCases }
    var mode: Mode {
        let saved = UserDefaults.standard.string(forKey: "mode." + id)
        return modes.first { $0.rawValue == saved } ?? modes[0]
    }
    var model: String { UserDefaults.standard.string(forKey: "model." + id) ?? defaultModel }
    var client: String { self == .gpt ? "Codex" : "Claude Code" }
}

enum Vault {
    private static func query(_ service: Service) -> [String:Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.shrimp.groups.api",
         kSecAttrAccount as String: service.id]
    }

    static func replace(_ key: String?, for service: Service) throws {
        let base = query(service)
        var status: OSStatus
        if let key {
            var record = base
            let data = Data(key.utf8)
            record[kSecValueData as String] = data
            status = SecItemAdd(record as CFDictionary, nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            }
        } else {
            status = SecItemDelete(base as CFDictionary)
            if status == errSecItemNotFound { return }
        }
        guard status == errSecSuccess else { throw Problem("Anahtar Zinciri hatası (\(status)).") }
    }

    static func exists(_ service: Service) -> Bool {
        var lookup = query(service)
        lookup[kSecReturnAttributes as String] = true
        var value: CFTypeRef?
        return SecItemCopyMatching(lookup as CFDictionary, &value) == errSecSuccess
    }

    static func read(_ service: Service) throws -> String {
        var lookup = query(service)
        lookup[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { throw Problem("\(service.id) için Hesaplar'dan API anahtarını kaydet veya bağlantı yöntemini değiştir.") }
        return key
    }
}

// Only the vendor CLI handles subscription sign-in. Never read its credential store.
enum LocalCLI {
    static func find(_ service: Service) throws -> URL {
        guard service != .gemini else { throw Problem("Gemini için API veya elle aktarımı seç.") }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let name = service == .gpt ? "codex" : "claude"
        let paths = [home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin"]
        for folder in paths {
            let path = folder + "/" + name
            if fm.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        if service == .claude {
            let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code")
            let versions = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
            for version in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                let folder = root.appendingPathComponent(version)
                for entry in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
                    let url = folder.appendingPathComponent(entry + "/claude.app/Contents/MacOS/claude")
                    if fm.isExecutableFile(atPath: url.path) { return url }
                }
            }
        }
        throw Problem("\(service.client) bulunamadı. Resmî komut satırı aracını kur.")
    }

    static func status(_ service: Service) async throws -> Bool {
        let result = try await call(find(service), service == .gpt ? ["login","status"] : ["auth","status","--json"], timeout: 15)
        if service == .gpt { return result.code == 0 && result.text.lowercased().contains("chatgpt") }
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(result.text.utf8))) as? [String:Any] else { return false }
        return result.code == 0 && obj["loggedIn"] as? Bool == true && obj["authMethod"] as? String == "claude.ai"
    }

    static func login(_ service: Service) async throws {
        let args = service == .gpt ? ["login"] : ["auth","login","--claudeai"]
        let result = try await call(find(service), args, timeout: 300)
        guard result.code == 0, try await status(service) else {
            throw Problem("Giriş tamamlanmadı. Terminal'de \(service == .gpt ? "codex login" : "claude auth login --claudeai") ile giriş yapıp tekrar kontrol edebilirsin.")
        }
    }

    static func answer(_ service: Service, prompt: String, model: String? = nil) async throws -> String {
        guard try await status(service) else { throw Problem("\(service.client) abonelik oturumu bulunamadı. Hesaplar'dan giriş yap.") }
        var args = service == .gpt
            ? ["exec", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check", "--sandbox", "read-only",
               "--disable", "shell_tool", "--disable", "unified_exec", "--disable", "apps", "--disable", "hooks",
               "-c", "web_search=\"disabled\"", "--color", "never", "-"]
            : ["-p", "--output-format", "text", "--safe-mode", "--restricted", "--tools", "", "--strict-mcp-config", "--no-session-persistence"]
        if let model, !model.isEmpty {
            guard validModel(model) else { throw Problem("Geçersiz model kimliği.") }
            args.insert(contentsOf: ["--model", model], at: 1)
        }
        let result = try await call(find(service), args, input: prompt, timeout: 240)
        guard result.code == 0, !result.text.clean.isEmpty else {
            throw Problem("\(service.client) yanıt vermedi (\(result.code)). Girişi, sürümü ve kullanım limitini kontrol et. API'ye geçilmedi.")
        }
        return result.text.clean
    }

    static var environment: [String:String] {
        // In particular, do not inherit API keys or endpoint overrides from the shell.
        let keep = ["HOME","TMPDIR","USER","LOGNAME","LANG","LC_ALL","__CF_USER_TEXT_ENCODING"]
        var env = ProcessInfo.processInfo.environment.filter { keep.contains($0.key) }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["NO_COLOR"] = "1"
        return env
    }

    struct Result { let code: Int32; let text: String }

    static func call(_ executable: URL, _ args: [String], input: String? = nil, timeout: TimeInterval) async throws -> Result {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let job = Process()
        job.executableURL = executable
        job.arguments = args
        job.currentDirectoryURL = folder
        job.environment = environment
        let output = folder.appendingPathComponent("stdout")
        try Data().write(to: output)
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        job.standardOutput = handle
        job.standardError = args == ["login","status"] ? handle : FileHandle.nullDevice
        job.standardInput = FileHandle.nullDevice
        if let input {
            let file = folder.appendingPathComponent("stdin")
            try Data(input.utf8).write(to: file)
            job.standardInput = try FileHandle(forReadingFrom: file)
        }
        try Task.checkCancellation()
        try job.run()
        let clock = ContinuousClock()
        let end = clock.now.advanced(by: .seconds(timeout))
        do {
            while job.isRunning {
                try await Task.sleep(for: .milliseconds(150))
                if clock.now >= end { throw Problem("İşlem zaman aşımına uğradı.") }
            }
        } catch {
            if job.isRunning { job.terminate() }
            throw error
        }
        try Task.checkCancellation()
        return Result(code: job.terminationStatus, text: try String(contentsOf: output, encoding: .utf8))
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum API {
    static func request(_ service: Service, model: String, key: String, prompt: String) throws -> URLRequest {
        guard !model.isEmpty, model.allSatisfy({ $0.isLetter || $0.isNumber || "-._".contains($0) }) else { throw Problem("Model kimliği geçersiz.") }
        let address: String
        let body: [String:Any]
        let headers: [String:String]
        switch service {
        case .gpt:
            address = "https://api.openai.com/v1/responses"
            headers = ["Authorization": "Bearer " + key]
            body = ["model": model, "input": prompt, "store": false, "max_output_tokens": 4096]
        case .claude:
            address = "https://api.anthropic.com/v1/messages"
            headers = ["x-api-key": key, "anthropic-version": "2023-06-01"]
            body = ["model": model, "messages": [["role":"user","content":prompt]], "max_tokens":4096]
        case .gemini:
            address = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent"
            headers = ["x-goog-api-key": key]
            body = ["contents": [["parts":[["text":prompt]]]], "generationConfig":["maxOutputTokens":4096]]
        }
        guard let url = URL(string: address) else { throw Problem("Model adresi geçersiz.") }
        var req = URLRequest(url: url, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.allHTTPHeaderFields = headers
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    static func parse(_ service: Service, data: Data) throws -> String {
        typealias Obj = [String:Any]
        let root = try JSONSerialization.jsonObject(with: data) as? Obj ?? [:]
        var parts = [Obj]()
        switch service {
        case .gpt:
            for item in root["output"] as? [Obj] ?? [] where item["type"] as? String == "message" {
                parts += item["content"] as? [Obj] ?? []
            }
        case .claude: parts = root["content"] as? [Obj] ?? []
        case .gemini:
            let content = (root["candidates"] as? [Obj])?.first?["content"] as? Obj
            parts = content?["parts"] as? [Obj] ?? []
        }
        let text = parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined(separator: "\n")
        guard !text.clean.isEmpty else { throw Problem("\(service.id) okunabilir yanıt döndürmedi.") }
        return text
    }

    static func answer(_ service: Service, prompt: String, model: String? = nil) async throws -> String {
        let req = try request(service, model: model ?? service.model, key: Vault.read(service), prompt: prompt)
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Problem("\(service.id) API hatası (HTTP \(status)). Anahtarı, modeli ve kotayı kontrol et.") }
        return try parse(service, data: data)
    }
}
