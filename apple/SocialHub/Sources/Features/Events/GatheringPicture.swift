// The refined design's picture for an event or space: its own, then the place's, then a real map of the
// spot, then the drawing for its type. Pictures that fail to load are skipped.
//
// Web counterparts: frontend/src/lib/item-picture.ts, frontend/src/lib/components/TypePicture.tsx,
// GatheringCard.css (`.gathering-map-credit`)
import SwiftUI
import SocialHubKit

enum GatheringImage: Hashable {
    /// The item's own cover from the post media store.
    case cover(PostAttachment)
    /// An asset or an address.
    case path(String)
    case photo(URL, credit: String)
    case map(URL, area: Bool)

    var isMap: Bool {
        if case .map = self { return true }
        return false
    }
}

struct GatheringPictures: Hashable {
    var images: [GatheringImage] = []
    var type: PictureType = .community
    /// The first picture is the item's own: an AI mark belongs on it.
    var own = false
}

extension AppModel {
    func gatheringPictures(_ event: EventItem) -> GatheringPictures {
        let place = event.addressHidden == true || event.spaceId.isEmpty ? nil : space(event.spaceId)
        var images: [GatheringImage] = []
        if event.cover != nil, let cover = itemAttachments(event.id).first { images.append(.cover(cover)) }
        images += ownPath(event.image)
        let own = !images.isEmpty
        images += catalogPhoto(event.photos?.first ?? place?.photos?.first)
        images += ownPath(place?.image ?? "")
        if let map = CatalogMapImages.url(api: publicAPI, event: event) {
            images.append(.map(map, area: event.body?.place?.visibility == .attendees))
        }
        return GatheringPictures(images: images, type: .of(category: event.category, interests: event.interests), own: own)
    }

    func gatheringPictures(_ space: SpaceItem) -> GatheringPictures {
        var images = ownPath(space.image)
        let own = !images.isEmpty
        images += catalogPhoto(space.photos?.first)
        if let map = CatalogMapImages.url(api: publicAPI, space: space) { images.append(.map(map, area: false)) }
        return GatheringPictures(images: images, type: .of(category: space.category, interests: space.interests), own: own)
    }

    /// Without the sample pictures the drawing of the type stands in.
    private func ownPath(_ path: String) -> [GatheringImage] {
        path.isEmpty || DemoMediaMode.replaces(path) ? [] : [.path(path)]
    }

    private func catalogPhoto(_ photo: SpacePhoto?) -> [GatheringImage] {
        guard !DemoMediaMode.catalogPhotosOff, let photo, let url = photo.url(api: publicAPI) else { return [] }
        return [.photo(url, credit: photo.attribution)]
    }
}

struct GatheringPicture: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let pictures: GatheringPictures
    /// Lists show the small version of an own cover.
    var thumbnail = true
    var creditCorner = Alignment.topTrailing
    /// Called with the colour and shape of the picture on screen; nil for the drawing of the type.
    var onLook: ((PictureLook?) -> Void)? = nil
    /// Too small for a readable credit: it goes here instead, and the view around the picture shows it.
    var onCredit: ((String?) -> Void)? = nil
    @State private var failed: Set<GatheringImage> = []

    private var image: GatheringImage? { pictures.images.first { !failed.contains($0) } }

    var body: some View {
        // The picture fills and is cut here, so the credit stays in the visible corner.
        Color.clear
            .overlay { content }
            .clipped()
            .overlay(alignment: creditCorner) {
                if let credit, onCredit == nil { creditLine(credit) }
            }
            .onChange(of: credit, initial: true) { onCredit?(credit) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mapLabel ?? "")
            .accessibilityHidden(mapLabel == nil)
    }

    @ViewBuilder private var content: some View {
        if let image {
            shown(image)
        } else {
            Image(pictures.type.asset).resizable().scaledToFill().onAppear { onLook?(nil) }
        }
    }

    @ViewBuilder private func shown(_ image: GatheringImage) -> some View {
        switch image {
        case .cover(let cover):
            LocalPostImage(attachment: cover, thumbnail: thumbnail).task { await look(at: cover) }
        case .path(let path):
            if let url = Self.address(path) { remote(url, as: image) } else { WebPhoto(path: path).onAppear { look(atAsset: path) } }
        case .photo(let url, _):
            remote(url, as: image)
        case .map(let url, _):
            remote(url, as: image)
        }
    }

    private var credit: String? {
        guard let image else { return nil }
        switch image {
        case .photo(_, let credit): return credit
        case .map: return "© OpenStreetMap" // i18n-ignore: map attribution
        case .cover, .path: return nil
        }
    }

    /// Only the map says something the text beside it doesn't.
    private var mapLabel: String? {
        guard let image, case .map(_, let area) = image else { return nil }
        return area ? L10n.Places.mapOfArea : L10n.Places.mapOfLocation
    }

    private static func address(_ path: String) -> URL? {
        guard let url = URL(string: path), let scheme = url.scheme else { return nil }
        return ["http", "https"].contains(scheme) ? url : nil
    }

    private func remote(_ url: URL, as source: GatheringImage) -> some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill().onAppear { look(at: image, map: source.isMap) }
            } else if phase.error != nil {
                theme.surfaceStrong.onAppear { failed.insert(source) }
            } else {
                theme.surfaceStrong
            }
        }
        .id(source)
    }

    private func look(at image: Image, map: Bool = false) {
        guard let onLook else { return }
        var look = PictureLook.of(image)
        if map { look?.square = false }
        onLook(look)
    }

    private func look(atAsset path: String) {
        guard onLook != nil, let name = AssetName.forWebPath(path) else { return }
        look(at: Image(name))
    }

    /// An own cover is read from this device's store, as `LocalPostImage` does.
    private func look(at cover: PostAttachment) async {
        guard onLook != nil else { return }
        let store = model.postMedia
        let loaded = await Task.detached { LocalPostImage.load(store, cover, .feed) }.value
        guard !Task.isCancelled, let image = PlatformImage.image(loaded.top ?? loaded.base) else { return }
        look(at: image)
    }

    private func creditLine(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 10))
            .foregroundStyle(Color.black)
            .lineLimit(1)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(Color.white.opacity(0.94))
    }
}
