// The card's static, public map image in the iPhone, iPad, Mac and Watch apps.
// Web counterpart: frontend/src/lib/components/GatheringCard.tsx.
import SwiftUI

struct CatalogMapImage<Placeholder: View>: View {
    let url: URL
    let label: String
    let background: Color
    @ViewBuilder let placeholder: () -> Placeholder

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                // Fill the picture at every card width and clip (web `object-fit: cover`): the
                // square tile's centre is the venue, so filling keeps it in view.
                background.overlay {
                    image.resizable().scaledToFill()
                }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    Text(verbatim: "© OpenStreetMap") // i18n-ignore: map attribution
                        .font(.system(size: 10))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.94))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("gathering-map-image")
            } else {
                placeholder()
            }
        }
        .clipped()
    }
}
