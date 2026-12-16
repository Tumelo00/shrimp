import SwiftUI

struct GroupSheet: View {
    @EnvironmentObject var s: Workspace
    @Environment(\.dismiss) var dismiss
    @State private var existing: Bool?
    @State private var source: Archive?
    @State private var pasted = ""
    @State private var title = ""
    @State private var rounds = 3
    @State private var automatic = UserDefaults.standard.object(forKey: "continuous") as? Bool ?? true
    @State private var members = [Member(service: .claude, role: "Yazılımcı"), Member(service: .gpt, role: "Müdür")]
    @State private var search = ""
    @State private var failure = ""
    private let presets = ["Yazılımcı","Müdür","Proje yöneticisi","Denetçi","Araştırmacı","Tasarımcı"]

    init(source: Archive?) {
        _existing = State(initialValue: source == nil ? nil : true)
        _source = State(initialValue: source)
        _title = State(initialValue: source?.title ?? "")
        if let team = source?.team, team.count > 1 { _members = State(initialValue: team) }
        else if let service = source?.service {
            _members = State(initialValue: [Member(service: service, role: "Yazılımcı"),
                                           Member(service: service == .gpt ? .claude : .gpt, role: "Müdür")])
        }
    }

    var ready: Bool {
        guard let existing else { return false }
        if existing && (source == nil || (source?.lines.isEmpty == true && pasted.clean.isEmpty)) { return false }
        return members.count >= 2 && members.allSatisfy { !$0.role.clean.isEmpty && $0.role.count <= 200 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Grup Ajan").font(.title.bold())
                Spacer()
                Button("Vazgeç") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let existing {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Button("‹  Sohbet seçimine dön") { self.existing = nil; source = nil; pasted = ""; title = "" }.buttonStyle(.link)
                        if existing { sourcePicker }
                        if !existing || source != nil {
                            TextField("Grup adı (isteğe bağlı)", text: $title).textFieldStyle(.roundedBorder)
                            Divider()
                            roster
                            Divider()
                            Picker("Çalışma", selection: $automatic) {
                                Text("Otomatik").tag(true)
                                Text("Sabit tur").tag(false)
                            }.pickerStyle(.segmented)
                            if automatic {
                                Text("Sen durdurana kadar ajanlar sırayla konuşur. Sabit sınır yok. API ücretleri veya ek kullanım birikebilir.").font(.callout)
                            } else {
                                Stepper("Sabit tur · \(rounds) tur, \(rounds * members.count) yanıt", value: $rounds, in: 1...5)
                            }
                            Text("Gönder’e bastığında görev, son 48.000 karaktere kadar geçmiş ve ajan yanıtları listedeki sağlayıcılarla paylaşılır. Kullanım limitleri veya API ücretleri geçerli olabilir.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(3)
                }
                HStack {
                    Text(failure).foregroundStyle(.red)
                    Spacer()
                    Button("Grubu oluştur") { create() }.disabled(!ready).buttonStyle(.borderedProminent).controlSize(.large)
                }
            } else {
                Text("Mevcut bir sohbetle mi, yeni bir sohbetle mi devam etmek istersin?").foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    option("Mevcut sohbet", "Arşivden seç veya metni yapıştır.", "text.bubble", true)
                    option("Yeni sohbet", "Ajanları ve rollerini seç.", "square.and.pencil", false)
                }.padding(.vertical, 8)
            }
        }.padding(26).frame(width: 640, height: existing == nil ? 290 : 605)
    }

    func option(_ label: String, _ text: String, _ icon: String, _ value: Bool) -> some View {
        Button { existing = value } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.title2).foregroundStyle(coral)
                Text(label).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }.padding().frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
        }.buttonStyle(.plain)
    }

    @ViewBuilder var sourcePicker: some View {
        if let source {
            HStack {
                Badge(service: source.service)
                Text(source.service.id + "   ·   " + (source.lines.isEmpty ? "Kopyalanan metin" : source.title)).lineLimit(1)
                Spacer()
                Button("Değiştir") { self.source = nil; pasted = ""; title = "" }
            }
            if source.lines.isEmpty {
                Text("Paylaşmak istediğin mesajları buraya yapıştır. Asıl web sohbeti değişmez.").font(.callout)
                TextEditor(text: $pasted).frame(height: 94).border(.quaternary)
            } else {
                DisclosureGroup("\(source.lines.count) mesajı incele") {
                    ScrollView { Transcript(lines: source.lines) }.frame(height: 175)
                }
            }
        } else {
            Text("Sohbet metnini yapıştır").font(.headline)
            HStack {
                ForEach(Service.allCases) { service in
                    Button(service.id) { select(Archive(id: UUID().uuidString, service: service, title: "", lines: [])) }
                }
            }
            Divider()
            Text("Sohbetlerinden ve arşivinden seç").font(.headline)
            if s.combined.isEmpty && s.localSources.isEmpty {
                Text("Henüz içe aktarılmış sohbet yok. ZIP veya JSON dosyalarını Sohbet arşivi ekranından ekleyebilirsin.").foregroundStyle(.secondary)
                Button("Arşive git") { dismiss(); s.page = .archive }
            } else {
                TextField("Başlık ara", text: $search).textFieldStyle(.roundedBorder)
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach((s.localSources + s.combined).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { item in
                        Button(item.origin + "  ·  " + item.title) { select(item) }.buttonStyle(.link)
                    }
                }
            }
        }
    }

    func select(_ item: Archive) {
        source = item
        title = item.title
        if let team = item.team, team.count > 1 { members = team }
        else {
            members = [Member(service: item.service, role: "Yazılımcı"),
                       Member(service: item.service == .gpt ? .claude : .gpt, role: "Müdür")]
        }
    }

    var roster: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Konuşma sırası ve roller").font(.headline)
            ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                HStack(spacing: 10) {
                    Text("\(index+1)").foregroundStyle(.secondary)
                    Badge(service: member.id)
                    VStack(alignment: .leading) {
                        Text(member.id.id).fontWeight(.medium)
                        Text(member.id.mode.rawValue).font(.caption).foregroundStyle(.secondary)
                    }.frame(width: 90, alignment: .leading)
                    TextField("Özel rol", text: Binding(get: { members.first { $0.id == member.id }?.role ?? "" },
                                                        set: { setRole(member.id, $0) })).textFieldStyle(.roundedBorder)
                    Menu("Rol") { ForEach(presets, id: \.self) { role in Button(role) { setRole(member.id, role) } } }.frame(width: 74)
                    Button { members.swapAt(index, index-1) } label: { Image(systemName: "arrow.up") }.disabled(index == 0).help("Öne al")
                    Button { members.removeAll { $0.id == member.id } } label: { Image(systemName: "minus") }
                        .disabled(source?.service == member.id).help("Gruptan çıkar")
                }
            }
            HStack {
                ForEach(Service.allCases.filter { !members.map(\.id).contains($0) }) { service in
                    Button("+ " + service.id) { members.append(Member(service: service, role: "Denetçi")) }
                }
                if members.count < 2 { Text("En az iki ajan seç.").foregroundStyle(.secondary) }
            }
        }
    }

    func setRole(_ service: Service, _ role: String) {
        if let index = members.firstIndex(where: { $0.id == service }) { members[index].role = role }
    }

    func create() {
        var lines = source?.lines ?? []
        if let source, lines.isEmpty { lines = [Line(author: source.service.id + " · Alıntı", text: pasted.clean, service: source.service)] }
        let room = Room(title: title.clean, members: members, lines: lines, rounds: rounds, automatic: automatic)
        do { try s.save(room); s.page = .room(room.id); dismiss() }
        catch { failure = error.localizedDescription }
    }
}

struct Transcript: View {
    let lines: [Line]
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(lines) { line in
                HStack {
                    if line.service == nil { Spacer(minLength: 50) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.author + (line.model.map { " · " + $0 } ?? "")).font(.caption2).foregroundStyle(.secondary)
                        if line.service == nil { Text(verbatim: line.text).textSelection(.enabled) }
                        else { RichText(line.text) }
                    }
                    .padding(10)
                    .background(line.service == nil ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10))
                    .contextMenu { Button("Kopyala") { copyText(line.text) } }
                    if line.service != nil { Spacer(minLength: 50) }
                }.id(line.id)
            }
        }.padding()
    }
}

func copyText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

struct Chat: View {
    @EnvironmentObject var s: Workspace
    let room: Room
    var active: Bool { s.running == room.id }
    @State private var decision = ""
    @State private var stopText = ""
    var body: some View {
        VStack(spacing: 0) {
            if room.members.count > 1 { DiscussionBar(room: room); Divider() }
            if room.lines.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.system(size: 34)).foregroundStyle(.secondary)
                    Text(room.members.map { $0.id.id }.joined(separator: " ve ") + " ile sohbet").foregroundStyle(.secondary)
                    Text("Bir mesaj yazarak başla.").font(.caption).foregroundStyle(.tertiary)
                    if room.members.count > 1 {
                        ForEach(room.members) { member in
                            Text(member.id.id + " · " + member.role).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.padding(.top, 50).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ScrollViewReader { proxy in
                    ScrollView { Transcript(lines: room.lines).frame(maxWidth: 860) }
                        .onChange(of: room.lines.last?.id, initial: true) { _, id in if let id { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if room.awaitingDecision == true {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Önemli karar bekleniyor", systemImage: "hand.raised").fontWeight(.semibold)
                        TextField("Kararını yaz veya aşağıdan seç", text: $decision).textFieldStyle(.roundedBorder)
                        HStack {
                            Button("Öneriyi onayla") { s.answerDecision(room, choice: "Öneriyi onaylıyorum. Çalışmayı sürdür.") }
                            Button("Alternatif üret") { s.answerDecision(room, choice: "Öneriyi reddediyorum. Başka bir çözüm üret.") }
                            Button("Kararı ilet") { s.answerDecision(room, choice: decision); decision = "" }.disabled(decision.clean.isEmpty)
                        }
                    }.disabled(s.running != nil)
                } else if let next = room.pending.first {
                    HStack {
                        if active { ProgressView().controlSize(.small) }
                        Text("\(next.id) \(active ? "yanıtlıyor" : "bekliyor")" + (room.isAutomatic ? "" : " · \(room.pending.count) yanıt kaldı"))
                        Spacer()
                        if active { Button { s.stop() } label: { Label("Durdur", systemImage: "stop.circle.fill") }.tint(.red).keyboardShortcut(.escape, modifiers: []) }
                        else if next.mode == .manual {
                            Button("Görevi kopyala") { if let text = try? room.prompt() { copyText(text) } }
                            Button(next.id + " aç") { s.openWebsite(next) }
                        } else { Button("Devam et") { s.start(room) }.disabled(s.running != nil) }
                    }
                    if !active && next.mode == .manual {
                        TextField(next.id + " yanıtını yapıştır", text: Binding(get: { s.manual[room.id] ?? "" }, set: { s.manual[room.id] = $0 }), axis: .vertical)
                            .lineLimit(2...6).textFieldStyle(.roundedBorder)
                        Button("Yanıtı ekle ve ilerle") { s.start(room, manualText: s.manual[room.id]) }
                            .disabled(s.running != nil || (s.manual[room.id] ?? "").clean.isEmpty)
                    }
                }
                if active && room.isAutomatic {
                    TextField("Durdurmak için dur yazıp Enter’a bas veya Esc kullan.", text: $stopText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            if ["dur", "durdur", "stop", "/stop"].contains(stopText.clean.lowercased()) {
                                s.stop()
                                stopText = ""
                            }
                        }
                }
                if !active && room.awaitingDecision != true {
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField("Bir mesaj yaz…", text: Binding(get: { s.drafts[room.id] ?? "" }, set: { s.drafts[room.id] = $0 }), axis: .vertical)
                            .textFieldStyle(.plain).lineLimit(1...6).padding(8)
                            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                            .onSubmit(send)
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                                .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.4))
                        }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.plain)
                            .disabled(!canSend).help(room.pending.isEmpty ? "Gönder" : "Yeni görev")
                    }
                }
                HStack(spacing: 8) {
                    Menu {
                        ForEach(room.members) { member in
                            Text(member.id.id + " · " + member.role + " · " + member.id.mode.rawValue)
                        }
                        Divider()
                        Button("Hesaplar") { s.page = .accounts }
                        Button("Grup Ajan") { group() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: room.members.count > 1 ? "person.2" : "sparkles").font(.system(size: 10))
                            Text(room.members.count > 1 ? "Grup Ajan" : (room.members.first?.id.mode.rawValue ?? "Abonelik")).font(.caption).fontWeight(.medium)
                        }.padding(.horizontal, 11).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    FilePlus()
                    Spacer()
                    Button("Ajan ekle") { group() }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                        .disabled(active)
                    Button { s.sheet = .models(room) } label: {
                        Label("Modeller", systemImage: "slider.horizontal.3")
                    }.controlSize(.small)
                    Text(room.members.map { $0.selectedModel ?? $0.id.id }.joined(separator: " · "))
                        .font(.caption).lineLimit(1).foregroundStyle(.secondary)

                }
                if room.awaitingDecision != true && (room.members.count > 1 || !room.pending.isEmpty) {
                    Text(room.pending.isEmpty ? "Görev ve son 48.000 karaktere kadar geçmiş seçilen ajanlarla paylaşılır." : active ? "Yanıtlar sırayla kaydediliyor." : "Yeni görev bekleyen sırayı değiştirir. Önceki mesajlar korunur.")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
        }.navigationTitle(room.title.isEmpty ? "Yeni Sohbet" : room.title)
    }
    var canSend: Bool { s.running == nil && !(s.drafts[room.id] ?? "").clean.isEmpty }
    func send() { if canSend { s.start(room, input: s.drafts[room.id]) } }
    func group() {
        if let source = s.localSources.first(where: { $0.id == room.id.uuidString }) { s.sheet = .group(source) }
        else { s.sheet = .group(nil) }
    }
}

struct DiscussionBar: View {
    @EnvironmentObject var s: Workspace
    let room: Room
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Menu {
                    Button("Otomatik · ben durdurana kadar") { s.configure(room, automatic: true, rounds: room.rounds) }
                    Divider()
                    ForEach(1...5, id: \.self) { count in
                        Button("\(count) sabit tur · \(count * room.members.count) yanıt") {
                            s.configure(room, automatic: false, rounds: count)
                        }
                    }
                } label: {
                    Label(room.isAutomatic ? "Otomatik" : "\(room.rounds) sabit tur", systemImage: "arrow.triangle.2.circlepath")
                }.fixedSize().disabled(s.running == room.id || room.awaitingDecision == true)
                if !room.pending.isEmpty {
                    Text("Tur \(room.roundNumber)").monospacedDigit()
                }
                Spacer()
                if room.pending.isEmpty && !room.goal.isEmpty {
                    Button("Tartışmayı sürdür") { s.discuss(room) }.disabled(s.running != nil)
                        .help("Aynı görevi yeniden yazmadan seçili ayarla başlat")
                }
            }
            let manual = room.members.filter { $0.id.mode == .manual }.map { $0.id.id }
            if !manual.isEmpty {
                Text(manual.joined(separator: ", ") + " elle aktarımda. Kesintisiz ilerlemek için Hesaplar’dan otomatik bir bağlantı seç.").foregroundStyle(.orange).font(.caption)
            } else {
                Text(room.isAutomatic ? "Sen durdurana kadar sürer · Önemli kararlarda " + (s.askImportant ? "sorar" : "sormaz") + " · Ek kullanım ücreti oluşabilir" : "Her turda her ajan bir kez konuşur · \(room.maximumAnswers) yanıt")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 12).padding(.vertical, 9).background(.bar)
    }
}
