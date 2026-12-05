# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Profile verification (needs a private photo): your profile shows "Verify your profile" with the check mark. After verifying, replace your private photo with another photo of yourself: nothing is shown and the check mark stays. Replace it with someone else or a landscape: the check mark goes and the card offers Verify again and Restore previous picture; Restore brings back the photo and the check mark. AI-made private photos are refused.
- Post-quantum encryption (no visible change): existing chats, posts and contacts still open; pairing a new device by QR works. Calls (now 256-bit, post-quantum keys) work with the web both ways; an old chat may upgrade first or ask the other person to update.
- Events and Spaces: Events lists upcoming community events, signed in and signed out. Spaces has about 1,300 hackerspaces, makerspaces, fab labs and queer centres across Europe, nearest first; a listing's page shows "Community listing", its website, its source and the data credit. The map never shows "No matching places"; the list says "No events match your search" only while you search or filter, otherwise "There are no events yet".
- Your profile, About me (iPhone, iPad, Mac): no Edit profile button. One switch at the top, "People you've met" / "Everyone", with one short explanation under it; everything below shows and edits only that version. Tap a field to edit it in place (A little about me, Home city, your name, interests). Leaving a field or the check mark saves; "Saved" shows. Other people see only their version, no switch.
- Ways to reach me (always at the top of About me, with + even when empty): + adds Signal, Telegram, WhatsApp, Instagram, phone, email or a link; tap a circle to open it. On "Everyone", + adds a public one or shows one you already have; Edit then x hides it from everyone (people you've met still see it).
- Story: add prompt cards ("I'm happiest when..."), a project card and a few of your photo posts; reorder by dragging, edit, delete. A new card gets the version you have selected; "Everyone" shows only public cards.
- Pictures: small camera badges on your own picture and header. Choosing or replacing one opens a crop editor; only the cropped part is uploaded. Full screen shows the same crop, sharp.
- Voice messages: hold the mic to record, slide left to cancel, up to lock. Playing one: the played part of the waveform lights up smoothly; tap or drag it to jump. Send two voice messages in a row and play the first: the second starts by itself. Under each, the first line of the transcript with Show more.
- "Not sent · Retry" on a device you signed in to recently: the chat now says "This device is being added to this chat" until the other person or another of your devices opens SocialHub, then what failed is sent by itself.
- Groups: + > New group: name first, then Invite people (your 4 latest chats, search, or Skip). Max 20 members. In a group, Invite people at the top gives link, QR, Share; admins Accept or Decline requests there, or allow "Anyone with the link". Open a link elsewhere and join, also without an account.
- Cross-posting through Buffer (needs an account): Settings > Connected accounts > Buffer, paste a Buffer API key. In the composer with Everyone, "Also post to…" shows your channels and each platform's limits; your post then shows sent, queued or failed with Retry.
- Voice transcripts (on device): the model (337 MB, from Hugging Face) downloads by itself after the first launch; keep the app open until it finishes (Settings shows the progress). A sent voice message shows its transcript below; received ones without one get it with no tap.
- Call transcription: in a call tap Transcribe; the other person must Allow. While on, the button glows for both; either can stop it. After the call the chat shows "Call transcript" with its sections. Before the speech model has downloaded, Transcribe is greyed out; tap it for why (you can still Allow).
- Apple Watch rebuilt: tap the pill, turn the Crown, wait. Try the QR, hold a post picture, hold the mic.
<!-- what-to-test:end -->
