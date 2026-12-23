import SwiftUI
import Kit

struct MainView: View {
    @State private var ui = Ui.shared
    @State private var repo = Repo.shared

    var body: some View {
        TabView(selection: $ui.tab) {
            page(.hosts, t("Hosts"), "server.rack") { HostsView() }
            page(.tickets, t("Support"), "bubble.left.and.bubble.right") { TicketsView() }.badge(repo.info["tickets_waiting"].int ?? 0)
            if repo.manager { page(.users, t("Konten"), "person.2") { UsersView() } }
            page(.account, t("Konto"), "person.crop.circle") { AccountView() }
        }
        .modifier(Toast())
        .modifier(Questions())
        .task(id: ui.stamp) { await repo.refresh() }
        .task { await Push.ensure() }
    }

    private func page(_ tab: Tab, _ title: String, _ icon: String, @ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack(path: ui.path(tab)) { root().navigationDestination(for: Screen.self) { ScreenView(screen: $0) } }
            .tabItem { Label(title, systemImage: icon) }
            .tag(tab)
    }
}

struct ScreenView: View {
    let screen: Screen
    var body: some View {
        Group {
            switch screen {
            case .host(let id): HostView(id: id)
            case .hostNew: HostNewView()
            case .history(let id, let name): HistoryView(id: id, name: name)
            case .ticket(let id): TicketView(id: id)
            case .ticketNew(let host): TicketNewView(about: host)
            case .user(let id): UserView(id: id)
            case .userNew: UserNewView()
            case .tokens: TokensView()
            case .apps: AppsView()
            case .twoFactor: TwoFactorView()
            case .settings: SettingsView()
            case .about: AboutView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
