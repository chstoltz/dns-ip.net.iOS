import SwiftUI
import AVFoundation
import Kit

struct LoginView: View {
    @State private var ui = Ui.shared
    @State private var scan = false
    @State private var busy = false
    @State private var error = ""
    @State private var user = ""
    @State private var password = ""
    @State private var challenge = ""
    @State private var hint = ""
    @State private var code = ""
    @State private var recovery = false

    private func send(_ call: @escaping @Sendable (Api) async throws -> Answer) {
        guard !busy else { return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                let a = try await call(Api(token: nil))
                if !a.data["token"].str.isEmpty {
                    password = ""
                    Repo.shared.signIn(a)
                } else {
                    challenge = a.data["challenge"].str
                    hint = a.message
                    code = ""
                }
            } catch {
                self.error = error.localizedDescription
                if (error as? ApiError)?.code == "signin_expired" { challenge = "" }
            }
        }
    }

    private func pair(_ text: String?) {
        guard let c = pairCode(text) else { error = t("Das ist kein QR-Code zum Anmelden bei dns-ip.net. Du findest ihn auf www.dns-ip.net unter Konto."); return }
        let device = Repo.shared.device
        send { try await $0.post("app/pair", ["code": JSON(c), "device": JSON(device), "platform": "ios"]) }
    }

    private func openScanner() {
        error = ""
        Task {
            let ok = await AVCaptureDevice.requestAccess(for: .video)
            if ok && Scanner.available { scan = true } else {
                error = t("Die Kamera ist nicht verfügbar. Bitte erlaube sie in den Einstellungen des Geräts oder melde dich mit Benutzername und Kennwort an.")
            }
        }
    }

    var body: some View {
        List {
            Section {
                Image("Logo").resizable().scaledToFit().frame(maxWidth: 320, maxHeight: 90).frame(maxWidth: .infinity).accessibilityLabel("dns-ip.net").listRowBackground(Color.clear)
            }
            if !error.isEmpty { Notice(error) } else if !Repo.shared.signedOut.isEmpty && challenge.isEmpty { Notice(Repo.shared.signedOut, "info.circle", .gray) }
            if busy { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            if challenge.isEmpty { signIn } else { second }
        }
        .frame(maxWidth: 620).frame(maxWidth: .infinity).background(Color(.systemGroupedBackground))
        .disabled(busy)
        .sheet(isPresented: $scan) {
            NavigationStack {
                Scanner { scan = false; pair($0) }.ignoresSafeArea()
                    .navigationTitle(t("QR-Code scannen")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(t("Abbrechen")) { scan = false } }
            }
        }
        .task(id: ui.pair) { if let c = ui.pair { ui.pair = nil; pair(c) } }
    }

    @ViewBuilder private var signIn: some View {
        Section(t("Anmelden mit QR-Code")) {
            Muted(t("Öffne www.dns-ip.net auf einem anderen Gerät. Den QR-Code erzeugst du unter Konto im Abschnitt „Apps“."))
            LimeButton(t("QR-Code scannen"), "qrcode.viewfinder") { openScanner() }
            Button { pair(UIPasteboard.general.string) } label: { Label(t("Code einfügen"), systemImage: "doc.on.clipboard") }
        }
        Section(t("Anmelden mit Kennwort")) {
            Field(t("Benutzername"), $user).textContentType(.username)
            Field(t("Kennwort"), $password, password: true).textContentType(.password)
            Button {
                let (u, p, d) = (user.trimmingCharacters(in: .whitespaces), password, Repo.shared.device)
                send { try await $0.post("app/signin", ["username": JSON(u), "password": JSON(p), "device": JSON(d), "platform": "ios"]) }
            } label: { Label(t("Anmelden"), systemImage: "arrow.right.circle").fontWeight(.semibold) }
            .disabled(user.isEmpty || password.isEmpty)
        }
        Section { Link(t("Noch kein Konto? Kostenlos registrieren"), destination: URL(string: "\(Api.server)/signup?lang=\(L10n.lang)")!) }
    }

    @ViewBuilder private var second: some View {
        Section(t("Zwei-Faktor-Anmeldung")) {
            Muted(recovery ? t("Gib einen deiner Wiederherstellungscodes ein. Jeder Code funktioniert nur einmal.") : hint)
            if recovery { Field(t("Wiederherstellungscode"), $code) } else { Field(t("6-stelliger Code"), $code, keyboard: .numberPad).textContentType(.oneTimeCode) }
            LimeButton(t("Bestätigen")) {
                let (ch, c, k) = (challenge, code.trimmingCharacters(in: .whitespaces), recovery ? "recovery_code" : "code")
                send { try await $0.post("app/signin/code", .object(["challenge": JSON(ch), k: JSON(c)])) }
            }
            .disabled(code.count < 6)
            Button(recovery ? t("Code aus App oder E-Mail eingeben") : t("Wiederherstellungscode verwenden")) { recovery.toggle(); code = "" }
            Button(t("Abbrechen")) { challenge = ""; error = ""; recovery = false }
        }
    }
}
