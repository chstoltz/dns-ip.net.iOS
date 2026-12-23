import SwiftUI
import LocalAuthentication
import Kit

/// App-Sperre: Face ID, Touch ID oder Gerätecode. Eine Minute im Hintergrund bleibt sie offen.
@MainActor @Observable
final class AppLock {
    static let shared = AppLock()
    private(set) var enabled = UserDefaults.standard.bool(forKey: "appLock")
    private(set) var locked = UserDefaults.standard.bool(forKey: "appLock")
    @ObservationIgnored private var hiddenAt: Date?

    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func background() { if !locked { hiddenAt = Date() } }
    func foreground() {
        if enabled, let h = hiddenAt, Date().timeIntervalSince(h) > 60 { locked = true }
        hiddenAt = nil
    }

    static func ask(_ reason: String) async -> Bool { (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false }
    func unlock() async { if await Self.ask(t("App entsperren")) { locked = false } }

    func set(_ on: Bool) async {
        guard Self.available else { return Ui.shared.say(t("Richte zuerst in den Einstellungen des Geräts einen Code ein.")) }
        guard await Self.ask(t("App-Sperre ändern")) else { return }
        store(on)
        Repo.shared.widget()
    }

    func reset() { store(false); locked = false }
    private func store(_ on: Bool) { UserDefaults.standard.set(on, forKey: "appLock"); enabled = on }
}

struct LockView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.system(size: 48)).foregroundStyle(.tint).accessibilityHidden(true)
            Text(t("Die App ist gesperrt")).font(.title2.weight(.semibold))
            Muted(t("Entsperre sie mit Face ID, Touch ID oder dem Code des Geräts.")).multilineTextAlignment(.center)
            LimeButton(t("Entsperren"), "lock.open") { Task { await AppLock.shared.unlock() } }.frame(maxWidth: 280)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .task { await AppLock.shared.unlock() }
    }
}
