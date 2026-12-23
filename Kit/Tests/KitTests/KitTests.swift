import XCTest
@testable import Kit

final class KitTests: XCTestCase {
    private let now = Fmt.parse("2026-12-24T12:00:00Z")!
    private let code = "0123456789abcdef0123456789abcdef"
    private let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Shared/lang")

    override func tearDown() { L10n.use("de", nil) }

    private func host(_ extra: [String: JSON] = [:]) -> DnsHost {
        var j: JSON = ["id": 1, "host": "zuhause.dns-ip.net", "name": "zuhause.dns-ip.net", "ipv4": "203.0.113.7", "ipv6": nil, "monitor_hours": 24,
                       "last_ip_update": "2026-12-24T12:00:00+01:00", "created": "2026-12-01T00:00:00+01:00"]
        for (k, v) in extra { j[k] = v }
        return DnsHost(j)
    }
    private func use(_ l: String) throws { L10n.use(l, try Data(contentsOf: folder.appendingPathComponent("\(l).json"))) }

    func testPairCode() {
        for s in [code, " \(code)\n", "https://www.dns-ip.net/app#\(code)", "https://dns-ip.net/app#\(code)", "dnsip://pair#\(code)"] { XCTAssertEqual(pairCode(s), code) }
        for s in [nil, "", "https://www.dns-ip.net/app", "https://boese.example/app#\(code)", "https://www.dns-ip.net.boese.example/app#\(code)", "\(code)0", code.uppercased()] {
            XCTAssertNil(pairCode(s))
        }
    }

    func testHealth() {
        XCTAssertEqual(host().health(now), .ok)
        XCTAssertEqual(host(["paused": true]).health(now), .paused)
        XCTAssertEqual(host(["last_ip_update": "2026-12-22T11:00:00+00:00"]).health(now), .late)
        XCTAssertEqual(host(["monitor_hours": 0, "last_ip_update": "2026-10-01T00:00:00+00:00"]).health(now), .ok)
        XCTAssertEqual(host(["ipv4": nil, "last_ip_update": nil]).health(now), .none)
        XCTAssertEqual(DnsHost.sorted([host(), host(["name": "zz", "last_ip_update": "2026-12-01T00:00:00Z"])], now).first?.name, "zz")
    }

    func testDerive() {
        XCTAssertTrue(host().derive == Optional<JSON>.none)
        XCTAssertTrue(host(["ipv6_derive": nil]).derive == Optional<JSON>.none)
        XCTAssertEqual(host(["ipv6_derive": ["from_host": "a", "interface_id": "::1"]]).derive?["from_host"].str, "a")
    }

    func testPluralsAndLanguages() throws {
        XCTAssertEqual(host(["last_ip_update": "2026-12-22T11:00:00Z"]).line(now), "Kein Update seit 2 Tagen")
        try use("pl")
        XCTAssertEqual([1, 3, 5, 12, 22].map { tn("%d Host", "%d Hosts", $0) }, ["1 host", "3 hosty", "5 hostów", "12 hostów", "22 hosty"])
        try use("en")
        XCTAssertEqual(host(["last_ip_update": "2026-12-22T11:00:00Z"]).line(now), "No update for 2 days")
        for l in L10n.names.map(\.code) where l != "de" {
            let d = JSON(data: try Data(contentsOf: folder.appendingPathComponent("\(l).json")))
            guard case .object(let o)? = d else { return XCTFail(l) }
            XCTAssertGreaterThan(o.count, 200, l)
        }
    }

    func testReport() {
        XCTAssertEqual(ReportOutcome("good 203.0.113.9", nil).ipv4, "203.0.113.9")
        XCTAssertEqual(ReportOutcome("nochg 203.0.113.9", "good 2001:db8::1").ipv6, "2001:db8::1")
        XCTAssertTrue(ReportOutcome("badauth", nil).badToken)
        XCTAssertFalse(ReportOutcome(nil, nil).badToken, "ohne Verbindung bleibt der Token")
        XCTAssertFalse(ReportOutcome("dnserr", nil).error.isEmpty)
        XCTAssertEqual(ReportOutcome.body(Data("HTTP/1.1 200 OK\r\nServer: x\r\n\r\ngood 203.0.113.9\n".utf8)), "good 203.0.113.9")
        XCTAssertNil(ReportOutcome.body(Data("HTTP/1.1 502 Bad Gateway\r\n\r\nx".utf8)))
        XCTAssertNil(ReportOutcome.body(Data()))
    }

    func testAnswers() throws {
        XCTAssertEqual(try Api.read(200, Data(#"{"ok":true,"data":[{"id":7}],"message":"Gut"}"#.utf8)).data.list.first?["id"].int, 7)
        XCTAssertThrowsError(try Api.read(401, Data(#"{"ok":false,"error":{"code":"unauthorized","message":"Nein"}}"#.utf8))) { XCTAssertEqual(($0 as? ApiError)?.status, 401) }
        XCTAssertThrowsError(try Api.read(200, Data("<html>WLAN-Anmeldung</html>".utf8))) { XCTAssertTrue($0 is Offline) }
        XCTAssertEqual(JSON.object(["a": 1, "b": true]).data.count, #"{"a":1,"b":true}"#.count)
    }

    func testTargets() {
        XCTAssertEqual(Target("https://www.dns-ip.net/support?id=4"), .ticket(4))
        XCTAssertEqual(Target("https://www.dns-ip.net/setup?host=3"), .host(3))
        XCTAssertEqual(Target("https://www.dns-ip.net/account#apps"), .account)
        XCTAssertNil(Target("https://boese.example/"))
    }
}
