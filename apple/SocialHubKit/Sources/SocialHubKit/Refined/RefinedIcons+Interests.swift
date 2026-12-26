// Web counterpart: frontend/src/lib/interest-icons.ts (`interestIcon`).
extension RefinedIcons {
    /// The icon in front of an interest: its own, else its category's, else a tag.
    public static func interestIcon(key: String, category: String?) -> LucideIcon {
        interest[key] ?? category.flatMap { interestCategory[$0] } ?? .tag
    }
}
