// Interaction donations (SiriKit INSendMessageIntent / INStartCallIntent) after you message or
// call a contact, so iOS can suggest SocialHub for that person in Spotlight, Siri suggestions and
// the share sheet's people row. The donation holds the contact's name, thumbnail and an opaque
// chat id, never message text. They are deleted on sign-out, when app lock turns on and when
// "Show SocialHub in Spotlight" is turned off (SpotlightSearch.swift).
//
// macOS: no donations (the Mac has no share-sheet people row or call suggestions); `removeAll`
// is a no-op there. Web counterpart: none.
import Foundation
import SocialHubKit
#if os(iOS)
import Intents
#endif

@MainActor
enum ContactDonations {
    #if os(iOS)
    static func donate(_ entry: SpotlightEntry, account: String, chatId: String, call: CallMediaKind?) {
        let image = SpotlightSearch.thumbnailData(entry).map { INImage(imageData: $0) }
        // The handle is the chat id: calling back from a suggestion or Recents opens that chat
        // (SocialHubApp's INStartCallIntent handler, CallKitController.startFromRecents).
        let recipient = INPerson(personHandle: INPersonHandle(value: chatId, type: .unknown),
                                 nameComponents: nil, displayName: entry.title, image: image,
                                 contactIdentifier: nil,
                                 customIdentifier: SpotlightEntry.scopedIdentifier(entry.identifier, account: account))
        let intent: INIntent
        if let call {
            intent = INStartCallIntent(callRecordFilter: nil, callRecordToCallBack: nil, audioRoute: .unknown,
                                       destinationType: .normal, contacts: [recipient],
                                       callCapability: call == .video ? .videoCall : .audioCall)
        } else {
            intent = INSendMessageIntent(recipients: [recipient], outgoingMessageType: .outgoingMessageText,
                                         content: nil, speakableGroupName: nil, conversationIdentifier: chatId,
                                         serviceName: nil, sender: nil, attachments: nil)
        }
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .outgoing
        interaction.groupIdentifier = entry.id
        interaction.donate(completion: nil)
    }

    /// Groups and community channels (the share sheet's people row shows them with the group's
    /// name; no members' names, never message text). Conversation id = chat id, so picking one
    /// opens the Share Extension with that chat suggested (docs/specs/share-extension.md).
    static func donateGroup(chatId: String, name: String) {
        let group = INSpeakableString(spokenPhrase: name)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText,
                                         content: nil, speakableGroupName: group, conversationIdentifier: chatId,
                                         serviceName: nil, sender: nil, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .outgoing
        interaction.groupIdentifier = "chat:\(chatId)"
        interaction.donate(completion: nil)
    }
    #endif

    static func removeAll() {
        #if os(iOS)
        guard !ProcessInfo.processInfo.arguments.contains("-SHUITest") else { return }
        INInteraction.deleteAll(completion: nil)
        #endif
    }
}
