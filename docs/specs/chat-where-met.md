# Where you met, in Chats

Owner request: Marco, 30 Nov 2026. Web first, then Apple; parity.

Chats show where you met someone, so it's easier to remember who they are.

- **Chat list**: a muted "· X-Sign" after the name, on the name's line; the last-message preview
  keeps its place underneath. One line: the place truncates first, the name keeps its width (up to
  most of the line), the time and flags keep theirs. The row's accessible name adds ", met at X-Sign".
- **Open one-to-one chat** (owner, 13 Dec 2026): the avatar and name share a single profile link.
  The meeting place appears on the profile. Group and community headers show their name.
- **Chat start** (owner, 16 Dec 2026): a one-to-one chat begins with the person's large picture
  and name, "How you met" (date, place, a small map that opens Navigate), the encryption line and
  the chat settings (disappearing messages, notifications; a tap opens chat info). Web
  `ChatStart.tsx`, Apple `ChatStartCard.swift`. The map loads tiles around the saved point (as the
  profile already does); nothing new is stored or sent to the server. While older messages remain,
  a "Loading earlier messages" row sits at the top and loads the next page whenever it is in view.
- **What is shown**: the venue's name, else its city, when a meeting place is saved.
- **Search** in Chats matches it: "X-Sign" finds Dave.
- **Privacy**: it is your own private note about the contact. It is read on the device only, from
  the private record linked to their profile (the end-to-end encrypted contact from the connect
  flow, or edited later; `privateRecordFor` / `PrivateMessengers.record`), or the demo person's
  meeting place. Since 6 Dec 2026 (owner) the place of a contact linked to a connection is shared
  with that person end to end and kept in step by last edit (private-profile.md "Where we met");
  places on contacts saved before stay private notes until edited.
- Code: web `frontend/src/lib/chat-met.ts` (`chatMetAt`), `ChatListItem.tsx`, `ChatsPage.tsx`;
  Apple SocialHubKit `ChatMet` (Chats.swift), `ChatsScreen.swift`, `ChatScreen.swift`,
  `AppModel+Chats.swift` (`chatMet`).
- Tests: `frontend/tests/flows/chat-met.spec.ts` (list with and without, groups, header, search,
  truncation at 320 px, no request carries it); Apple `ChatMetTests` (kit).
