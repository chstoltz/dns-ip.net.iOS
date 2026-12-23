import Foundation
import Network
import Kit

/// Die Adresse dieses Geräts als IP eines Hosts melden. Dafür gibt es je Host einen eigenen Update-Token, wie ihn auch ein Router
/// benutzt. Der Server übernimmt die Absenderadresse; deshalb je ein Aufruf über IPv4 und über IPv6.
@MainActor @Observable
final class PhoneIp {
    static let shared = PhoneIp()
    /// Host-ID → {"token", "token_id", "at"}
    private(set) var hosts: [String: JSON] = [:]

    private init() {
        if case .object(let o)? = Keychain.read("phone").flatMap(JSON.init(data:)) { hosts = o }
    }

    private func save() { Keychain.write(hosts.isEmpty ? nil : JSON.object(hosts).data, "phone") }
    func clear() { hosts = [:]; save() }
    func at(_ id: Int) -> Date? { hosts["\(id)"].flatMap { Fmt.parse($0["at"].str) } }

    /// Einmal melden; beim ersten Mal wird der Token angelegt. @return Meldung für die Anzeige
    func report(_ id: Int) async throws -> String {
        let key = "\(id)", repo = Repo.shared
        if hosts[key] == nil {
            let device = repo.device
            let a = try await repo.call { try await $0.post("hosts/\(id)/tokens", ["label": JSON(device)]) }.data
            hosts[key] = ["token": a["token"], "token_id": a["id"]]
            save()
        }
        let auth = Data("\(repo.username):\(hosts[key]!["token"].str)".utf8).base64EncodedString()
        async let a4 = Self.send(.v4, auth)
        async let a6 = Self.send(.v6, auth)
        let r = await ReportOutcome(a4, a6)
        if r.badToken {
            hosts[key] = nil
            save()
            throw Offline(t("Der Token wurde gelöscht. Bitte melde die Adresse noch einmal."))
        }
        if r.ipv4.isEmpty && r.ipv6.isEmpty { throw Offline(r.error.isEmpty ? nil : r.error) }
        hosts[key]?["at"] = JSON(ISO8601DateFormatter().string(from: Date()))
        save()
        return t("Gemeldet: %s", [r.ipv4, r.ipv6].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// Nicht mehr melden: Token auf dem Server löschen.
    func disable(_ id: String) async {
        guard let entry = hosts[id] else { return }
        // Bei Hosts betreuter Konten gehört der Token deren Konto und lässt sich nur dort löschen
        if let n = entry["token_id"].int { _ = try? await Repo.shared.call { try await $0.delete("me/tokens/\(n)") } }
        hosts[id] = nil
        save()
    }

    /// URLSession lässt das Protokoll nicht wählen, Network.framework schon. HTTP/1.0: Der Server schließt nach der Antwort, ohne Stückelung.
    private nonisolated static func send(_ version: NWProtocolIP.Options.Version, _ auth: String) async -> String? {
        let p = NWParameters.tls
        (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = version
        let c = NWConnection(host: "www.dns-ip.net", port: 443, using: p)
        let request = "POST /nic/tokenupdate?detect=1 HTTP/1.0\r\nHost: www.dns-ip.net\r\nAuthorization: Basic \(auth)\r\nUser-Agent: \(Api.agent)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        let box = Box()
        return await withCheckedContinuation { go in
            let queue = DispatchQueue(label: "melden")
            @Sendable func finish(_ s: String?) {
                guard !box.done else { return }
                box.done = true
                c.cancel()
                go.resume(returning: s)
            }
            @Sendable func read() {
                c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, end, error in
                    if let data { box.data.append(data) }
                    if end || error != nil || box.data.count > 65536 { finish(ReportOutcome.body(box.data)) } else { read() }
                }
            }
            c.stateUpdateHandler = { state in
                switch state {
                case .ready: c.send(content: Data(request.utf8), completion: .contentProcessed { if $0 != nil { finish(nil) } else { read() } })
                case .failed: finish(nil)
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + 12) { finish(nil) }
            c.start(queue: queue)
        }
    }

    /// Nur auf der Warteschlange einer Verbindung benutzt
    private final class Box: @unchecked Sendable { var data = Data(); var done = false }
}
