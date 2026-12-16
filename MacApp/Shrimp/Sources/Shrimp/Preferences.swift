import SwiftUI

struct PreferencesPage: View {
    @AppStorage("askImportant") var ask = true
    @AppStorage("showMac") var showMac = true
    @AppStorage("continuous") var automatic = true
    var body: some View {
        Form {
            Section("Grup Ajan") {
                Toggle("Yeni gruplarda otomatik konuşmayı seç", isOn: $automatic)
                Text("Ajanlar sırayla yanıt verir. Sen durdurana kadar istekler ve varsa ücretler devam eder. Uygulamadan çıkınca çalışma durur.")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("Önemli kararlarda bana sor", isOn: $ask)
                Text("Ajan maliyet, veri paylaşımı, kapsam veya geri alınamayan bir değişiklik için karar gerektiğini bildirirse sıra bekler. Kapalıyken ajanlar düşük riskli bir varsayımla tartışmayı sürdürür. Bu tercih yalnızca konuşma içindir. Harici işlem veya komut çalıştırma izni vermez.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Görünüm") { Toggle("Kenar çubuğunda Mac durumunu göster", isOn: $showMac) }
        }.formStyle(.grouped).navigationTitle("Ayarlar")
    }
}

enum Catalog {
    static func choices(for service: Service) -> [String] {
        switch service {
        case .claude:
            return service.mode == .api ? ["claude-sonnet-5-5","claude-opus-5-5","claude-haiku-5-5"] : ["sonnet","opus","haiku","fable"]
        case .gemini: return ["gemini-3.5-flash","gemini-3.8-flash","gemini-3.5-flash-lite"]
        case .gpt:
            if service.mode == .subscription {
                struct List: Decodable {
                    struct Entry: Decodable { let slug: String; let visibility: String? }
                    let models: [Entry]
                }
                let file = URL.homeDirectory.appendingPathComponent(".codex/models_cache.json")
                if let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode(List.self, from: data) {
                    let names = list.models.filter { $0.visibility == "list" && validModel($0.slug) }.map(\.slug)
                    if !names.isEmpty { return names }
                }
            }
            return ["gpt-5.4","gpt-5-mini"]
        }
    }
}

struct ModelsSheet: View {
    @EnvironmentObject var s: Workspace
    @Environment(\.dismiss) var dismiss
    let room: Room
    @State private var members: [Member]
    @State private var errorText = ""
    let catalog: [Service:[String]]
    init(room: Room) {
        self.room = room
        _members = State(initialValue: room.members)
        catalog = Dictionary(uniqueKeysWithValues: room.members.map { ($0.id, Catalog.choices(for: $0.id)) })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Sohbet modelleri").font(.title2.bold())
            Text("Değişiklik yalnızca bu sohbette, ajanın bir sonraki isteğinde geçerli olur. Model erişimi hesabına bağlıdır.").foregroundStyle(.secondary)
            ForEach($members) { $member in
                HStack {
                    Badge(service: member.id)
                    VStack(alignment: .leading) {
                        Text(member.id.id).font(.headline)
                        Text(member.id.mode.rawValue).font(.caption).foregroundStyle(.secondary)
                    }.frame(width: 90, alignment: .leading)
                    if member.id.mode == .manual {
                        Text("Modeli web sohbetinden seç.").foregroundStyle(.secondary)
                    } else {
                        TextField(member.id.mode == .api ? member.id.model : "İstemci varsayılanı", text: Binding(get: { member.selectedModel ?? "" }, set: { member.selectedModel = $0.clean.isEmpty ? nil : $0.clean })).textFieldStyle(.roundedBorder)
                        Menu("Seç") {
                            Button("Varsayılan") { member.selectedModel = nil }
                            Divider()
                            ForEach(catalog[member.id] ?? [], id: \.self) { model in
                                Button(model) { member.selectedModel = model }
                            }
                        }.frame(width: 72)
                    }
                }
            }
            HStack {
                Text(errorText).foregroundStyle(.red)
                Spacer()
                Button("Vazgeç") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Kaydet") {
                    do { try s.applyModels(members, to: room.id); dismiss() }
                    catch { errorText = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 585)
    }
}
