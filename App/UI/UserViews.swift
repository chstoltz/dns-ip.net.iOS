import SwiftUI
import Kit

/// Rechte zur Auswahl; die Texte erst beim Anzeigen, wenn die Sprache feststeht
@MainActor private var levels: [(Int, String)] { [(1, t("Benutzer")), (5, t("Unteradmin")), (9, t("Admin"))] }

func twofaName(_ s: String) -> String { s == "totp" ? t("Authenticator-App") : s == "mail" ? t("Code per E-Mail") : t("aus") }

struct UsersView: View {
    @State private var search = ""
    @State private var take = false
    @State private var code = ""
    private let ui = Ui.shared, repo = Repo.shared

    var body: some View {
        Page(t("Konten"), load: { try await repo.call { try await $0.get("users") }.data.list }) { all in
            let s = search.trimmingCharacters(in: .whitespaces)
            let list = all.filter { u in s.isEmpty || u["username"].str.localizedCaseInsensitiveContains(s) || u["email"].str.localizedCaseInsensitiveContains(s) }
            if repo.role == "subadmin" { Section { Button { take = true } label: { Label(t("Konto mit Übergabe-Code übernehmen"), systemImage: "arrow.left.arrow.right") } } }
            if list.isEmpty { Empty(icon: "person.2", title: t("Keine Konten"), text: t("Hier stehen die Konten, die du betreust.")) } else {
                Section {
                    ForEach(list, id: \.["id"].int) { u in
                        NavigationLink(value: Screen.user(u["id"].int ?? 0)) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(u["username"].str).fontWeight(.semibold)
                                    if u["role"].str != "user" { Pill(Fmt.role(u["role"].str)) }
                                    if !u["email_confirmed"].bool { Pill(t("unbestätigt"), .red) }
                                }
                                Muted([u["email"].str, tn("%d Host", "%d Hosts", u["hosts"]["count"].int ?? 0), u["manager"]["username"].str].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: t("Suchen"))
        .toolbar { Button { ui.open(.userNew) } label: { Label(t("Neues Konto"), systemImage: "plus") } }
        .alert(t("Konto übernehmen"), isPresented: $take) {
            TextField(t("Übergabe-Code"), text: $code).autocorrectionDisabled()
            Button(t("Speichern")) { let c = code.trimmingCharacters(in: .whitespaces); code = ""; ui.send { try await $0.post("transfers", ["code": JSON(c)]) } }
            Button(t("Abbrechen"), role: .cancel) {}
        }
    }
}

struct UserNewView: View {
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var language = L10n.lang
    @State private var level = 1
    private let ui = Ui.shared

    var body: some View {
        Form {
            Section {
                Field(t("Benutzername"), $name)
                Field(t("E-Mail"), $email, keyboard: .emailAddress)
                Field(t("Kennwort"), $password, password: true).textContentType(.newPassword)
                Choice(t("Sprache"), language, L10n.names.map { ($0.code, $0.name) }) { language = $0 }
                if Repo.shared.role == "admin" { Choice(t("Rechte"), level, levels) { level = $0 } }
            } footer: { Text(t("Mindestens 8 Zeichen, ohne &, ? und =.")) }
            Section {
                LimeButton(t("Konto anlegen"), "plus") {
                    let body: JSON = ["username": JSON(name), "email": JSON(email), "password": JSON(password), "language": JSON(language), "level": JSON(level)]
                    ui.send({ try await $0.post("users", body) }) { _ in ui.back() }
                }
                .disabled(name.isEmpty || email.isEmpty || password.isEmpty || ui.busy).listRowInsets(.init()).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(t("Neues Konto"))
    }
}

struct UserView: View {
    let id: Int
    @State private var edit: String?
    @State private var text = ""
    @State private var code = ""
    @State private var managers: [(Int, String)] = []
    private let ui = Ui.shared, repo = Repo.shared

    private func patch(_ body: JSON) { ui.send { [id] in try await $0.patch("users/\(id)", body) } }

    var body: some View {
        Page(t("Konto"), load: { [id] in try await repo.call { try await $0.get("users/\(id)") }.data }) { u in
            let name = u["username"].str, me = id == repo.userId
            Section {
                InfoRow(t("Benutzername"), name)
                InfoRow(t("E-Mail"), u["email"].str, copy: true)
                if !u["email_confirmed"].bool { Pill(t("E-Mail-Adresse noch nicht bestätigt"), .red) }
                InfoRow(t("Rechte"), Fmt.role(u["role"].str))
                if u["manager"].exists { InfoRow(t("Betreut von"), u["manager"]["username"].str) }
                InfoRow(t("Angelegt"), Fmt.date(Fmt.parse(u["created"].str)))
                InfoRow(t("Letztes Update"), Fmt.date(Fmt.parse(u["last_ip_update"].str)))
                InfoRow(t("Zwei-Faktor-Anmeldung"), twofaName(u["twofa"].str))
            }
            Section {
                ForEach(repo.hosts.filter { $0.ownerId == id }) { Go($0.name, text: $0.line(), .host($0.id)) }
            } header: { Text(t("Hosts")) } footer: {
                let n = u["hosts"]["count"].int ?? 0
                Text(u["hosts"]["limit"].int.map { t("%d von höchstens %d Hosts", n, $0) } ?? t("%d Hosts, ohne Grenze", n))
            }
            if !me { change(u, name) }
            if repo.role == "subadmin" && !me {
                Section(t("An einen anderen Unteradmin übergeben")) {
                    if !code.isEmpty { InfoRow(t("Übergabe-Code (wird nur jetzt angezeigt)"), code, copy: true, mono: true) }
                    if u["transfer_pending_since"].exists { Button(t("Übergabe abbrechen")) { ui.send({ [id] in try await $0.delete("users/\(id)/transfer") }) { _ in code = "" } } }
                    else { Button { ui.send({ [id] in try await $0.post("users/\(id)/transfer") }) { code = $0.data["code"].str } } label: { Label(t("Übergabe-Code erzeugen"), systemImage: "arrow.left.arrow.right") } }
                }
            }
            if !me {
                Section {
                    Button(role: .destructive) {
                        ui.question = Question(title: t("Konto löschen?"), text: t("%s wird samt allen Hosts und DNS-Einträgen gelöscht. Das lässt sich nicht rückgängig machen.", name), button: t("Löschen"), danger: true) { [id] _ in
                            let a = try await repo.call { try await $0.delete("users/\(id)") }
                            ui.back()
                            return a.message
                        }
                    } label: { Label(t("Konto löschen"), systemImage: "trash").foregroundStyle(.red) }
                }
            }
        }
        .task {
            guard repo.role == "admin", let a = try? await repo.call({ try await $0.get("users") }) else { return }
            managers = a.data.list.filter { $0["role"].str == "subadmin" }.map { ($0["id"].int ?? 0, $0["username"].str) }
        }
        .alert(edit == "email" ? t("E-Mail-Adresse") : edit == "password" ? t("Neues Kennwort setzen") : t("Höchstzahl an Hosts"),
               isPresented: Binding(get: { edit != nil }, set: { if !$0 { edit = nil } }), presenting: edit) { f in
            if f == "password" { SecureField(t("Neues Kennwort"), text: $text) } else {
                TextField(f == "email" ? t("E-Mail-Adresse") : t("Höchstzahl an Hosts"), text: $text).keyboardType(f == "email" ? .emailAddress : .numberPad).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Button(t("Speichern")) { patch(.object([f: f == "hosts_max" && text.isEmpty ? .null : JSON(text)])) }
            Button(t("Abbrechen"), role: .cancel) {}
        } message: { f in
            if f == "password" { Text(t("Bestehende Anmeldungen des Kontos werden beendet.")) } else if f == "hosts_max" { Text(t("Leer lassen für den Standardwert.")) }
        }
    }

    @ViewBuilder private func change(_ u: JSON, _ name: String) -> some View {
        Section(t("Ändern")) {
            Button(t("E-Mail-Adresse")) { text = u["email"].str; edit = "email" }
            Button(t("Neues Kennwort setzen")) { text = ""; edit = "password" }
            Button(t("Höchstzahl an Hosts")) { text = u["hosts"]["max"].str; edit = "hosts_max" }
            if repo.role == "admin" {
                Choice(t("Rechte"), u["level"].int ?? 1, levels) { level in
                    ui.question = Question(title: t("Rechte ändern?"), text: t("%s erhält die Rechte: %s", name, Fmt.role(level == 9 ? "admin" : level == 5 ? "subadmin" : "user")), button: t("Ändern"), danger: level == 9) { [id] _ in
                        try await repo.call { try await $0.patch("users/\(id)", ["level": JSON(level)]) }.message
                    }
                }
                if u["role"].str == "user" { Choice(t("Betreut von"), u["manager"]["id"].int ?? 0, [(0, t("niemandem"))] + managers) { patch(["manager": JSON($0)]) } }
            }
            if !u["twofa"].str.isEmpty {
                Button(t("Zwei-Faktor-Anmeldung zurücksetzen")) {
                    ui.question = Question(title: t("Zweiten Faktor zurücksetzen?"), text: t("%s kann sich danach nur mit dem Kennwort anmelden.", name), button: t("Zurücksetzen"), danger: true) { [id] _ in
                        try await repo.call { try await $0.delete("users/\(id)/2fa") }.message
                    }
                }
            }
        }
    }
}
