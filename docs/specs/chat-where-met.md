# Where you met, in Chats

Owner request: Marco, 30 Nov 2026. Web first, then Apple; parity.

Chats show where you met someone, so it's easier to remember who they are.

- **Chat list** (owner, 16 Dec 2026): no meeting place. A row is the name and the last-message
  preview; where and when you met stays on the profile and in the chat-start line.
- **Open one-to-one chat** (owner, 13 Dec 2026): the avatar and name share a single profile link.
  The meeting place appears on the profile. Group and community headers show their name.
- **What search matches**: the venue's name, else its city, when a meeting place is saved.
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
- Tests: `frontend/tests/flows/chat-met.spec.ts` (no line in the list, search, no request
  carries it); Apple `ChatMetTests` (kit).
