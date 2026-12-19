Share a PDF from another app. Check that the preview counts one file, then send it to two chats and confirm both receive the PDF without the source link. Try New post, a web page as New event, and Retry after reconnecting.

# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- People (new): fresh faces each visit; a one-time tip points at the filter button.
- Events at a space (new): Add event > pick a space (search or nearby) or add a new one with its address. The event page shows the space card; tap it. Imported events: Open website.
- Events (new): Join on a card or event page, confirm the calendar entry, allow notifications. It tops "My upcoming events"; reminders come in the morning and an hour before. Leave removes them.
- Interested (new): the star beside Join. It offers the calendar as free time, and switching to Going updates that entry. Settings > About me: who sees your events. "Options" is gone; "Request removal" is a link.
- Spaces: saved ones come first and have a bookmark pin on the map.
- Read state (fixed): read a chat on one device; its unread count and notifications clear on your others.
- Show AI summaries (new): Settings > AI. Off hides summaries; transcripts stay.
- Long chats (fixed): scroll up in your longest chat on Mac and iPhone (trackpad, mouse wheel, scrollbar). It keeps loading to the first message, with "Loading earlier messages" while it works.
- Chat start (new): large picture and name, how you met with a map (tap it to navigate), a lock line, and the chat settings (tap to open).
- Bottom sheets (redone): every menu, filter and chooser slides up over the blurred app, fits its content, has a handle and close button, and the main button sits at the bottom.
- Posts (new): a card offers Connect accounts (Buffer); close it or connect and it stays gone.
- Add to calendar (fixed): on an event, tap the calendar icon. The calendar editor opens filled in; tap Add. No more .ics share sheet.
- Navigate (new): on an event or space, choose Apple Maps or Google Maps.
- Gemma 4 download crash (fixed): Settings > AI, tap Download on Gemma 4 again. It should check the file and finish without closing the app.
- Background model download (new): Settings > AI, download a summary model on Wi-Fi, lock the iPhone and switch Wi-Fi off and on. It keeps going; the Lock Screen and Dynamic Island show it, and tapping opens Settings.
- Voice recording (new): record, lock the iPhone. Try Send and Cancel on the Lock Screen.
- Notification taps (fixed): tap a message push with the app closed, in the background, on the lock screen, and with another chat or a sheet open. That chat opens at the first unread message.
New group: Next, Skip and Create stay at the bottom of the sheet, above the tab bar and keyboard. Invite people: Copy says "Link copied" with a tap; change who can join, expiry and max people; Reset and Turn off. Open a group link while already a member: you land in the chat.

- Read chats clear (fixed): get a few pushes from two chats, then open one (or tap, reply or thumbs-up from a notification). Only that chat's notifications leave Notification Center and the lock screen, and the app badge shows what is still unread.
- Local AI summaries: written in the sender’s own voice; misheard space or contact names are fixed on this device (long-press > Restore original transcript).
- Message menu (fixed): hold a message. Only our menu opens (no system Copy/Share), it always fits on screen and scrolls if needed, long messages show a short faded preview. Copy is in the menu; Select text for part of it.
- Plans (new): Settings > Billing: plan, usage, Plus/Pro/Max at App Store prices. On Free, Post or Create event opens Plus. Sandbox purchase, switch, Restore.
- Last active (fixed): today / this week (since Monday) / over a week ago under a met person's name. Chats list: no meeting place.
- Widgets (new): Recent chats (tap, call, write), posts from people you've met, your next events; Home and Lock Screen, Mac desktop. Message text off by default (Settings > Privacy).
- Share into SocialHub (new): Share > SocialHub in Safari, Photos or Files. Send a link, photo, video, PDF or text to a chat, start a post, or make an event from a Luma, Meetup, RA or Eventbrite link (check the details).
<!-- what-to-test:end -->
