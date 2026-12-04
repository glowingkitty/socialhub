// Design reference: MySocialHub Apple Watch frames for People, Posts, Events, Spaces and Chats.
import ImageIO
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
    @State private var section = WatchSection.people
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
                        Button { store.requestNearby() } label: {
                            Text("People nearby").font(.headline.bold())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Sort by current location")
                        .padding(.horizontal, 8)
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
                        HStack(spacing: 5) {
                            Image(systemName: section.symbol)
                            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.85), in: Capsule())
                        .accessibilityLabel(section.title)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-section-menu")
                }
            }
            .navigationTitle("")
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
        let post = section == .posts
        return VStack(alignment: .leading, spacing: 5) {
            if section == .people {
                personCard(card)
            } else {
                if section == .events || section == .spaces, let cover = card.cover {
                    AsyncImage(url: URL(string: cover)) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Color(white: 0.30) }
                    .aspectRatio(1, contentMode: .fit)
                    .clipped()
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 7) {
                        if post || section == .chats { portrait(card, size: post ? 38 : 43) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.title).font(.system(size: 15, weight: .bold))
                            if !card.detail.isEmpty {
                                Text(card.detail).font(.system(size: 13, weight: .medium)).opacity(0.70)
                            }
                        }
                    }
                    if !card.body.isEmpty {
                        Text(card.body).font(.system(size: 14, weight: .medium))
                            .opacity(post ? 1 : 0.72).lineLimit(4)
                    }
                    if card.listingSource != nil {
                        Text("Community listing").font(.caption2).opacity(0.72)
                    }
                }
                .padding(9)
                if post, card.mediaIndex != nil { WatchPostThumbnail(card: card) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(post ? .black : .white)
        .background(Color(white: post ? 0.90 : 0.15), in: RoundedRectangle(cornerRadius: 13))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .accessibilityElement(children: .combine)
    }

    private func portrait(_ card: WatchCard, size: CGFloat) -> some View {
        Text(PeopleDirectory.initials(card.title))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.black)
            .frame(width: size, height: size)
            .background(Color(white: 0.72), in: Circle())
            .accessibilityHidden(true)
    }

    private func personCard(_ card: WatchCard) -> some View {
        let seed = card.id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
        let hue = Double(seed % 360) / 360
        return GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                Color(hue: hue, saturation: 0.30, brightness: 0.82)
                Ellipse()
                    .fill(Color(hue: (hue + 0.15).truncatingRemainder(dividingBy: 1), saturation: 0.48, brightness: 0.8))
                    .frame(width: proxy.size.width * 0.85, height: proxy.size.height * 0.7)
                    .offset(x: proxy.size.width * 0.28, y: -proxy.size.height * 0.4)
                portrait(card, size: proxy.size.width * 0.49)
                Text(card.title).font(.system(size: 13, weight: .bold))
                    .lineLimit(1).padding(7)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .background(Color.black.opacity(0.55), alignment: .bottom)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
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
                if section == .posts, card.mediaIndex != nil { WatchPostThumbnail(card: card) }
                if let source = card.listingSource, let url = URL(string: source.url) {
                    Link(source.name, destination: url).accessibilityLabel("Source \(source.name)")
                }
            }
        }
        .background(Color.black)
        .navigationTitle(card.title)
    }

}

private struct WatchPostThumbnail: View {
    @Environment(WatchStore.self) private var store
    @State private var image: CGImage?
    let card: WatchCard

    var body: some View {
        Color(white: 0.85)
            .aspectRatio(1.6, contentMode: .fit)
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            }
            .task(id: card.id) {
                if let data = await store.postThumbnail(card),
                   let source = CGImageSourceCreateWithData(data as CFData, nil) {
                    image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 400
                    ] as CFDictionary)
                }
            }
            .accessibilityHidden(true)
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
