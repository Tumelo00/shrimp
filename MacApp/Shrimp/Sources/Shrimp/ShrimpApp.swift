import SwiftUI

let coral = Color(red: 0.85, green: 0.5, blue: 0.35)
extension Service {
    var color: Color {
        switch self {
        case .gpt: return Color(red: 0.06, green: 0.55, blue: 0.45)
        case .gemini: return .blue
        case .claude: return coral
        }
    }
    var symbol: String {
        switch self {
        case .claude: return "sun.max.fill"
        case .gpt: return "bubble.left.and.bubble.right.fill"
        case .gemini: return "sparkles"
        }
    }
}

struct Badge: View {
    let service: Service
    var body: some View {
        Image(systemName: service.symbol).font(.system(size: 18, weight: .medium))
            .foregroundStyle(service.color).frame(width: 38, height: 38)
            .background(service.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
    }
}

@main
struct ShrimpApp: App {
    @StateObject var store = Workspace()
    var body: some Scene {
        Window("Shrimp", id: "workspace") {
            Shell().environmentObject(store)
                .frame(minWidth: 1000, minHeight: 640)
                .task { store.refreshHistory() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.refreshHistory() }
                .onOpenURL { url in if url.isFileURL { store.addFiles([url]) } }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.stop() }
        }
        .defaultSize(width: 1170, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Grup Ajan") { store.sheet = .group(nil) }.keyboardShortcut("n")
                Button("Dosya Aç…") { store.chooseFiles() }.keyboardShortcut("o")
            }
        }
    }
}

struct Shell: View {
    @EnvironmentObject var s: Workspace
    @State private var deletion: Room?
    var body: some View {
        NavigationSplitView {
            ClassicSidebar(deletion: $deletion)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 380)
        } detail: {
            VStack(spacing: 0) {
                if let id = s.running, s.page != .room(id) {
                    HStack {
                        ProgressView().controlSize(.small)
                        Button("Çalışan gruba dön") { s.page = .room(id) }
                        Spacer()
                        Button("Durdur") { s.stop() }
                    }.padding(12).background(.bar)
                }
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Section("Yeni Sohbet") {
                        ForEach(Service.allCases) { service in
                            Button(service.id) { s.newChat(service) }
                        }
                    }
                    Divider()
                    Button("Grup Ajan") { s.sheet = .group(nil) }
                } label: {
                    Label("Yeni Sohbet", systemImage: "plus")
                } primaryAction: { s.newChat(s.current) }
                .menuStyle(.button)
                Button { s.stop() } label: { Label("Kaydet ve Durdur", systemImage: "stop.circle") }
                    .disabled(s.running == nil)
            }
        }
        .sheet(item: $s.sheet) { sheet in
            switch sheet {
            case .group(let source): GroupSheet(source: source)
            case .source(let source): HistorySheet(source: source)
            case .models(let room): ModelsSheet(room: room)
            }
        }
        .alert("Shrimp", isPresented: Binding(get: { s.issue != nil }, set: { if !$0 { s.issue = nil } })) {
            Button("Tamam") { s.issue = nil }
        } message: { Text(s.issue ?? "") }
        .confirmationDialog("Sohbet ve yerel mesajları silinsin mi?", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), titleVisibility: .visible, presenting: deletion) { room in
            Button("Sohbeti sil", role: .destructive) { s.remove(room.id) }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    @ViewBuilder var detail: some View {
        switch s.page {
        case .accounts: Accounts()
        case .usage: UsagePage()
        case .settings: PreferencesPage()
        case .files: FilesPage()
        case .archive: Archives()
        case .web(let service): Platform(service: service).id(service)
        case .room(let id):
            if let room = s.rooms.first(where: { $0.id == id }) { Chat(room: room).id(id) }
        default: Home()
        }
    }
}

struct FilesPage: View {
    @EnvironmentObject var s: Workspace
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Dosya aç…") { s.chooseFiles() }.buttonStyle(.borderedProminent)
                Text("Dosyalar ajanlara gönderilmez.").foregroundStyle(.secondary)
                Button("İndirilenler…") { s.chooseFiles(downloads: true) }
                Spacer()
                if let url = s.preview {
                    Button("Finder’da göster") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }.padding()
            Divider()
            HSplitView {
                List(s.files, id: \.self, selection: $s.preview) { url in
                    Label(url.lastPathComponent, systemImage: "doc").lineLimit(1).help(url.path)
                        .contextMenu { Button("Listeden kaldır") { s.forgetFile(url) } }
                }.frame(minWidth: 164, idealWidth: 210, maxWidth: 300)
                if let url = s.preview, FileManager.default.isReadableFile(atPath: url.path) {
                    Preview(url: url).id(url)
                } else {
                    ContentUnavailableView("Önizleme", systemImage: "doc.text.magnifyingglass", description: Text("İndirdiğin dosyayı buraya sürükle veya Mac’inden seç. Desteklenen biçimler Quick Look ile açılır."))
                }
            }
        }.navigationTitle("Dosya Gezgini")
            .dropDestination(for: URL.self) { urls, _ in
                let local = urls.filter(\.isFileURL)
                s.addFiles(local)
                return !local.isEmpty
            }
    }
}

struct ClassicSidebar: View {
    @EnvironmentObject var s: Workspace
    @Binding var deletion: Room?
    @State private var query = ""
    @AppStorage("showMac") private var showMac = true

    var body: some View {
        VStack(spacing: 0) {
            if showMac { MacCard() }

            List(selection: $s.page) {
                Section("Genel") {
                    Button { s.newChat(s.current) } label: {
                        Label("Yeni Sohbet", systemImage: "sparkles")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { s.sheet = .group(nil) } label: {
                        Label("Grup Ajan", systemImage: "person.2")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Label("Sohbet Arşivi", systemImage: "clock.arrow.circlepath").tag(Page.archive)
                    Label("Dosya Gezgini", systemImage: "folder").tag(Page.files)

                }
                Section("Platformlar") {
                    ForEach(Service.allCases) { service in
                        Label(service.id, systemImage: service.symbol)
                            .badge(s.combined.filter { $0.service == service }.count)
                            .tag(Page.web(service))
                    }
                }
                if !s.pinned.isEmpty {
                    Section("Sabitlenenler") {
                        ForEach(s.rooms.filter { s.pinned.contains($0.id) }) { row($0) }
                    }
                }
                Section("Sohbetler") {
                    if s.rooms.isEmpty { Text("Sohbet yok").font(.caption).foregroundStyle(.secondary) }
                    if s.rooms.count > 5 || !query.isEmpty { TextField("Sohbet ara", text: $query).textFieldStyle(.roundedBorder) }
                    ForEach(s.rooms.filter { !s.pinned.contains($0.id) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }) { row($0) }
                }
            }.listStyle(.sidebar)
            Divider()
            Menu {
                Button("Hesaplar", systemImage: "person.crop.circle") { s.page = .accounts }
                Button("Kullanım", systemImage: "chart.bar") { s.page = .usage }
                Button("Ayarlar", systemImage: "gearshape") { s.page = .settings }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(.secondary)
                    Text("Hesap").fontWeight(.medium)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden)

        }
    }

    func row(_ room: Room) -> some View {
        HStack(spacing: 6) {
            if s.pinned.contains(room.id) { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.orange) }
            Text(room.title.isEmpty ? "Yeni Sohbet" : room.title).font(.callout).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: s.running == room.id ? "waveform" : room.pending.isEmpty ? "play.circle.fill" : "pause.circle.fill")
                .foregroundStyle(room.pending.isEmpty || s.running == room.id ? Color.green : .orange)
        }.contentShape(Rectangle()).tag(Page.room(room.id))
            .contextMenu {
                Button(s.pinned.contains(room.id) ? "Sabitlemeyi kaldır" : "Sabitle", systemImage: "pin") { s.togglePin(room.id) }
                Button("Sohbete Devam", systemImage: "sparkles") { s.page = .room(room.id) }
                if let source = s.localSources.first(where: { $0.id == room.id.uuidString }) {
                    Button("Grup Ajan", systemImage: "person.2") { s.sheet = .group(source) }
                }
                Divider()
                Button("Sohbeti sil…", role: .destructive) { deletion = room }.disabled(s.running == room.id)
            }
    }
}

struct Home: View {
    @EnvironmentObject var s: Workspace
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(Service.allCases) { service in Button(service.id) { s.current = service } }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: s.current.symbol).font(.system(size: 10))
                        Text(s.current.id).font(.caption).fontWeight(.medium)
                    }.padding(.horizontal, 11).padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                FilePlus()
                Spacer()
                Button(s.current.mode.rawValue) { s.page = .accounts }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                Button("Grup Ajan") { s.sheet = .group(nil) }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                Image(systemName: "stop.circle.fill").font(.system(size: 18)).foregroundStyle(Color.secondary.opacity(0.4))
            }.padding(.horizontal, 10).padding(.vertical, 6).background(.bar)
            Divider()
            VStack(spacing: 16) {
                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 42)).foregroundStyle(.secondary)
                Text("Açık sohbet yok").foregroundStyle(.secondary)
                Menu {
                    ForEach(Service.allCases) { service in Button(service.id) { s.newChat(service) } }
                    Divider()
                    Button("Grup Ajan") { s.sheet = .group(nil) }
                } label: {
                    Label(s.current.id + " Başlat", systemImage: "sparkle")
                } primaryAction: { s.newChat(s.current) }
                .menuStyle(.button).buttonStyle(.borderedProminent).controlSize(.large).fixedSize()
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.navigationTitle("Shrimp")
    }
}

struct FilePlus: View {
    @EnvironmentObject var s: Workspace
    var body: some View {
        Button { s.chooseFiles() } label: {
            Image(systemName: "plus").font(.system(size: 13, weight: .medium))
                .frame(width: 24, height: 24).background(Color.secondary.opacity(0.12), in: Circle())
        }.buttonStyle(.plain).help("Dosya önizle")
    }
}

struct Platform: View {
    @EnvironmentObject var s: Workspace
    let service: Service
    @State private var search = ""
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { s.newChat(service) } label: { Label("Yeni Sohbet", systemImage: "sparkles") }
                Button("Gruba aktar…") { s.sheet = .group(Archive(id: UUID().uuidString, service: service, title: "", lines: [])) }
                Spacer()
                Button { s.openWebsite(service) } label: {
                    Label("Tarayıcıda giriş / geçmiş", systemImage: "arrow.up.right.square")
                }.buttonStyle(.borderedProminent)
            }.padding(10).background(.bar)
            Divider()
            HStack {
                TextField("Sohbet ara", text: $search).textFieldStyle(.roundedBorder)
                if service != .gemini { RefreshHistory() }
            }.padding(12)
            List {
                Section("Shrimp") {
                    let rooms = s.rooms.filter { $0.members.map(\.id).contains(service) && matches($0.title) }
                    if rooms.isEmpty { Text("Bu platformda henüz yerel sohbet yok.").foregroundStyle(.secondary) }
                    ForEach(rooms) { room in
                        Button(room.title.isEmpty ? "Yeni Sohbet" : room.title) { s.page = .room(room.id) }.buttonStyle(.plain)
                    }
                }
                if service != .gemini {
                    let sessions = s.history.chats.filter { $0.service == service && matches($0.title) }
                    Section("\(service.client) · Bu Mac’teki oturumlar (\(sessions.count))") {
                        if sessions.isEmpty && !s.scanning { Text("Eşleşen yerel oturum yok.").foregroundStyle(.secondary) }
                        ForEach(sessions) { item in ArchiveRow(item: item) }
                    }
                    let sources = s.sources.filter { $0.service == service && matches($0.title) }
                    Section("Web sohbetleri · İçe aktarılanlar (\(sources.count))") {
                        if sources.isEmpty {
                            Text("Web geçmişi ayrı tutulur. Hesabından indirdiğin ZIP veya JSON arşivini buraya ekleyebilirsin.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        ForEach(sources) { item in ArchiveRow(item: item) }
                        ImportTools(service: service)
                    }
                }
            }
        }.navigationTitle(service.id).onAppear { s.current = service; s.refreshHistory() }
    }
    func matches(_ title: String) -> Bool { search.isEmpty || title.localizedCaseInsensitiveContains(search) }
}
