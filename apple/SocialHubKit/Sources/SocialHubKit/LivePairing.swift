import Foundation

public struct DevicePairing: Sendable, Equatable {
    public let url: URL
    public let code: String

    public var shortURL: URL {
        var link = URLComponents(url: url, resolvingAgainstBaseURL: false)
        link?.fragment = nil
        link?.queryItems = [URLQueryItem(name: "link", value: nil)]
        return link?.url ?? url
    }

    public static func formatted(_ code: String) -> String {
        var groups: [String] = []
        var remainder = code.uppercased()[...]
        while !remainder.isEmpty {
            groups.append(String(remainder.prefix(4)))
            remainder = remainder.dropFirst(4)
        }
        return groups.joined(separator: "-")
    }
}

public struct PairingApproval: Sendable, Equatable {
    let id: String
    let key: String
    public let code: String
}

extension LiveSession {
    public func beginDevicePairing() async throws -> DevicePairing {
        let value = try await call("pairing_start")
        guard let address = value["url"].text, let url = URL(string: address), url.scheme == "https",
              let code = value["code"].text, code.utf8.count == 12 else { throw CoreError("invalid_pairing") }
        return DevicePairing(url: url, code: code)
    }

    public func devicePairingApproved() async throws -> Bool {
        try await call("pairing_poll")["approved"].bool == true
    }

    public func finishDevicePairing() async throws {
        // The local journal key lives in the device-only Keychain. There is no password the
        // account holder needs to type or remember when approving this new installation.
        let status = try await call("pairing_finish", ["password": .string(UUID().uuidString + UUID().uuidString)])
        adopt(CoreStatus(status))
        guard isSignedIn else { throw CoreError("pairing_failed") }
        newDeviceSignIn = true
        // The account's private name, about and pictures on this new device (a paired watch
        // showed the username and an initial).
        await refreshOwnInterests()
        await refreshOwnProfileImages()
    }

    public func lookupDevicePairing(_ value: String) async throws -> PairingApproval {
        let link: JSONValue
        let components = URLComponents(string: value)
        if let fragment = components?.percentEncodedFragment,
           let fields = URLComponents(string: "?" + fragment)?.queryItems,
           fields.first(where: { $0.name == "purpose" })?.value == "device-pair",
           let id = fields.first(where: { $0.name == "pair_id" })?.value,
           let key = fields.first(where: { $0.name == "receiving_public_key" })?.value {
            link = ["pair_id": .string(id), "receiving_public_key": .string(key)]
        } else {
            link = try await call("pairing_lookup", ["code": .string(value)])
        }
        guard let id = link["pair_id"].text, let key = link["receiving_public_key"].text else {
            throw CoreError("invalid_pairing")
        }
        let verification = try await call("pairing_code", link)
        guard let code = verification["code"].text else { throw CoreError("invalid_pairing") }
        return PairingApproval(id: id, key: key, code: code)
    }

    public func approveDevicePairing(_ approval: PairingApproval) async throws {
        _ = try await call("pairing_approve", ["pair_id": .string(approval.id), "receiving_public_key": .string(approval.key)])
        // Add the new device to every chat soon (LiveEnrolment.swift).
        maintainAfterPairing()
    }
}
