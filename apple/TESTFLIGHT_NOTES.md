# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Post-quantum encryption (no visible change): sign in with an existing account and check that your chats, posts and contacts still open. Add a new device by scanning the pairing QR code (the code on both screens must match), start a new chat, and keep chatting in an older chat. If anything fails to open, please send a screenshot.
- Posts, "Your latest post": the old "Lena commented on your post" link is gone. In the list your latest post is one small row (picture, two lines of text, time and place, a thumbnail if it has media); tap it to open the post (media full screen, text with comments) and close to return to the same spot. In the grid it is one row of your latest photos and videos (2 on iPhone, 3 on iPad and Mac); your posts never appear among other people's.
- Posting no longer crashes: on iPhone and iPad, post a photo (and a video) to Met, then to Everyone. Leave the app while it posts: the system progress shows and the post finishes. Delete it again.
- Chat attachments: pick several large photos (panoramas, 48 MP) and a video in a chat, cancel a "Preparing video" tile, and attach a photo from Files. Nothing should freeze or crash. Save a received photo with the share sheet ("Save Image" asks for Photos access once).
- On the Mac, take a post photo with the built-in camera, then unplug or close an external camera and try again: an error shows instead of a crash.
- People cards: every card (contacts, public profiles, dummies) shows the large profile picture or initials. With a pointer (Mac, iPad with trackpad or mouse), hover a card: the picture shrinks into the corner and shows the background; move away and it grows back. On touch, cards always stay large.
- Location picker ("Where is this post from?" and "Where you met"): events show only from 2 h before they start until 2 h after they end, labelled "Event · starts in 40 min", "Event · now" or "Event · ended 1 h ago". Spaces always show as "Space · <kind>".
- Message requests: open a public profile of someone you haven't met (People, after your circles). It opens the regular profile screen, with Posts as a list. Tap Message: a normal chat opens with a hint above the field. Your first message (text only) is the request; then the chat shows "Request sent · waiting for <name>" instead of the field, and it is in Chats. Once they accept, the real chat replaces it. Signed out, Message asks you to sign up.
- Passkey login on iPad, iPhone and Mac still asks only once.
- Videos: open a video post full screen. It plays at once with sound (also with the silent switch on); swipe to the next video and it plays with sound while the previous one stops. Close the viewer: the feed videos play muted again. Videos in a chat's media viewer play with sound too.
- Voice messages: hold the microphone to record and let go to send. Slide left to cancel, slide up to lock and talk hands-free (then Send, stop or the bin). A quick tap only shows "Hold to record". In the last 30 s the timer counts down; at 5:00 it stops and waits for you to send. Every voice message (sent and received) shows its waveform. Tapping play no longer freezes the app for a moment. If a send fails, the reason shows under "Not sent · Retry"; please send us a screenshot of it.
<!-- what-to-test:end -->
