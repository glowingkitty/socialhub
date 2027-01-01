# Drawn pictures

Owner decision, 1 Jan 2027. In Lockdown mode (`lockdown.md`) a person has a drawing instead of a
picture of their face: an animal or a thing, or a drawn person they choose and change. Without
Lockdown mode a real picture of the face is needed, as before, and leaving Lockdown mode asks for
one.

## What people see

- Two tabs, "Animals and things" and "People", four drawings at a time; "Show others" brings the
  next four. "Change it" opens the editor for a person: hair or head covering, hair colour, skin,
  extras, background.
- The app itself only ever offers an animal or a thing. Nobody is chosen on "People" until somebody
  taps one, nothing is guessed about skin or hair, and "It doesn't have to look like you." stays
  visible.
- "Add a picture instead" leads back to the normal way, without Lockdown mode.
- Every drawing has a name for screen readers ("Person with curls and glasses").

Where: in signup after "I'd rather not" (using a drawing turns Lockdown mode on), and in the own
profile by tapping the picture while Lockdown mode is on, guests included.

A face photo that is already there stays stored when somebody takes a drawing. It is no longer
shown or handed out, and comes back when Lockdown mode ends. Without one, ending Lockdown mode opens
the face photo step.

## The art

`frontend/src/lib/drawn-pictures/drawings.json` is the only definition of it: shapes, colours, the
patterns behind the picture, the ready-made people and the editor's rows. Web and Apple draw from
this file; the shared vectors (`drawn-pictures.vectors.json`) hold the layers and colours of every
part, and both apps are tested against them.

Never rename an id, and never reorder or remove anything in `things.all` or a thing's
`backgrounds`: saved choices and automatic drawings depend on them. A word an app doesn't know
shows the automatic picture.

## Automatic drawings (generated avatar version 2)

Whoever has no picture gets an animal or a thing from their public identity key
(`generated-avatars.md` "The key"):

1. `d = SHA-256("socialhub/generated-avatar/v2" ‖ 0x00 ‖ key)`, `n = le32(d[0..4]) mod 250`.
2. Drawing `things.all[n mod 50]` on its background `backgrounds[n div 50]`.

`generated-avatars-v2.vectors.json` is checked by Rust, TypeScript and Swift.

## What is stored, and what the server can see

A choice is a few small words (`drawn_picture.rs`), for example
`{"thing":"owl","background":"night"}`. It is never an image, so nothing is uploaded or checked.

- It is sealed with the private profile and in the cards for connections, in a field of always
  512 bytes that everybody's records carry, with a choice or without.
- Where a card leaves out a face picture because a drawing takes its place, a filler keeps the
  card's length.
- It never appears in a public place.
- The choice and its removal go through the same requests as any other change of the private
  profile. This device keeps a sealed copy, always equally long.

Limits:

- The server sees that an account has no private face picture, because none was uploaded. Today
  that is also true of accounts that simply never added one; it is a hint, not proof.
- Choosing writes the private profile, like saving a name does; the server sees that something
  changed, not what.
- The first update with this field publishes everybody's private profile once more.
- An app older than this shows a loading picture for a contact who has a photo but uses a drawing.
- Contacts see the drawing. A drawn animal looks like an automatic one, but a drawn person can only
  have been chosen, which for now means Lockdown mode.
