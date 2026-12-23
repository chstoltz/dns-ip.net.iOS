import SwiftUI
import Kit

enum Tab: Hashable { case hosts, tickets, users, account }

enum Screen: Hashable {
    case host(Int), hostNew, history(Int, String), ticket(Int), ticketNew(String), user(Int), userNew, tokens, apps, twoFactor, settings, about
}

/// Rückfrage; mit password muss das Kennwort eingegeben werden.
struct Question {
    var title: String, text = "", button: String, danger = false, password = false
    let ok: (String) async throws -> String
}

@MainActor @Observable
final class Ui {
    static let shared = Ui()
    var tab = Tab.hosts
    var paths: [Tab: [Screen]] = [:]
    var question: Question?
    private(set) var toast = ""
    private(set) var busy = false
    /// Nach jeder Änderung erhöht: offene Seiten laden neu
    private(set) var stamp = 0
    /// Code aus einem Link, solange niemand angemeldet ist
    var pair: String?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    func path(_ tab: Tab) -> Binding<[Screen]> { Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 }) }
    func open(_ s: Screen) { paths[tab, default: []].append(s) }
    func back() { _ = paths[tab]?.popLast() }
    func replace(_ s: Screen) { back(); open(s) }
    func changed() { stamp += 1 }
    func reset() { tab = .hosts; paths = [:]; question = nil }

    func say(_ text: String) {
        guard !text.isEmpty else { return }
        toast = text
        UIAccessibility.post(notification: .announcement, argument: text)
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(min(8, 3 + text.count / 25))); if !Task.isCancelled { toast = "" } }
    }

    /// Aktion am Server: Meldung oder Fehler als Hinweis, danach laden offene Seiten neu.
    func run(_ block: @escaping () async throws -> String) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                say(try await block())
                changed()
            } catch is CancellationError {} catch { say(error.localizedDescription) }
        }
    }

    /// Kurzform: ein Aufruf, dann optional etwas in der Ansicht
    func send(_ call: @escaping @Sendable (Api) async throws -> Answer, done: @escaping (Answer) -> Void = { _ in }) {
        run {
            let a = try await Repo.shared.call(call)
            done(a)
            return a.message
        }
    }

    /// Adresse aus Mitteilung, Widget oder Link öffnen
    func follow(_ url: String) {
        if let code = pairCode(url) {
            if Repo.shared.signedIn { say(t("Du bist schon angemeldet. Melde dich zuerst ab, um ein anderes Konto zu verwenden.")) } else { pair = code }
            return
        }
        guard Repo.shared.signedIn, let target = Target(url) else { return }
        switch target {
        case .hosts: tab = .hosts; paths[.hosts] = []
        case .host(let id): tab = .hosts; paths[.hosts] = [.host(id)]
        case .tickets: tab = .tickets; paths[.tickets] = []
        case .ticket(let id): tab = .tickets; paths[.tickets] = [.ticket(id)]
        case .account: tab = .account; paths[.account] = []
        }
    }
}
