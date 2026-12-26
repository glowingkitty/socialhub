// The pictures of a place beside each other, and their credits. Every picture keeps its credit and its
// removal request.
//
// Web counterpart: frontend/src/lib/components/OpenedItem.tsx (`PictureMosaic`, `PictureCredits`)
import SwiftUI
import SocialHubKit

/// One large picture, two smaller ones beside it, the rest in rows of their own.
struct PictureMosaic: View {
    @Environment(AppModel.self) private var model
    let photos: [SpacePhoto]
    let title: String
    var height: CGFloat = 248
    var spacing: CGFloat = 8
    var radius: CGFloat = 24
    @State private var failed: Set<String> = []

    private var shown: [SpacePhoto] { photos.filter { !failed.contains($0.id) } }

    var body: some View {
        let first = Array(shown.prefix(3))
        VStack(spacing: spacing) {
            if !first.isEmpty { top(first).frame(height: height) }
            ForEach(Array(shown.dropFirst(3))) { photo in
                picture(photo).frame(height: 170)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func top(_ first: [SpacePhoto]) -> some View {
        GeometryReader { proxy in
            let free = proxy.size.width - spacing
            let large = first.count == 1 ? proxy.size.width : free * 2 / 3
            HStack(spacing: spacing) {
                picture(first[0]).frame(width: large)
                if first.count > 1 {
                    VStack(spacing: spacing) {
                        ForEach(Array(first.dropFirst())) { photo in picture(photo) }
                    }
                }
            }
        }
    }

    private func picture(_ photo: SpacePhoto) -> some View {
        MosaicPicture(url: photo.url(api: model.publicAPI)) { failed.insert(photo.id) }
            .accessibilityElement()
            .accessibilityLabel(L10n.Requests.catalogPhoto(title: title))
            .accessibilityAddTraits(.isImage)
    }
}

private struct MosaicPicture: View {
    @Environment(\.theme) private var theme
    let url: URL?
    let fail: () -> Void

    var body: some View {
        theme.surfaceStrong
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else if phase.error != nil {
                        Color.clear.onAppear(perform: fail)
                    }
                }
            }
            .clipped()
    }
}

struct PictureCredits: View {
    @Environment(\.theme) private var theme
    let photos: [SpacePhoto]
    let requestRemoval: (CatalogRemovalTarget) -> Void
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Text(L10n.Requests.photoCredits)
                    RefinedIcon(open ? .chevronUp : .chevronDown, size: 16)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityAddTraits(open ? .isSelected : [])
            .accessibilityIdentifier("space-photo-credit")
            if open {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    credit(photo, number: index + 1)
                }
            }
        }
        .font(RefinedText.value)
        .foregroundStyle(theme.muted)
    }

    private func credit(_ photo: SpacePhoto, number: Int) -> some View {
        let target = CatalogRemovalTarget(kind: .photo, id: photo.id)
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(number). \(photo.attribution)").fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Link(L10n.Requests.photoCredits, destination: photo.sourceURL)
                if let licence = photo.licenceURL { Link(photo.licence, destination: licence) }
            }
            .foregroundStyle(theme.accent)
            CatalogRemovalButton(target: target, identifier: "catalog-remove-photo", subtle: true) { requestRemoval(target) }
        }
    }
}
