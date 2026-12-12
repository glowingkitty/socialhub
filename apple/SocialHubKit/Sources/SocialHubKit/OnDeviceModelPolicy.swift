/// Delivery policy for app-managed on-device model assets. Sizes refer to the full download.
public enum OnDeviceModelPolicy {
    public static let automaticLimit = 30_000_000

    public static func downloadsAutomatically(bytes: Int) -> Bool {
        (1...automaticLimit).contains(bytes)
    }
}
