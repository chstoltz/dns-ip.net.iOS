import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Der Server hat geantwortet und abgelehnt; die Meldung ist schon in der Sprache der App.
public struct ApiError: LocalizedError {
    public let status: Int, code: String, message: String
    public var errorDescription: String? { message }
}

public struct Offline: LocalizedError {
    public let message: String
    public init(_ message: String? = nil) { self.message = message ?? t("Keine Verbindung zum Server. Bitte versuche es erneut.") }
    public var errorDescription: String? { message }
}

/// Antwort {"ok":true,"data":…,"message":…}
public struct Answer: Sendable {
    public let message: String, data: JSON
    public init(message: String, data: JSON) { self.message = message; self.data = data }
}

public struct Api: Sendable {
    public static let server = "https://www.dns-ip.net"
    public nonisolated(unsafe) static var agent = "dnsip-ios"
    public nonisolated(unsafe) static var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpShouldSetCookies = false
        c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()

    private let token: String?
    public init(token: String?) { self.token = token }

    public func get(_ path: String) async throws -> Answer { try await call("GET", path) }
    public func post(_ path: String, _ body: JSON = [:]) async throws -> Answer { try await call("POST", path, body) }
    public func put(_ path: String, _ body: JSON = [:]) async throws -> Answer { try await call("PUT", path, body) }
    public func patch(_ path: String, _ body: JSON) async throws -> Answer { try await call("PATCH", path, body) }
    public func delete(_ path: String, _ body: JSON = [:]) async throws -> Answer { try await call("DELETE", path, body) }

    private func call(_ method: String, _ path: String, _ body: JSON? = nil) async throws -> Answer {
        var r = URLRequest(url: URL(string: "\(Api.server)/api/v1/\(path)")!)
        r.httpMethod = method
        if let body {
            r.httpBody = body.data
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(L10n.lang, forHTTPHeaderField: "Accept-Language")
        r.setValue(Api.agent, forHTTPHeaderField: "User-Agent")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do { (data, response) = try await Api.session.data(for: r) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Offline()
        }
        return try Api.read((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    static func read(_ status: Int, _ data: Data) throws -> Answer {
        // Anmeldeseiten fremder WLANs und Fehlerseiten eines Proxys sind kein JSON
        guard let json = JSON(data: data), case .object = json else { throw Offline(t("Der Server ist zurzeit nicht erreichbar.")) }
        let e = json["error"]
        if e.exists || !(200..<300).contains(status) {
            let m = e["message"].str
            throw ApiError(status: status, code: e["code"].str, message: m.isEmpty ? t("Der Server ist zurzeit nicht erreichbar.") : m)
        }
        return Answer(message: json["message"].str, data: json["data"])
    }
}

/// Antworten der Update-Adresse („good 1.2.3.4“, „nochg …“, „badauth“, „dnserr“ …) auswerten; nil = über dieses Protokoll keine Verbindung.
public struct ReportOutcome: Equatable, Sendable {
    public let ipv4: String, ipv6: String, badToken: Bool, error: String

    public init(_ a4: String?, _ a6: String?) {
        func address(_ a: String?) -> String {
            let p = (a ?? "").split(whereSeparator: \.isWhitespace)
            return p.count > 1 && (p[0] == "good" || p[0] == "nochg") ? String(p[1]) : ""
        }
        let all = [a4, a6].compactMap { $0 }
        ipv4 = address(a4)
        ipv6 = address(a6)
        badToken = !all.isEmpty && all.allSatisfy { $0.hasPrefix("badauth") }
        error = all.contains { $0.hasPrefix("dnserr") } ? t("Der DNS-Anbieter ist zurzeit nicht erreichbar. Bitte versuche es später erneut.")
            : all.contains { $0.hasPrefix("nohost") } ? t("Unbekannter Host.") : ""
    }

    /// Text der Antwort aus rohem HTTP; nil bei anderem Status als 200
    public static func body(_ http: Data) -> String? {
        let s = String(decoding: http, as: UTF8.self)
        guard let cut = s.range(of: "\r\n\r\n") else { return nil }
        let status = s.prefix { $0 != "\r\n" && $0 != "\r" }.split(separator: " ")
        guard status.count > 1, status[1] == "200" || status[1] == "401" else { return nil }
        return s[cut.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
