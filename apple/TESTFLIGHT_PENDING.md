# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- fixed: A new chat works on all your devices right away, not only after a short wait.
- fixed: A guest who has used up today's call minutes now sees why the call can't start, and no cancelled call shows up in the chat.
- fixed: A call that can't start now says why (for example no microphone access) instead of just disappearing.
<!-- pending:end -->
