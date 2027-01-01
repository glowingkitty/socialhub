// UI tests only (`-SHUITest -SHDrawnPicturePreview things|person|profile|failed`): the picture step
// without a photo in the boards' order, with an invented name. The states are the web previews'.
//
// Web counterpart: frontend/src/lib/components/DrawnPicturePicker.preview.ts
import SwiftUI
import SocialHubKit

struct DrawnPicturePreview: View {
    let variant: String
    @State private var last = ""

    /// The boards' order: owl, snail, rocket, sunflower; red curls, buzz cut, bob, turban.
    private var order: (things: [DrawnPicture], people: [DrawnPicture]) {
        let things = DrawnArt.bundled?.thingChoices ?? [], people = DrawnArt.bundled?.peopleChoices ?? []
        let firstThings = ["owl", "snail", "rocket", "sunflower"].compactMap { id in things.first { if case .thing(id, _) = $0 { true } else { false } } }
        let firstPeople = [9, 16, 1, 8].filter(people.indices.contains).map { people[$0] }
        return (firstThings + things.filter { !firstThings.contains($0) }, firstPeople + people.filter { !firstPeople.contains($0) })
    }

    private var saved: DrawnPicture? {
        switch variant {
        case "person": DrawnArt.bundled?.peopleChoices[9]
        case "profile": .thing("fox", background: "plum")
        default: nil
        }
    }

    var body: some View {
        DrawnPicturePicker(saved: saved, seenBy: variant == "profile" ? nil : "Lena", turnsOnLockdown: variant != "profile", order: order,
                           lockdownInfo: { last = "lockdown" },
                           use: { picture in
                               last = "use " + (DrawnArt.bundled?.name(picture) ?? "")
                               return variant != "failed"
                           },
                           addPicture: { last = "photo" })
            .overlay(alignment: .bottom) {
                Text(last).font(.system(size: 1)).opacity(0.02).accessibilityIdentifier("drawn-last")
            }
    }
}
