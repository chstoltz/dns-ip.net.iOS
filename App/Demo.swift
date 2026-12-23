#if DEBUG
import SwiftUI
import Kit

/// Nur im Testbuild: Antworten aus einer Aufzeichnung der lokalen Testinstanz (tools/aufnahme.py) statt vom Server, für Bildschirmfotos und
/// Rundgang im Simulator. Umgebung: DEMO_FILE=<Pfad>, DEMO_PAGE=<Seite>.
enum Demo {
    nonisolated(unsafe) fileprivate static var answers: JSON = [:]

    @MainActor static func start() {
        let env = ProcessInfo.processInfo.environment
        guard let file = env["DEMO_FILE"], let data = FileManager.default.contents(atPath: file), let json = JSON(data: data) else { return }
        answers = json
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [Replay.self]
        Api.session = URLSession(configuration: c)
        let page = env["DEMO_PAGE"] ?? "hosts"
        guard page != "login" else { return Repo.shared.forget() }
        Repo.shared.signIn(Answer(message: "", data: ["token": "demo", "user": json["GET app"]["data"]["user"]]))
        let ui = Ui.shared
        switch page {
        case "host": ui.paths[.hosts] = [.host(1)]
        case "history": ui.paths[.hosts] = [.history(1, json["GET hosts/1"]["data"]["name"].str)]
        case "new": ui.paths[.hosts] = [.hostNew]
        case "tickets": ui.tab = .tickets
        case "ticket": ui.tab = .tickets; ui.paths[.tickets] = [.ticket(1)]
        case "users": ui.tab = .users
        case "user": ui.tab = .users; ui.paths[.users] = [.user(3)]
        case "account": ui.tab = .account
        case "settings": ui.tab = .account; ui.paths[.account] = [.settings]
        case "twofactor": ui.tab = .account; ui.paths[.account] = [.twoFactor]
        case "tokens": ui.tab = .account; ui.paths[.account] = [.tokens]
        case "apps": ui.tab = .account; ui.paths[.account] = [.apps]
        default: break
        }
    }

    final class Replay: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let u = request.url!
            let path = String(u.path.dropFirst("/api/v1/".count)) + (u.query.map { "?\($0)" } ?? "")
            let found = Demo.answers["\(request.httpMethod ?? "GET") \(path)"]
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: found.exists ? found.data : JSON.object(["ok": true, "data": [], "message": ""]).data)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
}
#endif
