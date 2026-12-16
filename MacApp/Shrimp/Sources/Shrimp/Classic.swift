import SwiftUI
import Darwin

// Shared visual components from ClaudeRemote/SidebarCards.swift and NativeChatView.swift.
struct StatRow: View {
    let icon: String
    let label: String
    let value: Double
    let text: String

    private var color: Color {
        if value > 0.9 { return .red }
        if value > 0.75 { return .orange }
        return .accentColor
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.caption).foregroundStyle(.secondary).frame(width: 16)
            Text(label).font(.caption).frame(width: 34, alignment: .leading)
            ProgressView(value: min(max(value, 0), 1)).tint(color)
            Text(text).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 110, alignment: .trailing).lineLimit(1)
        }
    }
}

struct PowerButton: View {
    let icon: String
    let label: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 13))
                Text(label).font(.system(size: 10))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
    }
}

struct UsageStat: View {
    let title: String
    let value: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.callout).fontWeight(.semibold).monospacedDigit()
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct RichText: View {
    let raw: String
    init(_ raw: String) { self.raw = raw }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(segments().enumerated()), id: \.offset) { _, seg in
                if seg.isCode { CodeBlock(text: seg.text) }
                else { Text(markdown(seg.text)).textSelection(.enabled) }
            }
        }
    }

    private struct Seg { let text: String; let isCode: Bool }
    private func segments() -> [Seg] {
        var out: [Seg] = []
        let parts = raw.components(separatedBy: "```")
        // Tek sayıda ``` (kapanmamış fence) → son bölge KOD DEĞİL, düz metin
        // (streaming sırasında gelen tek ``` prose'u kod kutusuna sokmasın).
        let hasUnclosed = (parts.count - 1) % 2 == 1
        for (i, p) in parts.enumerated() {
            let isLast = i == parts.count - 1
            let isCode = (i % 2 == 1) && !(hasUnclosed && isLast)
            var t = p
            if isCode {
                // ilk satır dil etiketi olabilir → at
                if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
                t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
            }
            // boş bölgeleri atla (kod dahil → boş siyah kutu olmasın)
            if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            out.append(Seg(text: t, isCode: isCode))
        }
        return out.isEmpty ? [Seg(text: raw, isCode: false)] : out
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

struct CodeBlock: View {
    let text: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
        }
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
    }
}


private struct MacStats {
    var total = Double(ProcessInfo.processInfo.physicalMemory)
    var used = 0.0
    var capacity = 0.0
    var free = 0.0
    var cpu: Double?
    private var previous: (busy: UInt32, idle: UInt32)?

    mutating func update() {
        let port = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, port) }
        var ticks = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: ticks) / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &ticks) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(port, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let t = ticks.cpu_ticks
            let busy = t.0 &+ t.1 &+ t.3
            if let previous {
                let d = Double(busy &- previous.busy)
                cpu = d / max(1, d + Double(t.2 &- previous.idle))
            }
            previous = (busy, t.2)
        }
        var vm = vm_statistics64()
        var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
                host_statistics64(port, HOST_VM_INFO64, $0, &n)
            }
        }
        if status == KERN_SUCCESS {
            let pages = Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
            used = min(total, pages * Double(vm_kernel_page_size))
        }
        if let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]) {
            capacity = Double(values.volumeTotalCapacity ?? 0)
            free = Double(values.volumeAvailableCapacity ?? 0)
        }
    }
}

private func bytes(_ value: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
}

struct MacCard: View {
    @EnvironmentObject var s: Workspace
    @State private var expanded = true
    @State private var stats = MacStats()
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Circle().fill(.green).frame(width: 9, height: 9)
                    Image(systemName: "desktopcomputer").font(.callout).foregroundStyle(.secondary)
                    Text(ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 10)
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    StatRow(icon: "cpu", label: "CPU", value: stats.cpu ?? 0,
                            text: stats.cpu.map { String(format: "%%%.0f", $0 * 100) } ?? "…")
                    StatRow(icon: "memorychip", label: "RAM", value: stats.used / stats.total,
                            text: "\(bytes(stats.used)) / \(bytes(stats.total))")
                        .help("Aktif, sıkıştırılmış ve kilitli bellek")
                    StatRow(icon: "internaldrive", label: "Disk", value: stats.capacity > 0 ? 1 - stats.free / stats.capacity : 0,
                            text: "\(bytes(stats.free)) boş")
                    HStack(spacing: 6) {
                        Image(systemName: "clock")
                        let minutes = Int(ProcessInfo.processInfo.systemUptime) / 60
                        Text("Açık: \(minutes / 60) sa \(minutes % 60) dk")
                        Spacer()
                        Image(systemName: "bubble.left.and.bubble.right")
                        Text("\(s.rooms.count)")
                    }.font(.caption2).foregroundStyle(.secondary)
                    Divider()
                    HStack(spacing: 8) {
                        PowerButton(icon: "arrow.clockwise", label: "Yenile", tint: .orange) { stats.update() }
                        PowerButton(icon: "person.crop.circle", label: "Hesaplar", tint: .blue) { s.page = .accounts }
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .task {
                    while !Task.isCancelled {
                        stats.update()
                        do { try await Task.sleep(for: .seconds(4)) } catch { break }
                    }
                }
            }
        }.classicCard()
    }
}

extension View {
    func classicCard() -> some View {
        background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.12)))
            .padding(.horizontal, 8).padding(.top, 6)
    }
}

struct ActivityCard: View {
    @EnvironmentObject var s: Workspace
    @State private var expanded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.callout).foregroundStyle(coral)
                    Text("Ajan Kullanımı").fontWeight(.semibold)
                    Spacer()
                    if s.running != nil { ProgressView().controlSize(.small) }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 10)
            if let room = s.rooms.first(where: { $0.id == s.running }) {
                let total = max(1, room.members.count * room.rounds)
                ProgressView(value: Double(total - room.pending.count) / Double(total))
                    .tint(coral).padding(.horizontal, 12).padding(.bottom, 10)
            }
            if expanded {
                HStack {
                    UsageStat(title: "Sohbet", value: "\(s.rooms.count)")
                    UsageStat(title: "Mesaj", value: "\(s.rooms.reduce(0) { $0 + $1.lines.count })")
                    UsageStat(title: "Bekleyen", value: "\(s.rooms.reduce(0) { $0 + $1.pending.count })")
                }.padding(.bottom, 12)
            }
        }.classicCard()
    }
}
