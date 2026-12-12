// About me in the app model: your own profile's data source (the live session's private and
// public profile, or the fixtures demo's copy in the saved demo state, web
// `socialhub.demoOwnProfile`), and a listed person's public "about me" and links, which come with
// their single profile (`directory_person` signed in, `GET /public/people/{id}` otherwise).
//
// Web counterparts: frontend/src/lib/own-profile.ts (ownProfileApi, demoApi),
// frontend/src/lib/public-directory.ts (loadPublicDetails, publicPersonFetch)
import Foundation
import SocialHubKit

extension AppModel {
    /// The own About me's store: accounts and guests through the core; the fixtures demo on this
    /// device (the demo profile has public variants, a fixture guest only private ones).
    var ownProfileStore: OwnProfileStore {
        if let live = guest.live { return live.ownProfileStore }
        var store = OwnProfileStore(
            shared: { [unowned self] () async throws -> JSONValue in self.demoOwnProfile.shared },
            setShared: { [unowned self] (next: JSONValue) async throws -> JSONValue in
                var own = self.demoOwnProfile
                own.shared = next
                self.saveDemoOwnProfile(own)
                return next
            },
            setPrivateName: { [unowned self] (name: String) async throws in
                let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                var own = self.demoOwnProfile
                own.shared = OwnAbout.withPrivateName(own.shared, clean)
                self.saveDemoOwnProfile(own)
                if self.guest.active { self.guest.rename(clean) }
            })
        if !guest.active {
            store.publicFields = { [unowned self] () async throws -> OwnPublicProfile in OwnPublicProfile(self.demoOwnProfile.publicFields) }
            store.setPublic = { [unowned self] (change: PublicProfileChange) async throws -> OwnPublicProfile in
                var own = self.demoOwnProfile
                own.publicFields = change.applied(to: own.publicFields)
                self.saveDemoOwnProfile(own)
                return OwnPublicProfile(own.publicFields)
            }
        }
        return store
    }

    /// The demo copy (first use: from the demo person).
    var demoOwnProfile: DemoOwnProfile { state.demoOwnProfile ?? DemoOwnProfile(me: state.me) }

    func saveDemoOwnProfile(_ own: DemoOwnProfile) {
        state.demoOwnProfile = own
        own.apply(to: &state.me)
    }

    /// The person with their public "about me" and links once their single profile was loaded.
    func withPublicDetails(_ person: Person) -> Person {
        guard person.publicLinks == nil,
              let entry = directoryVisited[PublicDirectory.accountId(person.id)], entry.links != nil else { return person }
        var shown = person
        if let profile = entry.filterProfile { shown.filterProfile = profile }
        if let interests = entry.interests { shown.interests = Interests.fromWire(interests) }
        shown.publicAbout = entry.about.flatMap { $0.isEmpty ? nil : $0 }
        shown.publicLinks = entry.links ?? []
        shown.publicStory = entry.story ?? []
        return shown
    }

    /// Loads a listed person's public "about me" and links (not in the directory pages). Failures
    /// (hidden, blocked, offline) leave the profile as it is.
    func loadPublicDetails(_ personId: String) async {
        guard let mode = directoryMode,
              personId.hasPrefix(LiveMirror.personPrefix) || personId.hasPrefix(PublicPreviewAPI.personPrefix) else { return }
        do {
            let entry: DirectoryPerson
            if mode == .account, let live = guest.live {
                entry = try await live.directoryPerson(personId)
            } else if let api = publicAPI {
                entry = try PublicDirectory.decodePerson(try await Self.publicGet(PublicDirectory.personURL(api: api, id: personId)))
            } else {
                return
            }
            directoryVisited[entry.id] = entry
        } catch {
            // Not listed or offline: nothing more to show.
        }
    }
}
