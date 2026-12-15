// Web counterpart: frontend/src/lib/components/SpacePhotos.tsx.
import SwiftUI
import SocialHubKit

struct SpacePhotoGallery<Fallback: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let photos: [SpacePhoto]
    let api: URL?
    let requestRemoval: (CatalogRemovalTarget) -> Void
    @ViewBuilder let fallback: () -> Fallback
    @State private var selected = 0
    @State private var credits = false

    var body: some View {
        if DemoMediaMode.catalogPhotosOff || photos.isEmpty || !photos.indices.contains(selected) {
            fallback()
        } else {
            let photo = photos[selected]
            AsyncImage(url: photo.url(api: api)) { phase in
                switch phase {
                case .success(let image):
                    Color.clear.aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay { image.resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityLabel(L10n.Requests.catalogPhoto(title: title))
                default: fallback()
                }
            }
            HStack {
                Button { credits.toggle() } label: {
                    Label(L10n.Requests.photoCredits, systemImage: "info.circle")
                        .font(.lexend(14))
                        .padding(8)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("space-photo-credit")
                Spacer()
                if photos.count > 1 {
                    Button { page(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Common.back)
                    Button { page(1) } label: { Image(systemName: "chevron.right").padding(8) }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Common.next)
                }
            }
            if credits {
                VStack(alignment: .leading, spacing: 8) {
                    Text(photo.attribution).font(.lexend(14)).foregroundStyle(theme.ink)
                    HStack {
                        Link(L10n.Requests.photoCredits, destination: photo.sourceURL)
                        if let url = photo.licenceURL { Link(photo.licence, destination: url) }
                    }
                    .font(.lexend(14)).foregroundStyle(theme.accent)
                    let target = CatalogRemovalTarget(kind: .photo, id: photo.id)
                    CatalogRemovalButton(target: target, identifier: "catalog-remove-photo") {
                        requestRemoval(target)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
        }
    }

    private func page(_ delta: Int) {
        selected = (selected + delta + photos.count) % photos.count
        credits = false
    }
}
