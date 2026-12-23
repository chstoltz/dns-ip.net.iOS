import WidgetKit
import SwiftUI
import Kit

struct Entry: TimelineEntry {
    let date: Date
    var signedIn = false, hosts: [DnsHost] = [], all: [DnsHost] = []
}

struct Provider: TimelineProvider {
    init() { L10n.load(from: .main) }

    private func entry(_ date: Date) -> Entry {
        let s = Snapshot.read()
        let hosts = s["hosts"].list.map(DnsHost.init)
        return Entry(date: date, signedIn: s["signed_in"].bool, hosts: hosts, all: s["locked"].bool ? s["summary_only"].list.map(DnsHost.init) : hosts)
    }

    func placeholder(in context: Context) -> Entry { entry(Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let e = entry(Date())
        guard context.isPreview, !e.signedIn else { return completion(e) }
        // Beispiel in der Widget-Auswahl
        let demo = ["zuhause", "nas.zuhause"].map { DnsHost(["name": JSON("\($0).dns-ip.net"), "ipv4": "203.0.113.42"]) }
        completion(Entry(date: Date(), signedIn: true, hosts: demo, all: demo))
    }
    /// Kein eigener Netzabruf: Der Stand kommt aus der App. Stündlich neu rechnen, damit überfällige Hosts auch ohne App auffallen.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: (0..<12).map { entry(Date().addingTimeInterval(Double($0) * 3600)) }, policy: .atEnd))
    }
}

struct HostsWidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    private var late: Bool { entry.all.contains { $0.health(entry.date) == .late } }
    private var summary: String { entry.signedIn ? DnsHost.summary(entry.all, entry.date) : t("Bitte in der App anmelden") }
    private var icon: String { !entry.signedIn ? "person.crop.circle" : late ? "exclamationmark.triangle.fill" : "checkmark.circle.fill" }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: Label(summary, systemImage: icon)
            case .accessoryRectangular:
                VStack(alignment: .leading) { Text("dns-ip.net").font(.headline); Text(summary) }.frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Label(summary, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(late ? Color.red : .accentColor)
                    ForEach(DnsHost.sorted(entry.hosts, entry.date).prefix(family == .systemSmall ? 3 : 4)) { h in
                        let s = h.health(entry.date)
                        HStack(spacing: 6) {
                            Circle().fill(s == .ok ? Color.accentColor : s == .late ? .red : .gray).frame(width: 7, height: 7)
                            Text(h.name).font(.caption).lineLimit(1)
                            if family != .systemSmall && s != .ok { Spacer(); Text(h.line(entry.date)).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(URL(string: "dnsip://hosts"))
    }
}

@main
struct HostWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "net.dnsip.hosts", provider: Provider()) { HostsWidgetView(entry: $0) }
            .configurationDisplayName("WIDGET_NAME")
            .description("WIDGET_TEXT")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
