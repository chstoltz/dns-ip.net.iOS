import SwiftUI
import UserNotifications
import Kit

@main
struct DnsIpApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var repo = Repo.shared
    @State private var ui = Ui.shared
    @State private var lock = AppLock.shared
    @AppStorage("theme") private var theme = "auto"

    init() {
        L10n.load(from: .main)
        Api.agent = "dnsip-ios/\(AppInfo.version)"
        #if DEBUG
        Demo.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if !repo.signedIn { LoginView() } else if lock.locked { LockView() } else { MainView() }
            }
            .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
            // Mit App-Sperre auch keine Vorschau im App-Umschalter
            .overlay { if phase != .active && lock.enabled && repo.signedIn { Color(.systemBackground).ignoresSafeArea() } }
            .onOpenURL { ui.follow($0.absoluteString) }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { if let u = $0.webpageURL { ui.follow(u.absoluteString) } }
        }
        .onChange(of: phase) { _, now in
            switch now {
            case .background: lock.background()
            case .active: lock.foreground(); if repo.signedIn { ui.changed() }
            default: break
            }
        }
    }
}

enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "FullVersion") as? String ?? ""
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in await Push.registered(hex) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in Ui.shared.say(error.localizedDescription) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { Ui.shared.changed() }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let url = response.notification.request.content.userInfo["url"] as? String ?? ""
        await MainActor.run { Ui.shared.follow(url) }
    }
}

/// Eine Stunde alte Anmeldung am Push-Dienst wird bei jedem Start erneuert; Apple vergibt die Kennung.
@MainActor
enum Push {
    static var off: Bool {
        get { UserDefaults.standard.bool(forKey: "pushOff") }
        set { UserDefaults.standard.set(newValue, forKey: "pushOff") }
    }

    /// @return false, wenn die Mitteilungen in den Einstellungen des Geräts ausgeschaltet sind
    static func on() async -> Bool {
        guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) == true else { return false }
        off = false
        UIApplication.shared.registerForRemoteNotifications()
        return true
    }

    /// Die Kennung kann sich ändern: bei jedem Start neu holen, solange Push nicht ausgeschaltet ist.
    static func ensure() async {
        guard !off, await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    static func registered(_ hex: String) async {
        let repo = Repo.shared
        guard repo.signedIn, !off, hex != repo.pushSent || !repo.info["push"]["active"].bool else { return }
        do {
            _ = try await repo.call { try await $0.put("app/push", ["endpoint": JSON(hex)]) }
            repo.pushSent = hex
            await repo.refresh()
        } catch let e as ApiError { Ui.shared.say(e.message) } catch {}
    }
}
