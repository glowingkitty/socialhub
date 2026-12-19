# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: People shows fresh faces on every visit, with a one-time tip pointing at the filter button.
- new: Conference schedules: browse the schedule, search it, spot ticket flags and see change notices.
<!-- pending:end -->
