import SwiftUI

struct Accounts: View {
    @EnvironmentObject var s: Workspace
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Hesaplar").font(.title2.bold())
                Text("Abonelik seçeneği Mac’indeki resmî istemciyi kullanır. Giriş tarayıcıda tamamlanır. Web geçmişi ve abonelik yetkilendirmesi ayrı işlemlerdir. Her ikisi de Mac’in varsayılan tarayıcısında açılır.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(Service.allCases) { service in AccountRow(service: service).disabled(s.running != nil) }
                Text("Abonelik ve API arasında otomatik geçiş yapılmaz. Plan limitleri ve hesabında etkin ek kullanım ücretleri geçerlidir. Web oturumunu kapatmak için ilgili sitenin menüsünü kullan.")
                    .foregroundStyle(.secondary).font(.callout)
            }.frame(maxWidth: 790).padding(30)
        }.navigationTitle("Hesaplar ve bağlantılar")
    }
}

struct AccountRow: View {
    @EnvironmentObject var s: Workspace
    let service: Service
    @State var mode: Mode
    @State var model: String
    @State var key = ""
    @State var status = ""
    @State var job: Task<Void,Never>?
    init(service: Service) {
        self.service = service
        _mode = State(initialValue: service.mode)
        _model = State(initialValue: service.model)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Badge(service: service)
                Text(service.id).font(.headline)
                Spacer()
                Picker("Yöntem", selection: $mode) {
                    ForEach(service.modes) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize().disabled(job != nil)
            }
            Button { s.openWebsite(service) } label: {
                Label("Web hesabını tarayıcıda aç", systemImage: "arrow.up.right.square")
            }.buttonStyle(.link)
            switch mode {
            case .subscription:
                HStack {
                    if job != nil { ProgressView().controlSize(.small); Button("İptal") { job?.cancel() } }
                    else {
                        Button(service.client + " ile tarayıcıda giriş yap") { check(login: true) }.buttonStyle(.borderedProminent)
                        Button("Oturumu kontrol et") { check(login: false) }
                    }
                }
                Text("Bu işlem \(service.client) uygulamasının Mac’teki oturumunu kullanır. Tekrar giriş yapmak o istemcinin hesabını değiştirebilir.")
                    .font(.callout).foregroundStyle(.secondary)
            case .api:
                Text("API kullanımı ayrıca ücretlendirilebilir. Anahtar macOS Anahtar Zinciri’nde saklanır.").foregroundStyle(.secondary)
                HStack {
                    SecureField("Yeni API anahtarı", text: $key)
                    TextField("Model kimliği", text: $model)
                    Button("Kaydet") {
                        do {
                            if !key.clean.isEmpty { try Vault.replace(key.clean, for: service) }
                            UserDefaults.standard.set(model.clean, forKey: "model." + service.id)
                            status = key.clean.isEmpty ? "Model kaydedildi. Anahtar değiştirilmedi." : "Anahtar ve model kaydedildi."
                            key = ""
                        } catch { status = error.localizedDescription }
                    }.disabled(model.clean.isEmpty)
                    Button("Anahtarı sil", role: .destructive) {
                        do { try Vault.replace(nil, for: service); key = ""; status = "Anahtar silindi." }
                        catch { status = error.localizedDescription }
                    }
                }.textFieldStyle(.roundedBorder)
            case .manual:
                Text("Ajanın sırası geldiğinde görevi kopyalayıp kendi web sohbetine gönder. Yanıtı yapıştırdığında grup sıradaki üyeyle devam eder.").foregroundStyle(.secondary)
            }
            if !status.isEmpty { Text(status).fontWeight(.medium).textSelection(.enabled) }
        }
        .padding(12).classicCard()
        .onChange(of: mode) { _, value in
            status = ""; key = ""
            UserDefaults.standard.set(value.rawValue, forKey: "mode." + service.id)
            s.revision += 1
            if value == .subscription { check(login: false) }
        }
        .onAppear { if mode == .subscription && job == nil { check(login: false) } }

    }

    func check(login: Bool) {
        status = login ? "Girişi tarayıcıda tamamla…" : "Oturum kontrol ediliyor…"
        job = Task {
            defer { job = nil }
            do {
                if login { try await LocalCLI.login(service) }
                let connected = try await LocalCLI.status(service)
                status = connected ? "Abonelik oturumu açık" : "Abonelik oturumu bulunamadı."
            } catch { status = Task.isCancelled ? "İptal edildi." : error.localizedDescription }
        }
    }
}

struct Archives: View {
    @EnvironmentObject var s: Workspace
    @State private var search = ""
    @State private var filter: Service?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sohbet arşivi").font(.title.bold())
                Spacer()
                RefreshHistory()
                ImportTools(service: nil)
            }
            Text("Claude Code ve Codex oturumları bu Mac’ten okunur. Web sohbetlerini eklemek için hesabının veri arşivini seç. Bir konuşmayı sürdürmek Shrimp’te bağımsız bir kopya oluşturur.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Sohbet ara", text: $search).textFieldStyle(.roundedBorder)
                Picker("Platform", selection: $filter) {
                    Text("Tümü").tag(Service?.none)
                    Text("Claude").tag(Service?.some(.claude))
                    Text("ChatGPT").tag(Service?.some(.gpt))
                }.labelsHidden().frame(width: 160)
            }
            List(s.combined.filter { (filter == nil || $0.service == filter) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }) { item in
                ArchiveRow(item: item)
            }.listStyle(.inset)
        }.padding(24).navigationTitle("Sohbet arşivi").onAppear { s.refreshHistory() }
    }
}

struct HistorySheet: View {
    @EnvironmentObject var s: Workspace
    let source: Archive
    var body: some View {
        VStack {
            HStack {
                Text(source.title).font(.headline).lineLimit(1)
                Spacer()
                Button("Shrimp’te sürdür") { s.continueChat(source) }
                Button("Kapat") { s.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Grup kur") { s.sheet = .group(source) }.buttonStyle(.borderedProminent)
            }.padding()
            ScrollView { Transcript(lines: source.lines) }
        }.frame(width: 650, height: 570)
    }
}

struct ArchiveRow: View {
    @EnvironmentObject var s: Workspace
    let item: Archive
    var body: some View {
        HStack(spacing: 10) {
            Badge(service: item.service)
            Button { s.sheet = .source(item) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).fontWeight(.medium).lineLimit(1)
                    HStack(spacing: 5) {
                        Text("\(item.origin) · \(item.lines.count) mesaj")
                        if let date = item.modified {
                            Text("·")
                            Text(date, style: .date)
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button("Sürdür") { s.continueChat(item) }.help("Shrimp’te bir kopyayla devam et")
            Button("Grup kur") { s.sheet = .group(item) }
        }.padding(.vertical, 5).contextMenu {
            Button("Mesajları görüntüle") { s.sheet = .source(item) }
            if item.modified == nil { Button("Arşivden kaldır") { s.forget(item) } }
        }
    }
}

struct RefreshHistory: View {
    @EnvironmentObject var s: Workspace
    var body: some View {
        if s.scanning { ProgressView().controlSize(.small) }
        if !s.history.warnings.isEmpty {
            Button { s.issue = s.history.warnings.joined(separator: "\n") } label: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
        Button { s.refreshHistory(force: true) } label: {
            Label("Yenile", systemImage: "arrow.clockwise")
        }.disabled(s.scanning)
    }
}

struct ImportTools: View {
    @EnvironmentObject var s: Workspace
    let service: Service?
    var body: some View {
        HStack {
            if s.importing { ProgressView().controlSize(.small) }
            Button("ZIP veya JSON ekle…") { s.importJSON() }.disabled(s.importing)
            if let service {
                let address = service == .gpt
                    ? "https://help.openai.com/en/articles/7260999-exporting-your-chatgpt-history-and-data"
                    : "https://support.claude.com/en/articles/9450526-export-your-claude-data"
                Link("Arşiv nasıl alınır?", destination: URL(string: address)!)
            }
        }
    }
}
