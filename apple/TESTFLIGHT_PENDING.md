# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- fixed: Posts always show their whole text, in the feed and on profiles.
- fixed: iPad: the round buttons sit beside the tab bar and no longer overlap while scrolling.
- fixed: Post details opens as a small sheet from the bottom, and the profile picture fills its shape up to the top edge.
- new: Learn more: the info button at the top, Settings → About and “Or learn more” open a short explainer of what SocialHub does, with a Privacy sheet per topic.
<!-- pending:end -->
