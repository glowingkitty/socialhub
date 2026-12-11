extension LiveSession {
    public func contactDiscoveryPreference() async throws -> Bool {
        let reply = try await call("contact_discovery_settings")
        guard let enabled = reply["enabled"].bool else { throw CoreError("invalid_setting") }
        return enabled
    }

    public func setContactDiscovery(_ enabled: Bool) async throws {
        let reply = try await call("contact_discovery_set", ["enabled": .bool(enabled)])
        guard reply["enabled"].bool == enabled else { throw CoreError("invalid_setting") }
    }
}
