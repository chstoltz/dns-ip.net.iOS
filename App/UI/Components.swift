import SwiftUI
import VisionKit
import Kit

extension Color {
    /// Grün der Marke (Knöpfe, mit dunkler Schrift)
    static let lime = Color(red: 0xA5 / 255, green: 0xD6 / 255, blue: 0x01 / 255)
    static let onLime = Color(red: 0x1B / 255, green: 0x26 / 255, blue: 0)
}

extension Health {
    var color: Color { self == .ok ? .accentColor : self == .late ? .red : .gray }
}

struct Muted: View {
    private let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(Color.secondary) }
}

struct Dot: View {
    let health: Health
    var body: some View { Circle().fill(health.color).frame(width: 11, height: 11).accessibilityHidden(true) }
}

struct Pill: View {
    let text: String, color: Color
    init(_ text: String, _ color: Color = .accentColor) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(color).padding(.horizontal, 9).padding(.vertical, 3).background(color.opacity(0.15), in: .capsule)
    }
}

struct Notice: View {
    let text: String, icon: String, color: Color
    init(_ text: String, _ icon: String = "exclamationmark.triangle", _ color: Color = .red) { self.text = text; self.icon = icon; self.color = color }
    var body: some View {
        Label { Text(text).font(.subheadline) } icon: { Image(systemName: icon).foregroundStyle(color) }.listRowBackground(color.opacity(0.13))
    }
}

/// Hauptknopf im Grün der Marke
struct LimeButton: View {
    let title: String, icon: String?, action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, _ icon: String? = nil, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack { if let icon { Image(systemName: icon) }; Text(title) }
                .font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                .foregroundStyle(enabled ? Color.onLime : .secondary)
                .background(enabled ? Color.lime : Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

/// Zeile „Bezeichnung, Wert“ mit Kopieren und Teilen
struct InfoRow: View {
    let label: String, value: String
    var copy = false, mono = false
    init(_ label: String, _ value: String, copy: Bool = false, mono: Bool = false) { self.label = label; self.value = value; self.copy = copy; self.mono = mono }
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value).font(mono ? .callout.monospaced() : .body).textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if copy {
                Button { UIPasteboard.general.string = value; Ui.shared.say(t("Kopiert")) } label: { Image(systemName: "doc.on.doc") }.accessibilityLabel(t("Kopieren"))
                ShareLink(item: value) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel(t("Teilen"))
            }
        }
        .buttonStyle(.borderless)
    }
}

struct Go: View {
    let title: String, icon: String?, text: String, badge: String, screen: Screen
    init(_ title: String, _ icon: String? = nil, text: String = "", badge: String = "", _ screen: Screen) { self.title = title; self.icon = icon; self.text = text; self.badge = badge; self.screen = screen }
    var body: some View {
        NavigationLink(value: screen) {
            HStack {
                if let icon { Image(systemName: icon).foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 2) { Text(title); if !text.isEmpty { Muted(text) } }
                if !badge.isEmpty { Spacer(); Pill(badge) }
            }
        }
    }
}

struct Switcher: View {
    let title: String, text: String, on: Bool, change: (Bool) -> Void
    init(_ title: String, _ on: Bool, text: String = "", _ change: @escaping (Bool) -> Void) { self.title = title; self.on = on; self.text = text; self.change = change }
    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: change)) { VStack(alignment: .leading, spacing: 2) { Text(title); if !text.isEmpty { Muted(text) } } }.tint(.accentColor)
    }
}

/// Auswahl aus wenigen Werten
struct Choice<V: Hashable>: View {
    let title: String, value: V, options: [(V, String)], change: (V) -> Void
    init(_ title: String, _ value: V, _ options: [(V, String)], _ change: @escaping (V) -> Void) { self.title = title; self.value = value; self.options = options; self.change = change }
    var body: some View {
        Picker(title, selection: Binding(get: { value }, set: { if $0 != value { change($0) } })) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
    }
}

struct Field: View {
    let title: String, prompt: String, password: Bool, keyboard: UIKeyboardType
    @Binding var text: String
    init(_ title: String, _ text: Binding<String>, prompt: String = "", password: Bool = false, keyboard: UIKeyboardType = .asciiCapable) {
        self.title = title; _text = text; self.prompt = prompt; self.password = password; self.keyboard = keyboard
    }
    var body: some View {
        Group {
            if password { SecureField(title, text: $text) } else { TextField(prompt.isEmpty ? title : "\(title) (\(prompt))", text: $text).keyboardType(keyboard) }
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .accessibilityLabel(title)
    }
}

/// Seite mit Laden, Ziehen zum Aktualisieren und Fehleranzeige. Lädt nach jeder Änderung neu.
struct Page<T, C: View>: View {
    let title: String, initial: T?, key: String, load: () async throws -> T
    @ViewBuilder let content: (T) -> C
    @State private var value: T?
    @State private var error = ""
    private let ui = Ui.shared

    init(_ title: String, initial: T? = nil, key: String = "", load: @escaping () async throws -> T, @ViewBuilder content: @escaping (T) -> C) {
        self.title = title; self.initial = initial; self.key = key; self.load = load; self.content = content
    }

    private func fetch() async {
        do { value = try await load(); error = "" } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    var body: some View {
        List {
            if !error.isEmpty { Notice(error, "wifi.exclamationmark") }
            if let v = value ?? initial { content(v) } else if error.isEmpty { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
        }
        .navigationTitle(title)
        .refreshable { await fetch() }
        .task(id: "\(ui.stamp)-\(key)") { await fetch() }
    }
}

struct Empty: View {
    let icon: String, title: String, text: String
    var body: some View { ContentUnavailableView(title, systemImage: icon, description: Text(text)).listRowBackground(Color.clear) }
}

/// Kurze Meldung am unteren Rand
struct Toast: ViewModifier {
    private let ui = Ui.shared
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if !ui.toast.isEmpty {
                Text(ui.toast).font(.subheadline).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color(white: 0.16), in: .rect(cornerRadius: 14)).padding(.horizontal, 20).padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity)).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: ui.toast)
    }
}

/// Rückfragen, auch mit Kennwort
struct Questions: ViewModifier {
    @State private var password = ""
    private let ui = Ui.shared
    func body(content: Content) -> some View {
        content.alert(ui.question?.title ?? "", isPresented: Binding(get: { ui.question != nil }, set: { if !$0 { ui.question = nil } }), presenting: ui.question) { q in
            if q.password { SecureField(t("Aktuelles Kennwort"), text: $password) }
            Button(q.button, role: q.danger ? .destructive : nil) { let p = password; password = ""; ui.run { try await q.ok(p) } }
            Button(t("Abbrechen"), role: .cancel) { password = "" }
        } message: { q in if !q.text.isEmpty { Text(q.text) } }
    }
}

struct Scanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    @MainActor static var available: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], recognizesMultipleItems: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let found: (String) -> Void
        private var done = false
        init(_ found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let b) in items {
                guard !done, let text = b.payloadStringValue else { continue }
                done = true
                scanner.stopScanning()
                found(text)
            }
        }
    }
}
