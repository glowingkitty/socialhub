// The switch for the refined design (docs/ui/refined, Marco, 25 Dec 2026). The default since 26 Dec 2026.
// Read once, before the first frame: a running app never changes design. The launch argument
// `-SHLook refined|current` wins and is not remembered; then the choice stored on this device. UI tests
// ignore the stored choice, so a test without the argument always sees the earlier design.
//
// Web counterpart: frontend/src/lib/refined.ts (`REFINED`, `?design=refined|current`)
import Foundation

public enum RefinedDesign {
    public enum Choice: String, Sendable { case refined, current }

    public static let argument = "-SHLook"
    public static let storageKey = "socialhub-design"

    public static let isOn = choose(arguments: ProcessInfo.processInfo.arguments,
                                    stored: UserDefaults.standard.string(forKey: storageKey)) == .refined

    public static func choose(arguments: [String], stored: String?) -> Choice {
        if let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1),
           let asked = Choice(rawValue: arguments[index + 1]) { return asked }
        if arguments.contains("-SHUITest") { return .current }
        return stored.flatMap(Choice.init(rawValue:)) ?? .refined
    }

    /// The stored choice, which counts from the next start of the app.
    public static var stored: Choice {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Choice.init(rawValue:)) ?? .refined
    }

    public static func remember(_ choice: Choice) {
        UserDefaults.standard.set(choice.rawValue, forKey: storageKey)
    }
}
