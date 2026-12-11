// Settings → Notifications and reminders → "Send test notification"
// (docs/specs/push-notifications.md): the server pushes every Apple device and browser of the
// account (core op `push_test`) and answers each device's result; the list reads the same as on
// the web. Shared vectors: frontend/tests/unit/push-test.vectors.json (PushTestTests).
//
// Web counterpart: frontend/src/lib/push-test.ts (describe, deviceLabel, deviceStatus)
import Foundation

/// One device in the server's answer.
public struct PushTestDevice: Equatable, Sendable {
    public var channel: String
    public var platform: String
    public var thisDevice: Bool
    public var ok: Bool
    public var status: Int?
    public var reason: String?
    public var removed: Bool
    public var failures: Int

    public init(_ json: JSONValue) {
        channel = json["channel"].string ?? ""
        platform = json["platform"].string ?? ""
        thisDevice = json["this_device"].bool ?? false
        ok = json["ok"].bool ?? false
        status = json["status"].int
        reason = json["reason"].string
        removed = json["removed"].bool ?? false
        failures = json["failures"].int ?? 0
    }
}

/// One line of the result list.
public struct PushTestLine: Equatable, Sendable {
    public var label: String
    public var status: String
    public var ok: Bool
    public init(label: String, status: String, ok: Bool) {
        self.label = label
        self.status = status
        self.ok = ok
    }
}

/// What the settings row shows.
public enum PushTestView: Equatable, Sendable {
    case idle
    case sending
    case done(lines: [PushTestLine], note: String?)
    case failed(String)
}

public enum PushTest {
    static func name(_ platform: String) -> String? {
        switch platform {
        case "ios": L10n.Notifications.deviceIos
        case "macos": L10n.Notifications.deviceMac
        case "web": L10n.Notifications.deviceWeb
        default: nil
        }
    }

    /// "This iPhone", "This iPad" or "This Mac" for the device that asked (web: "This browser").
    public static func deviceLabel(_ device: PushTestDevice, here: String) -> String {
        if device.thisDevice { return here }
        return name(device.platform) ?? device.platform
    }

    public static func deviceStatus(_ device: PushTestDevice) -> String {
        if device.ok { return L10n.Notifications.testSent }
        if device.reason == "server_not_configured" { return L10n.Notifications.testNotConfigured }
        if device.removed { return L10n.Notifications.testRemoved }
        let why = device.reason ?? (device.status.map { L10n.Notifications.testErrorStatus(status: "\($0)") } ?? L10n.Notifications.testNoAnswer)
        return device.failures > 1 ? L10n.Notifications.testNotSentStreak(count: device.failures, reason: why)
            : L10n.Notifications.testNotSent(reason: why)
    }

    /// The list for a server answer, and a note when there is nothing to list or the server
    /// can't reach Apple devices.
    public static func describe(_ result: JSONValue, here: String) -> (lines: [PushTestLine], note: String?) {
        let devices = (result["devices"].array ?? []).map(PushTestDevice.init)
        let lines = devices.map { PushTestLine(label: deviceLabel($0, here: here), status: deviceStatus($0), ok: $0.ok) }
        if lines.isEmpty {
            return (lines, L10n.Notifications.testNoDevices)
        }
        if result["apns_configured"].bool == false, devices.contains(where: { $0.channel == "apns" }) {
            return (lines, L10n.Notifications.testApnsUnreachable)
        }
        return (lines, nil)
    }

    /// The message for a failed request (the rate limit says so).
    public static func errorMessage(_ error: Error) -> String {
        let text = String(describing: error)
        return text.contains("limited") || text.contains("429")
            ? L10n.Notifications.testTooMany
            : L10n.Notifications.testSendFailed
    }
}

extension LiveSession {
    /// Sends one test push to every device of the account; `apnsToken` marks this device.
    public func sendTestPush(apnsToken: String?) async throws -> JSONValue {
        var args: [String: JSONValue] = [:]
        if let apnsToken, !apnsToken.isEmpty { args["apns_token"] = .string(apnsToken) }
        return try await call("push_test", .object(args))
    }
}
