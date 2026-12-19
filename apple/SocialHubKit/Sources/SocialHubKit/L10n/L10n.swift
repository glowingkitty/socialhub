// UI language for the Apple apps (docs/i18n.md). Web counterpart: frontend/src/lib/i18n/index.ts.
//
// Strings live in the String Catalog `Localizable.xcstrings` (generated from the shared catalog in
// frontend/src/lib/i18n/messages by `node frontend/scripts/i18n.mjs build`); typed accessors are in
// `Strings.generated.swift`:  Text(L10n.Chats.emptyTitle), L10n.Posts.count(count: 3).
// Never write UI text as a literal (`Text("Hello")`): `i18n.mjs check` fails on it.
//
// The language is the system's (the device language or the per-app language in iOS Settings, via
// `Bundle.main.preferredLocalizations`) unless the person picked one in Settings → Appearance →
// Language. Only the chosen language's `.lproj` is read. When a key is missing there, the English
// text compiled into the accessor is used, which also makes the kit work on Linux without a bundle.
import Foundation

public enum L10n {
    /// Posted (on the main queue) after the language changed; views rebuild with the new language.
    public static let didChange = Notification.Name("SocialHubLanguageDidChange")
    static let preferenceKey = "SocialHubLanguage"

    /// A format argument.
    public enum Arg {
        case string(String)
        case int(Int)
        var value: CVarArg {
            switch self {
            case .string(let s): s as NSString
            case .int(let n): n
            }
        }
    }

    /// English plural forms (`%1$lld post` / `%1$lld posts`), used when the bundle has no entry.
    public struct Forms: Sendable {
        let zero: String?, one: String?, two: String?, few: String?, many: String?, other: String
        public init(zero: String? = nil, one: String? = nil, two: String? = nil, few: String? = nil, many: String? = nil, other: String) {
            self.zero = zero; self.one = one; self.two = two; self.few = few; self.many = many; self.other = other
        }
        func english(_ count: Int) -> String {
            if count == 0, let zero { return zero }
            if count == 1, let one { return one }
            return other
        }
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var preference: String?
        var loadedPreference = false
        var bundle: Bundle?
        var language: String?
        var defaults: UserDefaults = .standard
        var deviceLocale: Locale?
    }
    private static let state = State()

    // MARK: - Language

    /// The person's choice: a language code, or nil for the system language.
    public static var preference: String? {
        state.lock.lock(); defer { state.lock.unlock() }
        loadPreferenceLocked()
        return state.preference
    }

    /// Where the choice is saved (the app's defaults; tests pass their own suite).
    public static func use(defaults: UserDefaults) {
        state.lock.lock()
        state.defaults = defaults
        state.loadedPreference = false
        state.bundle = nil
        state.language = nil
        state.lock.unlock()
    }

    /// Settings → Language. `nil` follows the system again. Posts `didChange`.
    public static func setPreference(_ code: String?) {
        let valid = code.flatMap { c in languages.contains { $0.code == c } ? c : nil }
        state.lock.lock()
        state.preference = valid
        state.loadedPreference = true
        state.bundle = nil
        state.language = nil
        if let valid { state.defaults.set(valid, forKey: preferenceKey) } else { state.defaults.removeObject(forKey: preferenceKey) }
        state.lock.unlock()
        if Thread.isMainThread { NotificationCenter.default.post(name: didChange, object: nil) }
        else { DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: nil) } }
    }

    /// For an extension that can't read the app's defaults (the notification extension gets the
    /// app's language through the shared keychain): use `code` without saving it.
    public static func override(_ code: String?) {
        state.lock.lock()
        state.preference = code.flatMap { c in languages.contains { $0.code == c } ? c : nil }
        state.loadedPreference = true
        state.bundle = nil
        state.language = nil
        state.lock.unlock()
    }

    /// The system's language among the app's (per-app language in iOS Settings included), else English.
    public static func systemLanguage(preferred: [String] = Bundle.main.preferredLocalizations + Locale.preferredLanguages) -> String {
        let supported = Set(languages.map(\.code))
        for tag in preferred {
            let base = tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
            if supported.contains(base) { return base }
        }
        return "en"
    }

    /// The language in use (`en`, `de`, …).
    public static var language: String {
        state.lock.lock(); defer { state.lock.unlock() }
        if let language = state.language { return language }
        loadPreferenceLocked()
        let language = state.preference ?? systemLanguage()
        state.language = language
        return language
    }

    /// True for a right-to-left UI language.
    public static var isRightToLeft: Bool { rightToLeft.contains(language) }

    /// The locale for formatters: the UI language with the device's region (`de` + `AT`).
    public static var locale: Locale {
        let language = language
        let device = deviceLocale
        if device.language.languageCode?.identifier == language { return device }
        if let region = device.region?.identifier { return Locale(identifier: "\(language)_\(region)") }
        return Locale(identifier: language)
    }

    /// The device's locale: `Locale.current`, unless pinned (tests pin one so date and number text
    /// does not depend on the machine's region).
    static var deviceLocale: Locale {
        state.lock.lock(); defer { state.lock.unlock() }
        return state.deviceLocale ?? Locale.current
    }

    /// Pins the device locale (nil: the machine's again). For tests.
    static func pinDeviceLocale(_ locale: Locale?) {
        state.lock.lock(); defer { state.lock.unlock() }
        state.deviceLocale = locale
    }

    private static func loadPreferenceLocked() {
        guard !state.loadedPreference else { return }
        state.loadedPreference = true
        let saved = state.defaults.string(forKey: preferenceKey)
        state.preference = saved.flatMap { c in languages.contains { $0.code == c } ? c : nil }
    }

    /// The `.lproj` of the language in use (only that language's strings are read).
    static var bundle: Bundle {
        let language = language
        state.lock.lock(); defer { state.lock.unlock() }
        if let bundle = state.bundle { return bundle }
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? Bundle.main
        state.bundle = bundle
        return bundle
    }

    // MARK: - Lookup (used by Strings.generated.swift)

    private static let missing = "\u{1}missing"

    static func lookup(_ key: String) -> String? {
        let value = bundle.localizedString(forKey: key, value: missing, table: nil)
        return value == missing ? nil : value
    }

    public static func string(_ key: String, _ english: String) -> String {
        lookup(key) ?? english
    }

    public static func format(_ key: String, _ english: String, _ args: [Arg]) -> String {
        String(format: lookup(key) ?? english, locale: locale, arguments: args.map(\.value))
    }

    public static func plural(_ key: String, count: Int, english: Forms, _ args: [Arg], countIndex: Int) -> String {
        // A catalog entry with plural variations comes back as a format that picks the form itself.
        if let format = lookup(key) {
            return String(format: format, locale: locale, arguments: args.map(\.value))
        }
        return String(format: english.english(count), locale: Locale(identifier: "en"), arguments: args.map(\.value))
    }
}

// MARK: - Rich text

extension L10n {
    /// A message split at its tags: `"Read the <link>terms</link>."` → [("Read the ", nil), ("terms", "link"), (".", nil)].
    /// SwiftUI views join the pieces (`L10nText.swift`) and style or link the tagged ones.
    public static func segments(_ text: String) -> [(text: String, tag: String?)] {
        var out: [(String, String?)] = []
        var rest = Substring(text)
        while let open = rest.range(of: "<") {
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.range(of: ">") else { break }
            let tag = String(afterOpen[..<close.lowerBound])
            guard !tag.isEmpty, !tag.hasPrefix("/"), let end = afterOpen[close.upperBound...].range(of: "</\(tag)>") else { break }
            if open.lowerBound > rest.startIndex { out.append((String(rest[..<open.lowerBound]), nil)) }
            out.append((String(afterOpen[close.upperBound..<end.lowerBound]), tag))
            rest = afterOpen[end.upperBound...]
        }
        if !rest.isEmpty { out.append((String(rest), nil)) }
        return out
    }

    /// The text without its tags.
    public static func plain(_ text: String) -> String { segments(text).map(\.text).joined() }
}
