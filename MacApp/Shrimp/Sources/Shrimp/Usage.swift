import SwiftUI

struct Quota {
    struct Window: Identifiable {
        var id: String { label }
        let label: String
        let percent: Double
        let reset: Date?
    }
    var windows = [Window]()
    var observed = Date()
    var note = ""

    static func claude(_ data: Data) throws -> Quota {
        struct Snapshot: Decodable {
            struct Sample: Decodable { let t: Double; let org: String?; let u: [String:Double] }
            let samples: [Sample]
        }
        let values = try JSONDecoder().decode(Snapshot.self, from: data).samples
        guard let sample = values.max(by: { $0.t < $1.t }) else { throw Problem("Kayıt bulunamadı.") }
        var quota = Quota(observed: Date(timeIntervalSince1970: sample.t / 1000), note: "Claude masaüstü · Son yerel ölçüm")
        for (key,label) in [("fh","5 saat"),("sd","7 gün")] {
            if let value = sample.u[key], (0...100).contains(value) {
                quota.windows.append(Window(label: label, percent: value, reset: nil))
            }
        }
        return quota
    }

    static func codex(_ response: [String:Any]) throws -> Quota {
        guard let limits = response["rateLimits"] as? [String:Any] else { throw Problem("Codex kota bilgisi vermedi.") }
        var quota = Quota(note: "Codex planı · ChatGPT web kotası ayrı olabilir")
        for key in ["primary","secondary"] {
            guard let window = limits[key] as? [String:Any], let percent = window["usedPercent"] as? Double,
                  (0...100).contains(percent) else { continue }
            let minutes = (window["windowDurationMins"] as? NSNumber)?.intValue ?? 0
            let label = minutes == 10080 ? "7 gün" : minutes == 300 ? "5 saat" : minutes > 0 ? "\(minutes) dk" : key
            let reset = (window["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
            quota.windows.append(Window(label: label, percent: percent, reset: reset))
        }
        return quota
    }

    // The public JSON-RPC method reads limits without submitting a model request.
    static func codexLive() async throws -> Quota {
        let job = Process()
        job.executableURL = try LocalCLI.find(.gpt)
        job.arguments = ["app-server","--listen","stdio://","--disable","apps","--disable","hooks"]
        job.environment = LocalCLI.environment
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        job.currentDirectoryURL = dir
        let input = Pipe()
        let output = dir.appendingPathComponent("rpc")
        try Data().write(to: output)
        let file = try FileHandle(forWritingTo: output)
        job.standardInput = input
        job.standardOutput = file
        job.standardError = FileHandle.nullDevice
        defer {
            try? input.fileHandleForWriting.close()
            if job.isRunning { job.terminate() }
            try? file.close()
        }
        try job.run()
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        func send(_ text: String) throws {
            guard job.isRunning else { throw Problem("Codex durdu.") }
            try input.fileHandleForWriting.write(contentsOf: Data((text + "\n").utf8))
        }
        func receive(_ id: Int) async throws -> [String:Any] {
            while job.isRunning && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(200))
                let data = try Data(contentsOf: output)
                guard data.count < 6_000_000 else { break }
                for line in data.split(separator: 10) {
                    guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String:Any], obj["id"] as? Int == id else { continue }
                    guard let result = obj["result"] as? [String:Any] else { throw Problem("Codex kota sorgusu başarısız.") }
                    return result
                }
            }
            throw Problem("Codex bağlantısı zaman aşımına uğradı.")
        }
        try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"shrimp","title":"Shrimp","version":"2.1.0"}}}"#)
        _ = try await receive(1)
        try send(#"{"method":"initialized","params":{}}"#)
        try send(#"{"id":2,"method":"account/rateLimits/read"}"#)
        return try codex(try await receive(2))
    }

    static func get(_ service: Service) async -> Quota {
        switch service.mode {
        case .manual: return Quota(note: "Elle aktarım · Otomatik bağlantı yok")
        case .api: return Quota(note: Vault.exists(service) ? "API anahtarı kayıtlı · Plan yüzdesi sunulmuyor" : "API anahtarı kayıtlı değil")
        case .subscription:
            guard (try? await LocalCLI.status(service)) == true else { return Quota(note: "Abonelik oturumu doğrulanamadı") }
            do {
                if service == .gpt { return try await codexLive() }
                let path = URL.applicationSupportDirectory.appendingPathComponent("Claude/plan-usage-history.json")
                return try claude(Data(contentsOf: path))
            } catch { return Quota(note: "Oturum açık · Kota verisi alınamadı") }
        }
    }
}

struct UsagePage: View {
    @EnvironmentObject var s: Workspace
    @State private var quota = [Service:Quota]()
    @State private var revision = 0
    @State private var busy = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text("Kullanım").font(.title2.bold())
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button("Yenile") { revision += 1 }.disabled(busy)
                }
                Text("Çubuklar kullanılan kota yüzdesini gösterir. Yerel ölçümler anlık olmayabilir.").foregroundStyle(.secondary)
                ForEach(Service.allCases) { service in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Badge(service: service)
                            VStack(alignment: .leading) {
                                Text(service.id).font(.headline)
                                Text(quota[service]?.note ?? "Kontrol ediliyor…").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(service.mode.rawValue).font(.caption)
                        }
                        let count = Set(s.rooms.flatMap { $0.lines }.filter { $0.service == service && $0.author.hasPrefix(service.id + " · ") && !$0.author.hasSuffix("Alıntı") }.map(\.id)).count
                        Text("Shrimp’te kayıtlı yanıt: \(count)").font(.caption).foregroundStyle(.secondary)
                        if let info = quota[service], !info.windows.isEmpty {
                            ForEach(info.windows) { window in
                                HStack(spacing: 10) {
                                    Text(window.label).frame(width: 62, alignment: .leading)
                                    ProgressView(value: window.percent / 100).tint(window.percent >= 90 ? Color.red : service.color)
                                    Text(String(format: "%%%.0f", window.percent)).monospacedDigit().frame(width: 50, alignment: .trailing)
                                    if let date = window.reset {
                                        Text("Yenilenme " + date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Text("Ölçüm " + info.observed.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        } else if quota[service] != nil {
                            Text("Kota yüzdesi yok").font(.callout).foregroundStyle(.secondary)
                        }
                    }.padding(14).classicCard()
                }
                Button("Hesapları yönet") { s.page = .accounts }
            }.padding(24).frame(maxWidth: 840)
        }.navigationTitle("Kullanım").task(id: revision) {
            busy = true
            defer { busy = false }
            await withTaskGroup(of: (Service,Quota).self) { group in
                for service in Service.allCases { group.addTask { (service, await Quota.get(service)) } }
                for await (service,info) in group where !Task.isCancelled { quota[service] = info }
            }
        }
    }
}
