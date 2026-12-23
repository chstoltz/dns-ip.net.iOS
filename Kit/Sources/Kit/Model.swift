import Foundation

public enum Health: String, Sendable { case ok, late, none, paused }

/// Ein Host, wie ihn die Schnittstelle liefert.
public struct DnsHost: Identifiable, Equatable, Sendable {
    public let json: JSON
    public init(_ json: JSON) { self.json = json }

    public var id: Int { json["id"].int ?? 0 }
    public var host: String { json["host"].str }
    public var name: String { json["name"].str }
    public var owner: String { json["owner"]["username"].str }
    public var ownerId: Int { json["owner"]["id"].int ?? 0 }
    public var isSub: Bool { !json["parent_host"].str.isEmpty }
    public var ipv4: String { json["ipv4"].str }
    public var ipv6: String { json["ipv6"].str }
    public var prefix: String { json["ipv6_prefix"].str }
    public var derive: JSON? {
        let d = json["ipv6_derive"]
        return d.exists ? .some(d) : Optional<JSON>.none                 // „nil“ allein wäre hier JSON.null
    }
    public var wildcard: Bool { json["wildcard"].bool }
    public var mail: Bool { json["notify_mail"].bool }
    public var xmpp: Bool { json["notify_xmpp"].bool }
    public var paused: Bool { json["paused"].bool }
    public var monitorHours: Int { json["monitor_hours"].int ?? 0 }
    public var lastUpdate: Date? { Fmt.parse(json["last_ip_update"].str) }
    public var created: Date? { Fmt.parse(json["created"].str) }
    public var failed: Int { json["failed_updates_7d"]["count"].int ?? 0 }

    public func health(_ now: Date = Date()) -> Health {
        if paused { return .paused }
        if ipv4.isEmpty && ipv6.isEmpty { return .none }
        if monitorHours > 0, (lastUpdate ?? created ?? now) < now.addingTimeInterval(-Double(monitorHours) * 3600) { return .late }
        return .ok
    }

    public func line(_ now: Date = Date()) -> String {
        switch health(now) {
        case .paused: return t("Pausiert")
        case .none: return t("Noch keine Adresse")
        case .late: return t("Kein Update seit %s", Fmt.ago(lastUpdate ?? created, now))
        case .ok: return [ipv4, ipv6].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        }
    }

    /// Probleme zuerst, sonst nach Namen.
    public static func sorted(_ list: [DnsHost], _ now: Date = Date()) -> [DnsHost] {
        list.sorted { a, b in
            let (x, y) = (a.health(now) == .late, b.health(now) == .late)
            return x == y ? a.name.lowercased() < b.name.lowercased() : x
        }
    }

    public static func summary(_ list: [DnsHost], _ now: Date = Date()) -> String {
        let late = list.filter { $0.health(now) == .late }.count
        if list.isEmpty { return t("Noch keine Hosts") }
        return late > 0 ? tn("%d Host ohne Update", "%d Hosts ohne Update", late) : t("Alles in Ordnung")
    }
}

public enum Fmt {
    public static func parse(_ s: String) -> Date? { s.isEmpty ? nil : ISO8601DateFormatter().date(from: s) }

    public static func date(_ d: Date?) -> String {
        guard let d else { return t("nie") }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }

    public static func ago(_ d: Date?, _ now: Date = Date()) -> String {
        guard let d else { return t("nie") }
        let min = max(0, Int(now.timeIntervalSince(d) / 60))
        if min < 1 { return t("gerade eben") }
        if min < 60 { return tn("%d Minute", "%d Minuten", min) }
        if min < 48 * 60 { return tn("%d Stunde", "%d Stunden", min / 60) }
        return tn("%d Tag", "%d Tagen", min / 1440)
    }

    public static func role(_ r: String) -> String { r == "admin" ? t("Admin") : r == "subadmin" ? t("Unteradmin") : t("Benutzer") }

    /// Ergebnis eines Updates aus dem Verlauf: Text und ob es geklappt hat
    public static func result(_ r: String) -> (text: String, ok: Bool) {
        if r.contains("badauth") { return (t("Anmeldung fehlgeschlagen"), false) }
        if r.contains("dnserr") { return (t("DNS-Anbieter nicht erreichbar"), false) }
        if r.contains("ignored") { return (t("Adresse nicht öffentlich"), false) }
        if r.contains("abuse") { return (t("Ungültige Adresse"), false) }
        if r.contains("good") { return (t("Neue Adresse"), true) }
        if r.contains("nochg") { return (t("Unverändert"), true) }
        return (r, true)
    }
}

/// Code aus dem QR-Code: https://www.dns-ip.net/app#<32 Hex-Zeichen>, dnsip://pair#… oder der Code allein (eingefügt).
public func pairCode(_ text: String?) -> String? {
    var s = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    for p in ["https://www.dns-ip.net/app#", "https://www.dns-ip.net/app/#", "https://dns-ip.net/app#", "https://dns-ip.net/app/#", "dnsip://pair#", "dnsip://pair/#"] where s.hasPrefix(p) {
        s = String(s.dropFirst(p.count))
        break
    }
    return s.count == 32 && s.allSatisfy { "0123456789abcdef".contains($0) } ? s : nil
}

/// Wohin eine Mitteilung oder ein Link führt
public enum Target: Equatable, Sendable {
    case hosts, host(Int), tickets, ticket(Int), account

    public init?(_ url: String) {
        let id = URLComponents(string: url)?.queryItems?.first { $0.name == "id" || $0.name == "host" }?.value.flatMap(Int.init)
        if url.contains("/support") { self = id.map(Target.ticket) ?? .tickets }
        else if url.contains("/setup"), let id { self = .host(id) }
        else if url.contains("/account") { self = .account }
        else if url.isEmpty || url == "dnsip://hosts" { self = .hosts }
        else { return nil }
    }
}
