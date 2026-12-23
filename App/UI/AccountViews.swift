import SwiftUI
import Kit

struct AccountView: View {
    @State private var secure: SecureChange.Kind?
    @State private var xmpp = ""
    @State private var editXmpp = false
    private let ui = Ui.shared, repo = Repo.shared

    var body: some View {
        Page(t("Konto"), load: { try await repo.call { try await $0.get("me") }.data }) { u in
            Section {
                HStack { Text(u["username"].str).font(.headline); if u["role"].str != "user" { Pill(Fmt.role(u["role"].str)) } }
                if let limit = u["hosts"]["limit"].int { Muted(t("%d von höchstens %d Hosts", u["hosts"]["count"].int ?? 0, limit)) }
                line(t("E-Mail"), u["email"].str) { secure = .email(u["email"].str) }
                if u["email_pending"].exists {
                    Notice(t("%s wartet auf Bestätigung. Bitte öffne den Link in der E-Mail.", u["email_pending"].str), "envelope.badge", .gray)
                    Button(t("Änderung abbrechen")) { ui.send { try await $0.delete("me/email") } }
                }
                line(t("Kennwort ändern"), "") { secure = .password }
                line(t("XMPP-Adresse"), u["xmpp"].str.isEmpty ? t("keine") : u["xmpp"].str) { xmpp = u["xmpp"].str; editXmpp = true }
                Choice(t("Sprache für E-Mails"), u["language"].str, L10n.names.map { ($0.code, $0.name) }) { l in ui.send { try await $0.patch("me", ["language": JSON(l)]) } }
            }
            Section(t("Sicherheit")) {
                Go(t("Zwei-Faktor-Anmeldung"), "lock.shield", text: twofaName(u["twofa"].str), .twoFactor)
                Go(t("Update-Tokens"), "key", text: t("für Router und Geräte"), .tokens)
                Go(t("Verbundene Apps"), "iphone", .apps)
            }
            Section(t("App")) {
                Go(t("Einstellungen der App"), "gearshape", text: t("Push, App-Sperre, Darstellung"), .settings)
                Link(destination: URL(string: "\(Api.server)/help?lang=\(L10n.lang)")!) { Label(t("Hilfe auf der Webseite"), systemImage: "questionmark.circle") }
                Go(t("Über diese App"), "info.circle", text: t("Version %s", AppInfo.version), .about)
            }
            Section {
                Button { ui.question = Question(title: t("Abmelden?"), text: t("Die App vergisst alle Daten dieses Kontos."), button: t("Abmelden")) { _ in await repo.signOut(); return "" } } label: {
                    Label(t("Abmelden"), systemImage: "rectangle.portrait.and.arrow.right")
                }
                Button(role: .destructive) {
                    ui.question = Question(title: t("Konto löschen?"), text: t("Dein Konto wird samt allen Hosts und DNS-Einträgen gelöscht. Das lässt sich nicht rückgängig machen."), button: t("Endgültig löschen"), danger: true, password: true) { pw in
                        _ = try await repo.call { try await $0.delete("me", ["current_password": JSON(pw)]) }
                        repo.forget(t("Dein Konto wurde gelöscht."))
                        return ""
                    }
                } label: { Label(t("Konto löschen"), systemImage: "trash").foregroundStyle(.red) }
            }
        }
        .sheet(item: $secure) { SecureChange(kind: $0) }
        .alert(t("XMPP-Adresse"), isPresented: $editXmpp) {
            TextField(t("XMPP-Adresse"), text: $xmpp).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(t("Speichern")) { let x = xmpp.trimmingCharacters(in: .whitespaces); ui.send { try await $0.patch("me", ["xmpp": JSON(x)]) } }
            Button(t("Abbrechen"), role: .cancel) {}
        }
    }

    private func line(_ title: String, _ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(title).foregroundStyle(Color.primary); if !text.isEmpty { Muted(text) } }
                Spacer()
                Image(systemName: "pencil").accessibilityHidden(true)
            }
        }
    }
}

/// E-Mail-Adresse oder Kennwort ändern: nur mit dem aktuellen Kennwort
struct SecureChange: View {
    enum Kind: Identifiable { case email(String), password; var id: Int { if case .password = self { return 1 }; return 0 } }
    let kind: Kind
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @State private var again = ""
    @State private var current = ""

    var body: some View {
        NavigationStack {
            Form {
                if case .password = kind {
                    Section {
                        Field(t("Neues Kennwort"), $value, password: true).textContentType(.newPassword)
                        Field(t("Neues Kennwort wiederholen"), $again, password: true).textContentType(.newPassword)
                    } footer: { Text(t("Mindestens 8 Zeichen, ohne &, ? und =.") + "\n" + t("Router, die sich mit dem Kennwort anmelden, brauchen danach das neue. Alle anderen Geräte und Browser werden abgemeldet.")) }
                } else { Section { Field(t("Neue E-Mail-Adresse"), $value, keyboard: .emailAddress) } }
                Section { Field(t("Aktuelles Kennwort"), $current, password: true).textContentType(.password) }
            }
            .onAppear { if case .email(let e) = kind { value = e; again = e } }
            .navigationTitle(isPassword ? t("Kennwort ändern") : t("E-Mail-Adresse ändern")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Speichern")) {
                        let (v, c, p) = (value, current, isPassword)
                        dismiss()
                        Ui.shared.send { p ? try await $0.put("me/password", ["password": JSON(v), "current_password": JSON(c)]) : try await $0.put("me/email", ["email": JSON(v), "current_password": JSON(c)]) }
                    }
                    .disabled(value.isEmpty || current.isEmpty || (isPassword && value != again))
                }
            }
        }
    }
    private var isPassword: Bool { if case .password = kind { return true }; return false }
}

struct TokensView: View {
    @State private var label = ""
    @State private var host = ""
    @State private var plain = ""
    private let ui = Ui.shared, repo = Repo.shared

    var body: some View {
        Page(t("Update-Tokens"), load: { try await repo.call { try await $0.get("me/tokens") }.data.list }) { list in
            Section {
                TextField("\(t("Bezeichnung")) (\(t("z.B. Fritz!Box")))", text: $label)
                Choice(t("Gilt für"), host, [("", t("alle Hosts"))] + repo.hosts.filter { $0.ownerId == repo.userId }.map { ($0.host, $0.name) }) { host = $0 }
                LimeButton(t("Token erzeugen"), "key") {
                    let body: JSON = ["label": JSON(String(label.prefix(50))), "host": JSON(host)]
                    ui.send({ try await $0.post("me/tokens", body) }) { plain = $0.data["token"].str; label = "" }
                }
                .disabled(ui.busy)
                if !plain.isEmpty { InfoRow(t("Neuer Token (wird nur jetzt angezeigt)"), plain, copy: true, mono: true) }
            } header: { Text(t("Neuer Token")) } footer: { Text(t("Ein Token ersetzt im Router das Kennwort. Er kann nur Adressen aktualisieren und lässt sich jederzeit einzeln löschen.")) }
            ForEach(list, id: \.["id"].int) { x in
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x["label"].str.isEmpty ? t("ohne Bezeichnung") : x["label"].str).fontWeight(.semibold)
                        Muted("\(x["begins"].str)… · \(x["host"].exists ? x["host"]["host"].str : t("alle Hosts"))")
                        Muted(t("Zuletzt benutzt: %s", Fmt.date(Fmt.parse(x["last_used"].str))))
                    }
                    Button(role: .destructive) {
                        ui.question = Question(title: t("Token löschen?"), text: t("Geräte, die ihn verwenden, können danach nicht mehr aktualisieren."), button: t("Löschen"), danger: true) { _ in
                            try await repo.call { try await $0.delete("me/tokens/\(x["id"].str)") }.message
                        }
                    } label: { Label(t("Löschen"), systemImage: "trash").foregroundStyle(.red) }
                }
            }
        }
    }
}

struct AppsView: View {
    private let ui = Ui.shared
    var body: some View {
        Page(t("Verbundene Apps"), load: { try await Repo.shared.call { try await $0.get("me/apps") }.data.list }) { list in
            ForEach(list, id: \.["id"].int) { a in
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Text(a["device"].str).fontWeight(.semibold); if a["current"].bool { Pill(t("Dieses Gerät")) } }
                        Muted((a["platform"].str == "ios" ? "iPhone/iPad" : "Android") + (a["push"].bool ? " · Push" : ""))
                        Muted(t("Verbunden: %s", Fmt.date(Fmt.parse(a["connected"].str))))
                        Muted(t("Zuletzt benutzt: %s", Fmt.date(Fmt.parse(a["last_used"].str))))
                    }
                    if !a["current"].bool { Button(role: .destructive) { ui.send { try await $0.delete("me/apps/\(a["id"].str)") } } label: { Text(t("Gerät abmelden")).foregroundStyle(.red) } }
                }
            }
        }
    }
}

struct TwoFactorView: View {
    @State private var setup = ""
    @State private var secret = ""
    @State private var uri = ""
    @State private var code = ""
    @State private var codes: [String] = []
    private let ui = Ui.shared, repo = Repo.shared

    private func keep(_ a: Answer) { codes = a.data["recovery_codes"].list.map(\.str); setup = ""; secret = ""; code = "" }

    var body: some View {
        Page(t("Zwei-Faktor-Anmeldung"), load: { try await repo.call { try await $0.get("me/2fa") }.data }) { s in
            let method = s["method"].str
            if !codes.isEmpty {
                Section(t("Wiederherstellungscodes")) {
                    Notice(t("Bewahre diese Codes sicher auf. Sie werden nur jetzt angezeigt; jeder ersetzt einmal den zweiten Faktor."), "info.circle", .accentColor)
                    Text(codes.joined(separator: "\n")).font(.body.monospaced()).textSelection(.enabled)
                    ShareLink(t("Teilen"), item: codes.joined(separator: "\n"))
                }
            }
            Section {
                if !method.isEmpty {
                    Text(method == "totp" ? t("Aktiv: Authenticator-App") : t("Aktiv: Code per E-Mail")).fontWeight(.semibold)
                    Button(t("Neue Wiederherstellungscodes")) {
                        ui.question = Question(title: t("Neue Codes erzeugen?"), text: t("Die bisherigen Codes gelten danach nicht mehr."), button: t("Erzeugen"), password: true) { pw in
                            keep(try await repo.call { try await $0.post("me/2fa/recovery-codes", ["current_password": JSON(pw)]) }); return ""
                        }
                    }
                    Button(t("Ausschalten"), role: .destructive) {
                        ui.question = Question(title: t("Zwei-Faktor-Anmeldung ausschalten?"), button: t("Ausschalten"), danger: true, password: true) { pw in
                            let a = try await repo.call { try await $0.delete("me/2fa", ["current_password": JSON(pw)]) }
                            codes = []
                            return a.message
                        }
                    }
                } else if setup.isEmpty {
                    Button(t("Mit Authenticator-App einrichten")) { ui.send({ try await $0.post("me/2fa/totp") }) { secret = $0.data["secret"].str; uri = $0.data["otpauth_uri"].str; setup = "totp" } }
                    Button(t("Mit Code per E-Mail einrichten")) { ui.send({ try await $0.post("me/2fa/mail") }) { _ in setup = "mail" } }
                } else {
                    if setup == "totp" {
                        Text(t("1. Öffne den Schlüssel in deiner Authenticator-App oder trage ihn dort ein:"))
                        InfoRow(t("Schlüssel"), secret, copy: true, mono: true)
                        Button(t("In Authenticator-App öffnen")) {
                            guard let u = URL(string: uri) else { return }
                            UIApplication.shared.open(u) { if !$0 { ui.say(t("Keine Authenticator-App gefunden.")) } }
                        }
                        Text(t("2. Gib zur Bestätigung den angezeigten Code ein:"))
                    } else { Text(t("Gib zur Bestätigung den Code aus der E-Mail ein:")) }
                    Field(t("6-stelliger Code"), $code, keyboard: .numberPad).textContentType(.oneTimeCode)
                    LimeButton(t("Aktivieren")) {
                        let (how, c) = (setup, code)
                        ui.send({ try await $0.post("me/2fa/\(how)/confirm", ["code": JSON(c)]) }) { keep($0) }
                    }
                    .disabled(code.count != 6 || ui.busy)
                    Button(t("Abbrechen")) { setup = "" }
                }
            } footer: { Text(t("Schützt die Anmeldung auf der Webseite und in den Apps mit einem zweiten Faktor. Die Update-Adressen deiner Router funktionieren unverändert weiter.")) }
        }
    }
}

struct SettingsView: View {
    @State private var repo = Repo.shared
    @State private var lock = AppLock.shared
    @AppStorage("theme") private var theme = "auto"
    private let ui = Ui.shared

    private func openSystem() { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
    private func type(_ name: String, _ want: Bool) {
        let types = repo.info["push"]["types"].list.map(\.str).filter { $0 != name } + (want ? [name] : [])
        ui.send { try await $0.put("app/push", ["types": .array(types.map { JSON($0) })]) }
    }

    var body: some View {
        let push = repo.info["push"], types = push["types"].list.map(\.str)
        Form {
            Section(t("Push-Mitteilungen")) {
                Switcher(t("Push auf diesem Gerät"), push["active"].bool) { want in
                    if want { Task { if !(await Push.on()) { openSystem() } } } else {
                        Push.off = true
                        repo.pushSent = ""
                        UIApplication.shared.unregisterForRemoteNotifications()
                        ui.send { try await $0.delete("app/push") }
                    }
                }
                if push["active"].bool {
                    Switcher(t("Host ohne Update"), types.contains("monitor"), text: t("Nur für Hosts, bei denen die Überwachung eingeschaltet ist.")) { type("monitor", $0) }
                    Switcher(t("Antworten vom Support"), types.contains("ticket")) { type("ticket", $0) }
                    Switcher(t("Neue IP-Adressen"), types.contains("ip")) { type("ip", $0) }
                    Button { ui.send { try await $0.post("app/push/test") } } label: { Label(t("Testmitteilung schicken"), systemImage: "bell") }
                }
            }
            Section(t("App-Sperre")) {
                Switcher(t("App sperren"), lock.enabled, text: t("Beim Öffnen Face ID, Touch ID oder den Code verlangen. Das Widget zeigt dann keine Hosts.")) { want in Task { await lock.set(want) } }
            }
            Section(t("Darstellung")) {
                Choice(t("Farbschema"), theme, [("auto", t("automatisch")), ("light", t("hell")), ("dark", t("dunkel"))]) { theme = $0 }
                Button { openSystem() } label: { HStack { Text(t("Sprache der App")).foregroundStyle(Color.primary); Spacer(); Muted(L10n.names.first { $0.code == L10n.lang }?.name ?? "") } }
            }
        }
        .navigationTitle(t("Einstellungen der App"))
    }
}

struct AboutView: View {
    var body: some View {
        Form {
            Section("dns-ip.net") { InfoRow(t("Version"), AppInfo.version) }
            Section {
                Link(t("Datenschutz"), destination: URL(string: "https://www.stoltz-it.de/datenschutz")!)
                Link(t("Impressum"), destination: URL(string: "https://www.stoltz-it.de/impressum")!)
            } footer: { Text(t("Die App verbindet sich nur mit www.dns-ip.net; Push-Mitteilungen stellt Apple zu. Es gibt keine Werbung und keine Nutzungsstatistik.")) }
        }
        .navigationTitle(t("Über diese App"))
    }
}
