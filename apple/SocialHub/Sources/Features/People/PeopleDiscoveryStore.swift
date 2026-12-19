// What People has shown this device, for fresh faces and the one-time filter tip (kit
// PeopleDiscovery.swift; web frontend/src/lib/people-discovery.ts). One sealed file (AES-GCM, key
// in the Keychain, this device only; SealedChatListVault.discovery()). Nothing is sent anywhere.
// Cleared on sign-out, account deletion, "Remove this device's data" and when another account opens.
import Foundation
import Observation
import SocialHubKit

@MainActor @Observable
final class PeopleDiscoveryStore {
    /// UI tests start from nothing (and never touch the real Keychain item).
    static let vault: ChatListVault = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        ? MemoryChatListVault() : SealedChatListVault.discovery()

    /// Bumped when the tip's state changes, so the filter button re-reads it.
    private(set) var revision = 0
    @ObservationIgnored private(set) var record: PeopleDiscovery.Record?
    @ObservationIgnored private(set) var visit: PeopleDiscovery.Visit?
    @ObservationIgnored private var account = ""
    @ObservationIgnored private var tipVisit: String?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    /// Open this account's record; another account's is dropped.
    func open(account who: String) {
        guard account != who || record == nil else { return }
        account = who
        generation += 1
        visit = nil
        let loaded = Self.vault.load().flatMap { try? JSONDecoder().decode(PeopleDiscovery.Record.self, from: $0) }
        if let loaded, loaded.account == who, loaded.v == 1 {
            record = loaded
        } else {
            if loaded != nil { Self.vault.clear() }
            record = PeopleDiscovery.Record(account: who)
        }
    }

    /// Sign-out, account deletion, "Remove this device's data".
    func forget() {
        saveTask?.cancel()
        generation += 1
        record = nil
        visit = nil
        account = ""
        tipVisit = nil
        Self.vault.clear()
        revision += 1
    }

    /// People is in view: the visit goes on, or a new one begins after People was out of sight.
    func enter(now: Date = Date()) -> PeopleDiscovery.Visit? {
        guard let record else { return nil }
        visit = PeopleDiscovery.visit(at: now, previous: visit, seed: UUID().uuidString, log: record.people)
        return visit
    }

    func remember(mix: [String]) { visit?.mix = mix }

    /// The list has something to show: the visit counts once and what it showed is remembered.
    func listed(shown: [String], hasList: Bool, now: Date = Date()) {
        guard var record, var visit, hasList else { return }
        var changed = false
        if !visit.counted { visit.counted = true; record.visits += 1; changed = true }
        if !visit.recorded, !shown.isEmpty {
            visit.recorded = true
            PeopleDiscovery.recordImpressions(&record.people, ids: shown, now: now)
            changed = true
        }
        guard changed else { return }
        self.visit = visit
        self.record = record
        scheduleSave()
        revision += 1
    }

    /// The user opened, followed or messaged this person.
    func engaged(_ id: String, now: Date = Date()) {
        guard var record else { return }
        PeopleDiscovery.markEngaged(&record.people, id: id, now: now)
        self.record = record
        scheduleSave()
    }

    /// Whether the tip shows now: due once (then "shown" for good, saved at once), and up for the
    /// rest of that visit until dismissed or the filters are opened.
    func tipVisible(filtering: Bool) -> Bool {
        _ = revision
        guard let record, let visit, visit.counted else { return false }
        if record.tip == .shown { return tipVisit == visit.seed }
        guard PeopleDiscovery.tipDue(visits: record.visits, tip: record.tip, filtering: filtering) else { return false }
        tipVisit = visit.seed
        DispatchQueue.main.async { [weak self] in self?.setTip(.shown) }
        return true
    }

    func dismissTip() { setTip(.dismissed) }

    private func setTip(_ state: PeopleDiscovery.Tip) {
        guard var record, record.tip != state, !(record.tip == .dismissed && state != .dismissed) else { return }
        record.tip = state
        self.record = record
        scheduleSave()
        revision += 1
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let mine = generation
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled, mine == self.generation, let record = self.record,
                  let data = try? JSONEncoder().encode(record) else { return }
            try? Self.vault.save(data)
        }
    }
}
