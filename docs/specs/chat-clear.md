# Clear chat for everyone

Owner decision (Marco, 6 December 2026). "Clear chat" in a chat's "…" page clears the chat for
everyone in it: its messages are deleted on all devices of the person who clears it (iPhone,
iPad, Mac, Watch, web) and on all devices of every other person in the chat. Web and Apple alike.

## What people see

- Chat info → **Clear chat** asks first: "Clear this chat for everyone? Messages will be deleted
  on all devices of everyone in this chat." with **Clear for everyone** and **Cancel**.
- Afterwards the chat shows only a small centred line, for everyone: "Marco cleared the chat ·
  17:20" ("You cleared the chat · 17:20" on the clearer's devices). Messages sent after the clear
  stay. The chat list preview shows that line until someone writes again.
- A device that was offline drops the cleared messages when it comes back; a device signed in
  later never sees them. Nothing comes back from a sync, the archive or a reload.

## Protocol (shared Rust core, `crates/socialhub-client-core/src/chat_clear.rs`)

- The clear is an ordinary end-to-end encrypted MLS application message, a system line
  `{"text":"","system":{"type":"cleared","through":N}}`: `N` is the newest message the clearing
  device has. The server never reads it.
- Every device that stores that line (live sync, or the archive when it catches up) deletes its
  copies of the messages up to `N`, with their media keys (they live in the message bodies), and
  sets the chat's floor to `N` (`state.deleted_chats`, the same floor as a deleted chat): a message
  up to `N` is never stored again, from any source. A line that clears nothing new on this device
  (the chat was deleted here past `N`) is not stored either.
- Next to the packet the device sends a hint `clear: {through: N, objects: [...]}` (outside the
  encryption, like `media_retirement`): the media and file objects of the cleared messages. In
  the same transaction as the line, the server
  - deletes the stored application messages up to `N` (ciphertext and archive copy); commits and
    welcomes stay so devices can follow the group,
  - expires the listed objects of this chat, and all of this chat's media and file objects
    created more than ten minutes before the last cleared message (blobs the device didn't know
    of); the worker deletes their chunks,
  - records the newest clear per chat (`chat_clears`: chat, `through`, the line's sequence), so the
    line wakes no reply reminder and does not bring back a chat someone deleted.
- A device that was offline can be more than the MLS forward distance behind a sender after the
  server deleted the messages in between: it then reads the signed archive copy of the message.
- Core op (web WASM and Apple, the same JSON dispatcher): `chat_clear` `{id}` →
  `{"cleared": bool, "through": N}`.
- The old `clear` control ("clear for me", from before 6 December 2026) is still honoured for the
  sender's own devices when it is in a history; nothing sends it any more.
- Someone a member blocked: their clear line only reaches their own devices (like all their
  messages) and the server deletes nothing for it.

## Groups

For now any member can clear a group for everyone (Marco's instruction). Abuse risk: one member
can wipe everyone's history. Proposed rule, asked of Marco: only admins may clear a group for
everyone (members clear for themselves only). Not decided yet.

## Disappearing messages

docs/specs/disappearing-messages.md uses the same guarantees: a message whose time is up is
deleted on every device (the core leaves it out and prunes it on sync) and on the server
(`expires_at`); it never comes back from the archive because the server row is gone.

## Code and tests

- Server: `chat.rs` (`ClearHint`, `clear_through`), `reminders.rs` (`WAITING_SQL`), migration
  `0055_chat_clears.sql`; test `crates/socialhub-server/tests/chat_clear.rs` (two people, a
  second and an offline device, a device signed in later, server rows and media, reminders, a
  deleted chat, a group).
- Core: `chat_clear.rs` (op, unit tests), `lib.rs` (`remember_message`, archive fallback in
  `sync_chat`), web-core op `chat_clear`.
- Web: `components/ChatMessageActions.tsx` (dialog), `pages/ChatsPage.tsx`, `backend/real.ts`
  (`chats.clear`), `group-chats.ts` (`systemText`), `chat-media.ts` (`pruneChatMedia`); tests
  `tests/flows/chat-info.spec.ts`, `tests/real/chat-clear.spec.ts`, `tests/real/chat-media.spec.ts`.
- Apple: `ChatMessageControlsViews.swift`, `ChatScreen.swift`, `LiveSession.messageAction`,
  `ChatMediaCache.prune`, kit `GroupEvent.cleared`; tests `ChatClearTests`, `ChatInfoUITests`.
