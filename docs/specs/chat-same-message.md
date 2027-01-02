# Everyone in a chat reads the same message

Owner order, 1 Jan 2027. What one person in a chat reads, everyone in it reads: the sender's app
can't show different people different things.

## How it holds

1. **One packet for everyone.** A chat message is one packet, signed by its sender and with one place in
   the chat's order. The server takes no chat message meant for a single member.
2. **One commitment.** The signed packet carries a commitment to the message (the one reports use,
   `report-evidence.md` "Chats"). It binds both encrypted copies in the packet, the one for the
   devices in the chat and the one in the account's archive. Every kind of message has it: texts, edits,
   reactions, deletions, pins, calls, system lines.
3. **Every reader checks** what it opened against the commitment: when syncing, when reading the
   archive, when filling gaps, for scheduled messages on the sender's other devices, and for
   community history handed over by another member.
4. **Devices that can read both copies compare them** too, by content. If the archive key isn't
   there yet, the message shows and the comparison is made on a later sync (`copy_checks` in the
   device's encrypted state). The cost is one symmetric decryption per message, and one request per
   chat and app start for the keys.
5. **One archive key per epoch.** The signed epoch manifest holds a check value of the key
   (`key_check`). A grant with another key is refused (`wrong_grant`). Epochs from before have none and
   are still read.

## What people see

If something doesn't match, a neutral notice takes the message's place: "This message can't be shown,
because its two copies don't match." It looks like a deleted message: no edit, reaction, quote, copy
or forward. An edit, reaction or deletion that doesn't match changes nothing and shows the same
notice. Once a notice, always a notice on that device. It can be reported; the report says only that
the copies differ, goes to a person, and is unverified.

A message that can't be read at all gives the same notice and never stops the chat.

## Limits

- A device that can read only the archive can't compare; it relies on the signed commitment.
- Messages from apps before this have no commitment. Devices that can read both copies still compare
  them. Once every supported app sends commitments, messages without one can be refused.
- The order and completeness of messages rest on the server.

## If polls ever come to chats

- Question and options are bound together in one signed message, and a vote names that message and
  one of its options in the voter's own signed message.
- A vote belongs to the account that signed it, never to a name inside it. The last vote of an
  account counts.
- Every device counts for itself from the messages it has; no count is taken from the server or from
  another member.

## Code

`crates/socialhub-client-core/src/copies.rs`, `franking.rs`, `lib.rs` (`archive_epoch`,
`fetch_archive_key`). Tests: `crates/socialhub-server/tests/one_message_for_all.rs`. Web
`MessageBubble.tsx`, Apple `ChatScreen.swift`, Watch `WatchChatViews.swift`.
