import SwiftUI
import Kit

struct HostsView: View {
    @State private var repo = Repo.shared
    @State private var search = ""
    @State private var mine = false

    private var list: [DnsHost] {
        let s = search.trimmingCharacters(in: .whitespaces)
        return DnsHost.sorted(repo.hosts).filter { h in
            (!mine || h.ownerId == repo.userId) && (s.isEmpty || [h.name, h.owner, h.ipv4, h.ipv6].contains { $0.localizedCaseInsensitiveContains(s) })
        }
    }

    var body: some View {
        Page(t("Hosts"), initial: repo.hosts.isEmpty ? nil : repo.hosts, load: { try await repo.loadHosts() }) { all in
            if all.isEmpty { Empty(icon: "server.rack", title: t("Noch keine Hosts"), text: t("Lege deinen ersten Host an und richte danach deinen Router ein.")) } else {
                let late = all.contains { $0.health() == .late }
                Section { Notice(DnsHost.summary(all), late ? "exclamationmark.triangle" : "checkmark.circle", late ? .red : .accentColor) }
                if repo.manager && all.contains(where: { $0.ownerId != repo.userId }) { Section { Switcher(t("Nur meine Hosts"), mine) { mine = $0 } } }
                Section {
                    ForEach(list) { h in
                        NavigationLink(value: Screen.host(h.id)) {
                            HStack(spacing: 12) {
                                Dot(health: h.health())
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(h.name).fontWeight(.semibold)
                                    Text(h.line()).font(.subheadline).foregroundStyle(h.health() == .late ? Color.red : .secondary)
                                    if h.ownerId != repo.userId { Muted(h.owner) }
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
        }
        .modifier(SearchIf(repo.hosts.count > 6, $search))
        .toolbar { Button { Ui.shared.open(.hostNew) } label: { Label(t("Neuer Host"), systemImage: "plus") } }
    }
}

/// Suchfeld nur, wenn es sich lohnt
struct SearchIf: ViewModifier {
    let on: Bool
    @Binding var text: String
    init(_ on: Bool, _ text: Binding<String>) { self.on = on; _text = text }
    func body(content: Content) -> some View { if on { content.searchable(text: $text, prompt: t("Suchen")) } else { content } }
}

struct HostNewView: View {
    @State private var name = ""
    @State private var domain = ""
    @State private var owner = ""
    private let ui = Ui.shared, repo = Repo.shared

    var body: some View {
        Page(t("Neuer Host"), load: { try await repo.call { try await $0.get("domains") }.data.list.map { $0["domain"].str } }) { list in
            let pick = domain.isEmpty ? (list.contains("dns-ip.net") ? "dns-ip.net" : list.first ?? "") : domain
            Section {
                Field(t("Name"), $name, prompt: t("z.B. zuhause"))
                Choice(t("Domain"), pick, list.map { ($0, $0) }) { domain = $0 }
                if !name.isEmpty { Text("\(name).\(pick)").fontWeight(.semibold) }
                if repo.manager { Field(t("Für Benutzer (leer = für dich)"), $owner) }
            } footer: { Text(t("Ein Unterhost, z.B. nas.zuhause, ist möglich, wenn dir der Host zuhause schon gehört.")) }
            Section {
                LimeButton(t("Host anlegen"), "plus") {
                    var body: JSON = ["host": JSON(name.trimmingCharacters(in: .whitespaces)), "domain": JSON(pick)]
                    if !owner.isEmpty { body["owner"] = JSON(owner) }
                    ui.send({ [body] in try await $0.post("hosts", body) }) { ui.replace(.host($0.data["id"].int ?? 0)) }
                }
                .disabled(name.isEmpty || ui.busy).listRowInsets(.init()).listRowBackground(Color.clear)
            }
        }
    }
}

struct HostView: View {
    let id: Int
    @State private var repo = Repo.shared
    @State private var phone = PhoneIp.shared
    @State private var edit: String?
    @State private var text = ""
    @State private var derive = false
    @State private var token = ""
    private let ui = Ui.shared

    private func patch(_ body: JSON, _ done: @escaping () -> Void = {}) { ui.send({ [id] in try await $0.patch("hosts/\(id)", body) }) { _ in done() } }

    var body: some View {
        let known = repo.hosts.first { $0.id == id }
        Page(known?.name ?? t("Host"), initial: known, load: { [id] in DnsHost(try await repo.call { try await $0.get("hosts/\(id)") }.data) }) { h in
            Section {
                HStack(spacing: 10) { Dot(health: h.health()); Text(state(h)).fontWeight(.semibold) }
                InfoRow(t("Hostname"), h.name, copy: true)
                if h.ownerId != repo.userId { InfoRow(t("Benutzer"), h.owner) }
                InfoRow(t("Letztes Update"), Fmt.date(h.lastUpdate))
                if h.failed > 0 { Notice(tn("In den letzten 7 Tagen ist %d Update an einem falschen Kennwort gescheitert.", "In den letzten 7 Tagen sind %d Updates an einem falschen Kennwort gescheitert.", h.failed)) }
            } footer: { if h.paused { Text(t("Die DNS-Einträge sind entfernt. Updates werden weiter angenommen und nach dem Fortsetzen veröffentlicht.")) } }
            addresses(h)
            Section {
                LimeButton(t("Adresse jetzt melden"), "iphone.radiowaves.left.and.right") { ui.run { try await phone.report(id) } }.disabled(ui.busy)
                if phone.hosts["\(id)"] != nil { Button(t("Nicht mehr melden")) { ui.run { await phone.disable("\(id)"); return "" } } }
            } header: { Text(t("Dieses Gerät")) } footer: {
                Text([t("Setzt die Adresse dieses Geräts als IP des Hosts, z.B. wenn es als Hotspot dient."), phone.at(id).map { t("Zuletzt gemeldet: %s", Fmt.date($0)) } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
            }
            Section {
                Switcher(t("E-Mail bei neuer Adresse"), h.mail) { patch(["notify_mail": JSON($0)]) }
                Switcher(t("XMPP bei neuer Adresse"), h.xmpp) { patch(["notify_xmpp": JSON($0)]) }
                Choice(t("Warnen, wenn kein Update kommt"), h.monitorHours, [(0, t("aus")), (24, t("nach 24 Stunden")), (168, t("nach 7 Tagen")), (720, t("nach 30 Tagen"))]) { patch(["monitor_hours": JSON($0)]) }
            } header: { Text(t("Benachrichtigungen und Überwachung")) } footer: { Text(t("Push-Mitteilungen stellst du unter Konto › Einstellungen der App ein.")) }
            Section {
                if token.isEmpty {
                    Button { ui.send({ [id] in try await $0.post("hosts/\(id)/tokens") }) { token = $0.data["token"].str } } label: { Label(t("Token erzeugen"), systemImage: "key") }
                } else {
                    Notice(t("Token und Adresse werden nur jetzt angezeigt. Kopiere sie, bevor du diese Seite verlässt."), "info.circle", .accentColor)
                    InfoRow(t("Token"), token, copy: true, mono: true)
                    InfoRow(t("Update-Adresse"), "\(Api.server)/nic/tokenupdate?token=\(token)&detect=1", copy: true, mono: true)
                    InfoRow(t("Update-Adresse für die Fritz!Box"), "www.dns-ip.net/nic/tokenupdate?token=\(token)&ip=<ipaddr>&ip6=<ip6addr>&ip6prefix=<ip6lanprefix>", copy: true, mono: true)
                }
            } header: { Text(t("Router oder Gerät einrichten")) } footer: { Text(t("Mit einem eigenen Token aktualisiert das Gerät nur diesen Host und braucht dein Kennwort nicht.")) }
            Section(t("Weitere Einstellungen")) {
                if !h.isSub { Switcher(t("Wildcard"), h.wildcard, text: t("Alle Namen unterhalb des Hosts zeigen auf dieselbe Adresse.")) { patch(["wildcard": JSON($0)]) } }
                Go(t("Verlauf"), "clock.arrow.circlepath", .history(id, h.name))
                if h.paused { Button { patch(["paused": false]) } label: { Label(t("Fortsetzen"), systemImage: "play") } } else {
                    Button { ui.question = Question(title: t("Host pausieren?"), text: t("%s ist dann nicht mehr erreichbar, bis du den Host fortsetzt.", h.name), button: t("Pausieren")) { [id] _ in
                        try await repo.call { try await $0.patch("hosts/\(id)", ["paused": true]) }.message } } label: { Label(t("Pausieren"), systemImage: "pause") }
                }
                Button(role: .destructive) { ui.question = Question(title: t("Host löschen?"), text: t("%s und alle Unterhosts werden samt DNS-Einträgen gelöscht.", h.name), button: t("Löschen"), danger: true) { [id] _ in
                    await phone.disable("\(id)")
                    let a = try await repo.call { try await $0.delete("hosts/\(id)") }
                    ui.back()
                    return a.message } } label: { Label(t("Löschen"), systemImage: "trash").foregroundStyle(.red) }
            }
        }
        .alert(edit == "ipv6" ? t("IPv6-Adresse") : t("IPv4-Adresse"), isPresented: Binding(get: { edit != nil }, set: { if !$0 { edit = nil } }), presenting: edit) { f in
            TextField(t("Adresse"), text: $text).keyboardType(.asciiCapable).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(t("Speichern")) { patch(.object([f: JSON(text.trimmingCharacters(in: .whitespaces))])) }
            Button(t("Abbrechen"), role: .cancel) {}
        } message: { _ in Text(t("Leer lassen, um den DNS-Eintrag zu entfernen. Das nächste Update des Routers überschreibt die Adresse.")) }
        .sheet(isPresented: $derive) { if let known { DeriveView(host: known, parents: parents(known)) } }
    }

    private func state(_ h: DnsHost) -> String {
        switch h.health() {
        case .ok: return t("In Ordnung")
        case .late: return h.line()
        case .none: return t("Noch keine Adresse")
        case .paused: return t("Pausiert")
        }
    }

    private func parents(_ h: DnsHost) -> [DnsHost] { repo.hosts.filter { $0.id != h.id && $0.ownerId == h.ownerId && $0.derive == nil } }

    @ViewBuilder private func addresses(_ h: DnsHost) -> some View {
        Section(t("Adressen")) {
            row("IPv4", h.ipv4, "ipv4")
            if let d = h.derive {
                InfoRow("IPv6", h.ipv6.isEmpty ? t("keine") : h.ipv6, copy: !h.ipv6.isEmpty, mono: true)
                Muted(t("Wird aus dem Präfix von %s und der Interface-ID %s gebildet.", d["from_host"].str, d["interface_id"].str))
                Button(t("Ableitung entfernen")) { patch(["ipv6_derive": nil]) }
            } else {
                row("IPv6", h.ipv6, "ipv6")
                if !parents(h).isEmpty { Button(t("IPv6 aus dem Präfix eines anderen Hosts ableiten")) { derive = true } }
            }
            if !h.prefix.isEmpty { InfoRow(t("Gemeldetes IPv6-Präfix"), h.prefix, mono: true) }
        }
    }

    private func row(_ label: String, _ value: String, _ field: String) -> some View {
        HStack(spacing: 14) {
            InfoRow(label, value.isEmpty ? t("keine") : value, copy: !value.isEmpty, mono: !value.isEmpty)
            Button { text = value; edit = field } label: { Image(systemName: "pencil") }.buttonStyle(.borderless).accessibilityLabel("\(label): \(t("Ändern"))")
        }
    }
}

private struct DeriveView: View {
    let host: DnsHost, parents: [DnsHost]
    @Environment(\.dismiss) private var dismiss
    @State private var from = 0
    @State private var iid = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Choice(t("Präfix von"), from == 0 ? parents.first?.id ?? 0 : from, parents.map { ($0.id, $0.name) }) { from = $0 }
                    Field(t("Interface-ID"), $iid, prompt: "::1234:5678:9abc:def0")
                } footer: { Text(t("Meldet der Router ein IPv6-Präfix, erhält dieser Host automatisch das Präfix und seine feste Interface-ID.")) }
            }
            .navigationTitle(t("IPv6 ableiten")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Speichern")) {
                        let (id, parent, value) = (host.id, from == 0 ? parents.first?.id ?? 0 : from, iid.trimmingCharacters(in: .whitespaces))
                        dismiss()
                        Ui.shared.send { try await $0.patch("hosts/\(id)", ["ipv6_derive": ["from": JSON("\(parent)"), "interface_id": JSON(value)]]) }
                    }
                    .disabled(iid.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct HistoryView: View {
    let id: Int, name: String
    var body: some View {
        Page(t("Verlauf"), load: { [id] in try await Repo.shared.call { try await $0.get("hosts/\(id)/history") }.data.list }) { list in
            if list.isEmpty { Empty(icon: "clock.arrow.circlepath", title: t("Noch keine Einträge"), text: t("Hier erscheinen die Updates deines Routers.")) } else {
                Section {
                    ForEach(Array(list.enumerated()), id: \.offset) { _, e in
                        let r = Fmt.result(e["result"].str)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(r.text).fontWeight(.semibold).foregroundStyle(r.ok ? Color.primary : .red); Spacer(); Text(Fmt.date(Fmt.parse(e["time"].str))).font(.caption).foregroundStyle(.secondary) }
                            ForEach([e["ipv4"].str, e["ipv6"].str, e["prefix"].str].filter { !$0.isEmpty }, id: \.self) { Text($0).font(.callout.monospaced()) }
                            Muted(t("Absender: %s", [e["remote_ip"].str, e["user_agent"].str].filter { !$0.isEmpty }.joined(separator: " · ")))
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: { Text(name).textCase(nil) } footer: { Text(t("IP-Adressen werden nach 7 Tagen gekürzt, Einträge nach 90 Tagen gelöscht.")) }
            }
        }
    }
}
