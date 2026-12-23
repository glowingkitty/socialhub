# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: Subscriptions aren't sold in the app yet: the plan page and the upgrade sheet say they're coming soon.
- new: New plan limits: up to 10, 15 or 20 new posts a day, replies counted on their own, and one allowance for public photos and videos, where 1 video counts as 5 photos.
<!-- pending:end -->
