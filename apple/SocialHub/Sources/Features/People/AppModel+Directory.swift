// The public People directory in the app model (docs/specs/message-requests.md "Public profiles
// in People"): every signed-up account that didn't hide itself, after your own circles and before
// the dummy profiles, nearest public city first. Accounts read it through the core (`directory`,
// which also hides blocks and yourself); live guests read the public endpoint without a session;
// the fixture demo has only its sample people. Pages of 24 load as the end of the list comes into
// view (`DirectoryMoreView`), and the first pages are kept in the Caches folder so People shows
// them at once on the next launch.
//
// Web counterparts: frontend/src/lib/public-directory.ts (loadDirectory, cache, directoryPerson,
// nearOf, ownPublic), frontend/src/lib/pages/PeoplePage.tsx (directoryMode, near, directoryDone)
import Foundation
import SocialHubKit

/// Who reads the directory (web `DirectoryMode`).
enum DirectoryMode: String {
    /// A signed-in account, through the core.
    case account
    /// A live guest or visitor, through `GET /public/people`.
    case visitor
}

extension AppModel {
    /// nil: the fixture demo (sample people only).
    var directoryMode: DirectoryMode? {
        guard let live = guest.live else { return nil }
        return live.isSignedIn ? .account : .visitor
    }

    /// The viewer's city as `lat,lon` (one decimal): an account's own public city, else the city
    /// People orders around (Berlin by default).
    var directoryNear: String? {
        let own = directoryMode == .account ? ownPublicProfile?.cityPoint : nil
        return PublicDirectory.near(ownCityPoint: own, contextCity: PeopleDirectory.context(for: state.me).city, grouper: grouper)
    }

    /// More pages to load, or the last load failed: the loading row (or "Try again") stands at the
    /// end of People, where the dummy profiles come once every real one is in.
    var directoryShowsMore: Bool {
        directoryMode != nil && (directory.hasMore || directory.failed)
    }

    /// The dummy profiles show only after the directory's last page (or when it failed).
    var directoryFillerReady: Bool { directoryMode == nil || directory.fillerReady }

    /// Directory cards for the People list (Nearby and Discover, no interest filter), without
    /// blocked people.
    func directoryProfiles(filter: CircleFilter, interests: [String], search: String) -> [Person] {
        guard let mode = directoryMode else { return [] }
        let signedIn = mode == .account
        let people = directory.people.filter { !isBlocked(PublicDirectory.personId($0, signedIn: signedIn)) }
        return PublicDirectory.profiles(people, filter: filter, interests: interests, search: search,
                                        api: publicAPI, signedIn: signedIn)
    }

    /// A directory person by card id (`acct:<id>` signed in, `public-preview:<id>` for guests).
    func directoryCard(_ id: String) -> Person? {
        guard let mode = directoryMode,
              id.hasPrefix(LiveMirror.personPrefix) || id.hasPrefix(PublicPreviewAPI.personPrefix) else { return nil }
        let account = PublicDirectory.accountId(id)
        guard let entry = directory.people.first(where: { $0.id == account }) ?? directoryVisited[account] else { return nil }
        return PublicDirectory.person(entry, api: publicAPI, signedIn: mode == .account && id.hasPrefix(LiveMirror.personPrefix))
    }

    /// Loads the first page for this viewer and city (a new key starts over, showing the cached
    /// pages first), or with `more` the next page.
    func loadDirectory(more: Bool = false) async {
        guard let mode = directoryMode else { return }
        // Another viewer (signed in or out): their own public city is fetched again.
        if !directoryKey.isEmpty && !directoryKey.hasPrefix(mode.rawValue + ":") { ownPublicProfile = nil }
        if mode == .account, ownPublicProfile == nil, let live = guest.live {
            ownPublicProfile = try? await live.publicProfile()
        }
        let near = directoryNear
        let key = "\(mode.rawValue):\(near ?? "")" // i18n-ignore: cache key
        var refresh = !more
        if key != directoryKey {
            directoryKey = key
            directory = Self.cachedDirectory(near: near, signedIn: mode == .account) ?? PublicDirectoryState(near: near)
            refresh = true
        }
        guard let offset = directory.begin(refresh: refresh) else { return }
        do {
            let page: DirectoryPage
            if mode == .account, let live = guest.live {
                page = try await live.directory(near: near, offset: offset)
            } else if let api = publicAPI {
                page = try PublicDirectory.decodePage(try await Self.publicGet(PublicDirectory.peopleURL(api: api, near: near, offset: offset)))
            } else {
                throw URLError(.badURL)
            }
            guard directoryKey == key else { return }
            directory.apply(page, offset: offset)
            Self.storeDirectory(directory, signedIn: mode == .account)
        } catch {
            guard directoryKey == key else { return }
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                directory.loading = false
            } else {
                directory.fail()
            }
        }
    }

    /// Starts over after signing in or out, or a changed own city.
    func resetDirectory() {
        directoryKey = ""
        directory = PublicDirectoryState()
        directoryVisited = [:]
        ownPublicProfile = nil
    }

    /// Remembers a directory person shown elsewhere (a message request's sender) so their profile opens.
    func rememberDirectoryPerson(_ entry: DirectoryPerson) {
        directoryVisited[entry.id] = entry
    }

    /// A shared profile link (`/u/<account id>`, demo `/u/~<id>`; SocialHubKit PublicProfileShare)
    /// opens that public profile in People; one that isn't available says so (web
    /// `startProfileVisit`).
    func openProfileLink(_ id: String) {
        func show(_ personId: String) {
            if section != .people { select(.people) }
            if topRoute != .person(personId) { push(.person(personId)) }
        }
        guard id.hasPrefix(LiveMirror.personPrefix), let mode = directoryMode else {
            // The fixture demo: its sample SocialHub users.
            if let person = person(id), person.dummy != true, !isFiller(person: person) { show(id) } else { notify(PublicProfileShare.missing) }
            return
        }
        // Already one of your people.
        if state.people.contains(where: { $0.id == id }) { show(id); return }
        Task { @MainActor in
            do {
                let entry: DirectoryPerson
                if mode == .account, let live = guest.live {
                    entry = try await live.directoryPerson(id)
                } else if let api = publicAPI {
                    entry = try PublicDirectory.decodePerson(try await Self.publicGet(PublicDirectory.personURL(api: api, id: id)))
                } else {
                    notify(PublicProfileShare.missing)
                    return
                }
                directoryVisited[entry.id] = entry
                show(PublicDirectory.personId(entry, signedIn: mode == .account))
            } catch {
                notify(PublicProfileShare.missing)
            }
        }
    }

    // MARK: Cache (Caches folder)

    private static var directoryCacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(PublicDirectory.cacheFile)
    }

    static func cachedDirectory(near: String?, signedIn: Bool) -> PublicDirectoryState? {
        guard !ProcessInfo.processInfo.arguments.contains("-SHUITest"),
              let url = directoryCacheURL, let data = try? Data(contentsOf: url) else { return nil }
        return PublicDirectory.decodeCache(data, near: near, signedIn: signedIn)
    }

    static func clearDirectoryCache() {
        guard let url = directoryCacheURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func storeDirectory(_ state: PublicDirectoryState, signedIn: Bool) {
        guard let url = directoryCacheURL, let data = try? PublicDirectory.encodeCache(state, signedIn: signedIn) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
