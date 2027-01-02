// The switch for Home (docs/specs/home.md), off until web and Apple go live together. `-SHHome on` or `off`
// decides for one launch, else what was chosen before. Home exists in the refined design only.
//
// Web counterpart: frontend/src/lib/home/switch.ts
import Foundation

public enum HomeSwitch {
    public static let argument = "-SHHome"
    public static let storageKey = "socialhub-home"
    static let fallback = false

    public static let isOn = choose(arguments: ProcessInfo.processInfo.arguments,
                                    stored: UserDefaults.standard.string(forKey: storageKey), refined: RefinedDesign.isOn)

    public static func choose(arguments: [String], stored: String?, refined: Bool) -> Bool {
        guard refined else { return false }
        if let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1),
           ["on", "off"].contains(arguments[index + 1]) { return arguments[index + 1] == "on" }
        if arguments.contains("-SHUITest") { return fallback }
        return stored.map { $0 == "on" } ?? fallback
    }
}
