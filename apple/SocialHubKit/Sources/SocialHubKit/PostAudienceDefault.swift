/// The audience a new post starts with: the last choice, remembered across devices
/// (web PostComposer.tsx `refreshAudienceDefault`).
public enum PostAudienceDefault {
    /// How many people an audience reaches, from close friends to everyone.
    private static func reach(_ audience: String) -> Int { ["close", "met", "public"].firstIndex(of: audience) ?? 1 }

    /// The audience to show once a remembered choice arrives. It can come late, while a post is
    /// being written for the people shown until then: only the person writing makes that circle
    /// wider, a late answer may only narrow it.
    public static func arriving(_ remembered: String, shown: String, writing: Bool) -> String {
        !writing || reach(remembered) < reach(shown) ? remembered : shown
    }
}
