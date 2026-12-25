# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- fixed: Posts always show their whole text, in the feed and on profiles.
- fixed: iPad: the round buttons sit beside the tab bar and no longer overlap while scrolling.
- fixed: Post details opens as a small sheet from the bottom, and the profile picture fills its shape up to the top edge.
- fixed: After deleting your data, the app now shows that it was deleted; before, the page just closed.
<!-- pending:end -->
