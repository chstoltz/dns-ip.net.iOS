import SwiftUI
import WidgetKit
import UserNotifications
import Kit

/// Zugang und gemeinsam benutzte Daten (Konto, Hosts). Alles Übrige laden die Ansichten selbst.
@MainActor @Observable
final class Repo {
    static let shared = Repo()

    private(set) var signedIn: Bool
    /// Antwort von GET app: Konto, Rolle, Push
    private(set) var info: JSON
    private(set) var hosts: [DnsHost]
    /// Warum die App abgemeldet ist (für die Anmeldeseite)
    private(set) var signedOut = ""
    @ObservationIgnored private var token: String?
    @ObservationIgnored var pushSent: String {
        get { UserDefaults.standard.string(forKey: "pushSent") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "pushSent") }
    }

    var role: String { info["user"]["role"].str }
    var manager: Bool { role == "admin" || role == "subadmin" }
    var userId: Int { info["user"]["id"].int ?? 0 }
    var username: String { info["user"]["username"].str }
    var device: String { String(UIDevice.current.name.prefix(50)) }

    private init() {
        // Der Schlüsselbund überlebt das Löschen der App: Nach einer Neuinstallation nicht ungefragt wieder angemeldet sein
        if !UserDefaults.standard.bool(forKey: "installed") {
            for k in ["token", "phone", "cache"] { Keychain.write(nil, k) }
            Keychain.write(nil, "widget", group: Keychain.shared)
            UserDefaults.standard.set(true, forKey: "installed")
        }
        token = Keychain.read("token").map { String(decoding: $0, as: UTF8.self) }
        let cache = Keychain.read("cache").flatMap(JSON.init(data:)) ?? [:]
        signedIn = token != nil
        info = cache["info"]
        hosts = cache["hosts"].list.map(DnsHost.init)
    }

    func signIn(_ a: Answer) {
        token = a.data["token"].str
        Keychain.write(Data(token!.utf8), "token")
        info = ["user": a.data["user"]]
        signedOut = ""
        signedIn = true
        save()
    }

    /// Jeder Aufruf mit Token: Ist er ungültig (Gerät im Konto abgemeldet, Kennwort geändert), endet die Anmeldung hier.
    func call<T: Sendable>(_ block: @Sendable (Api) async throws -> T) async throws -> T {
        let used = token
        do { return try await block(Api(token: used)) } catch let e as ApiError {
            if e.status == 401, used != nil, used == token { forget(t("Du wurdest abgemeldet. Bitte melde dich erneut an.")) }
            throw e
        }
    }

    func refresh() async {
        guard signedIn, let a = try? await call({ try await $0.get("app") }) else { return }
        info = a.data
        save()
    }

    @discardableResult
    func loadHosts() async throws -> [DnsHost] {
        hosts = try await call { try await $0.get("hosts") }.data.list.map(DnsHost.init)
        save()
        return hosts
    }

    func signOut() async {
        // Tokens zum Melden der eigenen Adresse gehören zu diesem Gerät: mit abräumen
        for id in PhoneIp.shared.hosts.keys { await PhoneIp.shared.disable(id) }
        _ = try? await Api(token: token).delete("app")
        forget()
    }

    func forget(_ reason: String = "") {
        token = nil
        for k in ["token", "cache"] { Keychain.write(nil, k) }
        PhoneIp.shared.clear()
        pushSent = ""
        UIApplication.shared.unregisterForRemoteNotifications()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        AppLock.shared.reset()
        hosts = []
        info = [:]
        signedOut = reason
        signedIn = false
        Ui.shared.reset()
        widget()
    }

    private func save() {
        Keychain.write(JSON.object(["info": info, "hosts": .array(hosts.map(\.json))]).data, "cache")
        widget()
    }

    func widget() {
        Snapshot.write(signedIn: signedIn, locked: AppLock.shared.enabled, hosts: hosts)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
