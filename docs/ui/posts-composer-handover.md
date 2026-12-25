# Posts composer handover

> **Older design record.** [The refined design](refined/README.md) (25 Dec 2026) is binding for web and
> Apple and wins wherever this page says something else. Keep this page only as history.

Reviewed messages 30–42 and tool activity from the previous shell and Posts chat.
The working tree was clean on `main` at `c68f86f`, matching `origin/main`.
The earlier Posts and wide-controls worktrees were already merged. There was no
separate worktree or branch for the chat and no unmerged change to recover.
The stop and handover request was sent to the earlier chat. The connector did
not confirm receipt, and the transcript showed no work after the final reply.

Rebuilt the fixtures package from `main` and compared 91 files byte for byte
with production. They matched. Production was serving the web source from
`6227e23` through deployment `dpl_ATnqVvpQCTpVwjMiR67qoijukXTv`, with no Vercel build.

The retained baseline has the discovery feed, shared composer and plus buttons
on Posts and own-profile Posts, and post-specific links that open the own-profile
Posts tab, including the comment notification. It also has People grid-only,
two-column Events and Spaces from 900 px, the 720 px Posts list, the 1280 px grid
cap, the 12 px shared gap, hover transitions, wide maps, highlighted search,
and corner controls with soft gradients. The latest-post correction changes
what appears under the composer and where publishing leaves the user.
