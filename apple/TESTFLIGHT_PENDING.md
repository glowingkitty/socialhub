# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: People shows fresh faces on every visit, with a one-time tip pointing at the filter button.
- new: Conference schedules: browse the schedule, search it, spot ticket flags and see change notices.
- fixed: The star and Join buttons on events now react instantly instead of waiting.
- new: Events you join or star are added to your calendar in the background (busy when going, free when interested); you can turn this off in Settings.
- fixed: Event card text no longer runs under the star and Join buttons.
<!-- pending:end -->
