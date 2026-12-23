import SwiftUI
import Kit

private struct StatusPill: View {
    let ticket: JSON
    var body: some View {
        if ticket["waits_for_me"].bool { Pill(t("Wartet auf dich"), .red) }
        else if ticket["status"].str == "closed" { Pill(t("Geschlossen"), .gray) }
        else { Pill(ticket["status"].str == "answered" ? t("Beantwortet") : t("Offen")) }
    }
}

struct TicketsView: View {
    @State private var closed = false
    private let repo = Repo.shared

    var body: some View {
        Page(t("Support"), key: "\(closed)", load: { [closed] in try await repo.call { try await $0.get(closed ? "tickets?status=closed" : "tickets?status=active") }.data.list }) { list in
            Section { Switcher(t("Geschlossene Tickets zeigen"), closed) { closed = $0 } }
            if list.isEmpty { Empty(icon: "bubble.left.and.bubble.right", title: t("Keine Tickets"), text: t("Bei Fragen oder Problemen schreibst du uns hier.")) } else {
                Section {
                    ForEach(list.filter { $0["waits_for_me"].bool } + list.filter { !$0["waits_for_me"].bool }, id: \.["id"].int) { j in
                        NavigationLink(value: Screen.ticket(j["id"].int ?? 0)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("#\(j["id"].str)  \(j["subject"].str)").fontWeight(.semibold)
                                StatusPill(ticket: j)
                                Muted([j["user"]["id"].int == repo.userId ? "" : j["user"]["username"].str, j["host"].str, Fmt.date(Fmt.parse(j["updated"].str))].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                        }
                    }
                }
            }
        }
        .toolbar { Button { Ui.shared.open(.ticketNew("")) } label: { Label(t("Neues Ticket"), systemImage: "plus") } }
    }
}

struct TicketNewView: View {
    @State var about: String
    @State private var subject = ""
    @State private var text = ""
    private let ui = Ui.shared, repo = Repo.shared

    var body: some View {
        Form {
            Section {
                Choice(t("Worum geht es?"), about, [("", t("Allgemeine Frage")), ("none", t("Technische Frage ohne bestimmten Host"))] + repo.hosts.filter { $0.ownerId == repo.userId }.map { ($0.host, $0.name) }) { about = $0 }
                TextField(t("Betreff"), text: $subject)
                TextField(t("Nachricht"), text: $text, axis: .vertical).lineLimit(6...20)
            } footer: { Text(t("Schreibe keine Kennwörter oder Tokens in das Ticket.")) }
            Section {
                LimeButton(t("Absenden"), "paperplane") {
                    var body: JSON = ["category": about.isEmpty ? "general" : "support", "subject": JSON(String(subject.prefix(120))), "body": JSON(text)]
                    if !about.isEmpty { body["host"] = JSON(about) }
                    ui.send({ [body] in try await $0.post("tickets", body) }) { ui.replace(.ticket($0.data["id"].int ?? 0)) }
                }
                .disabled(subject.isEmpty || text.isEmpty || ui.busy).listRowInsets(.init()).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(t("Neues Ticket"))
    }
}

struct TicketView: View {
    let id: Int
    @State private var text = ""
    @State private var toAdmin = false
    private let ui = Ui.shared, repo = Repo.shared

    var body: some View {
        Page(t("Ticket #%d", id), load: { [id] in try await repo.call { try await $0.get("tickets/\(id)") }.data }) { j in
            let escalated = !["", "none"].contains(j["escalation"].str), role = j["role"].str, closed = j["status"].str == "closed"
            Section {
                Text(j["subject"].str).font(.headline)
                HStack { StatusPill(ticket: j); if escalated { Pill(t("Eskaliert"), .red) } }
                Muted([j["user"]["username"].str, j["host"].str, Fmt.date(Fmt.parse(j["created"].str))].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            Section { ForEach(j["messages"].list, id: \.["id"].int) { bubble($0).listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 4, leading: 0, bottom: 4, trailing: 0)) } }
            Section {
                TextField(closed ? t("Antworten und wieder öffnen") : t("Antwort"), text: $text, axis: .vertical).lineLimit(3...20)
                if role == "handler" && repo.role == "subadmin" { Switcher(t("Intern an den Admin"), toAdmin, text: t("Der Benutzer sieht die Nachricht nicht.")) { toAdmin = $0 } }
                LimeButton(t("Absenden"), "paperplane") {
                    let body: JSON = ["body": JSON(text), "to_admin": JSON(toAdmin)]
                    ui.send({ [id] in try await $0.post("tickets/\(id)/messages", body) }) { _ in text = ""; toAdmin = false }
                }
                .disabled(text.isEmpty || ui.busy)
                if escalated && (role == "admin" || role == "handler") { Button(t("Eskalation abschließen")) { ui.send { [id] in try await $0.delete("tickets/\(id)/escalation") } } }
                if !closed { Button { ui.send { [id] in try await $0.post("tickets/\(id)/close") } } label: { Label(t("Ticket schließen"), systemImage: "checkmark") } }
            } footer: { if role == "admin" { Text(t("Deine Antwort geht intern an den Unteradmin; der Benutzer sieht sie nicht.")) } }
        }
    }

    private func bubble(_ m: JSON) -> some View {
        let mine = m["mine"].bool, inside = m["internal"].bool
        let who = mine ? t("Du") : m["author"].str.isEmpty ? t("Support") : m["author"].str
        return HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 5) {
                Text([who, Fmt.date(Fmt.parse(m["created"].str)), inside ? t("intern") : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                Text(m["body"].str).textSelection(.enabled)
            }
            .padding(12)
            .background(inside ? Color.red.opacity(0.13) : mine ? Color.accentColor.opacity(0.18) : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
            if !mine { Spacer(minLength: 40) }
        }
    }
}
