// Design reference: MySocialHub Apple Watch frames for People, Posts, Events, Spaces and Chats.
import MapKit
import SocialHubKit
import SwiftUI

@main
struct SocialHubWatchApp: App {
    @State private var store = WatchStore()
    var body: some Scene {
        WindowGroup {
            WatchHome()
                .environment(store)
                .preferredColorScheme(.dark)
                .task { await store.start() }
        }
    }
}

private struct WatchHome: View {
    @Environment(WatchStore.self) private var store
    @State private var section = WatchSection.chats
    @State private var sectionPicker = false
    @State private var confirmSignOut = false

    var body: some View {
        Group {
            if !store.ready {
                ProgressView()
            } else if store.signedIn {
                catalog
            } else {
                WatchSetup()
            }
        }
        .background(Color.black)
    }

    private var catalog: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if section == .people {
                        Text("People nearby").font(.headline)
                        Button("Sort by current location", systemImage: "location") { store.requestNearby() }
                            .font(.footnote)
                    }
                    if section == .events || section == .spaces {
                        let places = (store.cached.sections[section] ?? []).filter { $0.point != nil }
                        if !places.isEmpty { catalogMap(places) }
                    }
                    if let cards = store.cached.sections[section], !cards.isEmpty {
                        ForEach(cards) { card in
                            NavigationLink(value: card) { cardLabel(card) }
                                .buttonStyle(.plain)
                        }
                    } else if store.loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text(store.offline ? "This list hasn’t synced to your watch." : "No \(section.title.lowercased()) to show.")
                            .foregroundStyle(.secondary).font(.footnote)
                    }
                    if store.offline, store.cached.sections[section]?.isEmpty == false {
                        Text("Saved on this watch").foregroundStyle(.secondary).font(.caption2)
                    }
                }
                .padding(.horizontal, 4)
            }
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { sectionPicker = true } label: {
                        Label(section.title, systemImage: section.symbol)
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("watch-section-menu")
                }
            }
            .navigationTitle(section.title)
            .navigationDestination(for: WatchCard.self) { card in
                if section == .chats { WatchChat(card: card) }
                else { details(card) }
            }
            .task(id: section) { await store.refresh(section) }
            .refreshable { await store.refresh(section) }
            .sheet(isPresented: $sectionPicker) {
                List {
                    ForEach(WatchSection.allCases) { choice in
                        Button {
                            section = choice
                            sectionPicker = false
                        } label: {
                            Label(choice.title, systemImage: choice.symbol)
                        }
                        .accessibilityIdentifier("watch-tab-\(choice.rawValue)")
                    }
                    Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmSignOut = true
                    }
                }
                .confirmationDialog("Sign out of this watch?", isPresented: $confirmSignOut) {
                    Button("Sign out", role: .destructive) {
                        sectionPicker = false
                        Task { await store.signOut() }
                    }
                }
            }
        }
    }

    private func cardLabel(_ card: WatchCard) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 7) {
                if section == .people || section == .chats {
                    Text(PeopleDirectory.initials(card.title))
                        .font(.caption.weight(.semibold))
                        .frame(width: 31, height: 31)
                        .background(.white.opacity(0.15), in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).font(.headline).foregroundStyle(.white)
                    if !card.detail.isEmpty { Text(card.detail).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            if !card.body.isEmpty { Text(card.body).font(.footnote).foregroundStyle(.secondary).lineLimit(4) }
            if card.listingSource != nil { Text("Community listing").font(.caption2).foregroundStyle(.secondary) }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 13))
        .accessibilityElement(children: .combine)
    }

    private func catalogMap(_ places: [WatchCard]) -> some View {
        Map(interactionModes: []) {
            ForEach(places.prefix(20)) { place in
                if let point = place.point {
                    Marker(place.title, coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
                }
            }
        }
        .frame(height: 75)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("Map with \(section.title.lowercased())")
    }

    private func details(_ card: WatchCard) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                if !card.detail.isEmpty { Text(card.detail).font(.footnote).foregroundStyle(.secondary) }
                if let point = card.point {
                    Map(interactionModes: []) {
                        Marker(card.title, coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
                    }
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Text(card.body).font(.body)
                if let source = card.listingSource, let url = URL(string: source.url) {
                    Link(source.name, destination: url).accessibilityLabel("Source \(source.name)")
                }
            }
        }
        .background(Color.black)
        .navigationTitle(card.title)
    }

}

private struct WatchSetup: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("SocialHub").font(.headline)
                if let pair = store.pairing {
                    Text("On a signed-in device, visit").font(.footnote)
                    Text(pair.shortURL.absoluteString.replacingOccurrences(of: "https://", with: ""))
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(DevicePairing.formatted(pair.code)).font(.footnote.monospaced().bold())
                        .accessibilityLabel("Pairing code")
                    Text("Check that both screens show this code before approving.").font(.footnote)
                    if store.phoneReachable {
                        Button("Review on iPhone") { Task { await store.openApprovalOnPhone(pair) } }
                    }
                    ProgressView().accessibilityLabel("Waiting for approval")
                        .task(id: pair.code) { await store.awaitApproval(pair) }
                    Button("Get a new code") { Task { await store.beginPairing() } }
                        .disabled(store.loading)
                } else {
                    Text("Link your account once to use SocialHub on this watch.").font(.footnote)
                    Button("Link device") { Task { await store.beginPairing() } }
                        .accessibilityIdentifier("watch-link-device")
                        .disabled(store.loading)
                }
                if let note = store.notice { Text(note).font(.caption2).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 4)
        }
    }
}

private struct WatchChat: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @State private var sending = false
    let card: WatchCard

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 7) {
                let messages = store.cached.messages[card.id] ?? []
                if messages.isEmpty {
                    Text(store.offline ? "This chat hasn’t synced to your watch." : "No messages yet.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(messages) { message in
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(message.text).frame(maxWidth: .infinity, alignment: .leading)
                        Text(message.time).font(.caption2).foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                    .padding(8)
                    .frame(maxWidth: 145)
                    .background(Color(white: message.outgoing ? 0.25 : 0.15), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: message.outgoing ? .trailing : .leading)
                }
                if let notice = store.notice { Text(notice).font(.caption2).foregroundStyle(.secondary) }
                if store.offline, !messages.isEmpty {
                    Text("Saved on this watch").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .defaultScrollAnchor(.bottom)
        .safeAreaInset(edge: .bottom) {
            HStack {
                TextField("Message", text: $draft)
                    .accessibilityIdentifier("watch-message")
                Button {
                    guard !sending else { return }
                    sending = true
                    Task {
                        if await store.send(draft, to: card.id) { draft = "" }
                        sending = false
                    }
                } label: { Image(systemName: "arrow.up") }
                .buttonStyle(.borderedProminent)
                .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send message")
            }
        }
        .background(Color.black)
        .navigationTitle(card.title)
        .toolbar {
            if card.canCall && store.phoneReachable {
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await store.call(card.id) } } label: { Image(systemName: "phone.fill") }
                        .accessibilityLabel("Voice call on iPhone")
                }
            }
        }
        .task(id: scenePhase) {
            while !Task.isCancelled && scenePhase == .active {
                await store.chat(card.id)
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }
}
