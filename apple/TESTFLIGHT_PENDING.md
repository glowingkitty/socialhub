# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: Events: see past events on every profile and in My events with an Upcoming / Past switch; events you went to say Went.
- fixed: iPad and Mac: Events and Spaces show two cards side by side in portrait too, and chats open beside the list on iPad in portrait.
- fixed: Map pictures on event and space cards now fill the whole picture.
<!-- pending:end -->
