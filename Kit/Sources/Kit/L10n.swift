import Foundation

/// Texte: Der deutsche Text im Programm ist der Schlüssel, Shared/lang/<Sprache>.json enthält die Übersetzungen
/// (dieselben Einträge wie in der Android-App; Schlüssel und Tonfall wie auf der Webseite).
public enum L10n {
    public static let names: [(code: String, name: String)] = [("de", "Deutsch"), ("en", "English"), ("fr", "Français"), ("nl", "Nederlands"), ("pl", "Polski"),
        ("it", "Italiano"), ("es", "Español"), ("da", "Dansk"), ("sv", "Svenska"), ("cs", "Čeština")]

    public private(set) nonisolated(unsafe) static var lang = "de"
    private nonisolated(unsafe) static var dict: JSON = [:]

    /// Einmal beim Start, bevor etwas angezeigt wird.
    public static func use(_ code: String, _ data: Data?) {
        lang = code
        dict = data.flatMap(JSON.init(data:)) ?? [:]
    }

    public static func load(from bundle: Bundle) {
        let wanted = bundle.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
        let code = names.contains { $0.code == wanted } ? wanted : "en"
        guard code != "de" else { return use("de", nil) }
        use(code, bundle.url(forResource: code, withExtension: "json", subdirectory: "lang").flatMap { try? Data(contentsOf: $0) })
    }

    public static var locale: Locale { Locale(identifier: lang) }

    static func text(_ key: String) -> String { let s = dict[key].str; return s.isEmpty ? key : s }

    static func plural(_ one: String, _ many: String, _ n: Int) -> String {
        let forms = dict[many].list
        guard lang != "de", !forms.isEmpty else { return n == 1 ? one : many }
        return forms[min(form(lang, n), forms.count - 1)].str
    }

    /// Mehrzahlform nach den Regeln der Sprache (Polnisch und Tschechisch haben drei).
    static func form(_ lang: String, _ n: Int) -> Int {
        switch lang {
        case "pl": return n == 1 ? 0 : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? 1 : 2
        case "cs": return n == 1 ? 0 : (2...4).contains(n) ? 1 : 2
        case "fr": return n <= 1 ? 0 : 1
        default: return n == 1 ? 0 : 1
        }
    }

    /// %s und %d der Reihe nach einsetzen, %% ergibt %.
    static func fill(_ s: String, _ args: [CustomStringConvertible]) -> String {
        guard !args.isEmpty else { return s }
        var out = "", rest = args[...], chars = s.makeIterator()
        while let c = chars.next() {
            guard c == "%", let kind = chars.next() else { out.append(c); continue }
            if kind == "s" || kind == "d" { out += rest.popFirst()?.description ?? "" } else if kind == "%" { out.append("%") } else { out.append(c); out.append(kind) }
        }
        return out
    }
}

public func t(_ key: String, _ args: CustomStringConvertible...) -> String { L10n.fill(L10n.text(key), args) }
public func tn(_ one: String, _ many: String, _ n: Int) -> String { L10n.fill(L10n.plural(one, many, n), [n]) }
