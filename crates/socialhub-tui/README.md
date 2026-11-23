# socialhub-tui

Terminal client for SocialHub. It mirrors the web app (`frontend/`) as closely as a terminal
allows and runs on the shared Rust client core (`socialhub-client-core`), the same core the
CLI uses and the web (WASM) and Apple apps will use. The TUI is presentation only. Crypto,
contact sync, audience grants, key rotation, pagination, pairing and list grouping are core
calls. Its second job is testing with real data: load thousands of encrypted posts from
1,000+ contacts against a local server and see where the time goes.

```sh
cargo run --release -p socialhub-tui -- --demo            # offline fixtures, no server
cargo run --release -p socialhub-tui -- --api-url http://localhost:8017 --debug
```

The device journal is shared with the CLI (`--session`, default `.local/client/default.json`,
or `SOCIALHUB_SESSION`). The first start shows Log in / Sign up / Pair this device. Pairing
shows the approval link, a match code and a QR code. Later starts ask for the journal password.
Other options: `--palette terracotta|lagoon|orchid`, `--dark`, `--city Berlin` (what "nearby"
means), `--utc-offset <minutes>`, `--page-size 1..100`.

## Screens

These follow the web layout:

- **Top bar:** settings and search on the left, your profile on the right.
- **Content:** grouped card lists with kicker and city headings. On terminals at least 100
  columns wide, the list and the detail sit side by side.
- **Bottom:** the navigation pill with the add (+) button.

| Section | What it shows |
|---|---|
| People | Saved (encrypted) contacts merged with SocialHub connections, grouped "Close friends nearby · Berlin", "People you've met nearby · Berlin", then cities further out, then "Location not shared". Profile: Follow \| Message \| Met/Close ▾ for members, Invite \| Message \| Met/Close ▾ for saved contacts, plus About (where you met, home cities, linked accounts, sync state) and their posts. |
| Add contact (`a`/`+`) | Paste a link or type `platform:handle`. The core link parser detects the platform as you type. Then name, where you met, home cities (`;`-separated), phone, and Met/Close friend. The contact is saved encrypted in the journal first, then synced. |
| Posts | Paged feed with infinite scroll, grouped by place and relationship (or by time with `s`). Shows audience (Public / Met / Close friends), location label, likes and comments. Posts that can't be decrypted stay visible and say why. New post (`n`) takes an audience and a city or `Label @ lat,lon` location. |
| Events / Spaces | Grouped lists and details; going (`g`), save (`v`). |
| Chats | Grouped like the web ("Recent chats from the past week", "Chats from the last month…"). History and sending are end-to-end encrypted with MLS through the core. |

## Keys

The help overlay (`?` or `F1`) lists them all.

- **Navigate:**
  - `1`–`5` or `Tab`/`Shift+Tab`: switch section.
  - Arrows or `hjkl`: move.
  - `Enter`/`Esc`: open/back.
  - `/`: search the current list.
  - `r`: reload (contacts also sync).
- **Look:** `p` switches palette, `t` switches light/dark.
- **Debug:** `D` or `F12` toggles the debug panel.
- **Typing:** `Enter` sends, `Alt+Enter` starts a new line.
- **Quit:** `q` or `Ctrl+Q`.

## Debug panel

The panel shows:

- Totals: requests, bytes and network time.
- Feed stats: posts, pages, unreadable.
- Per job: total, network and local time, requests, items, and decrypt time per item.
- The slowest routes, from the core's `instrument::Counting` transport.

## Real-data testing (local development server only)

```sh
# Server: development mode with the development mailbox (see .env.example).
SOCIALHUB_SEED_PASSWORD='…' socialhub-tui --api-url http://localhost:8017 \
  --session .local/client/seed.json seed --contacts 1000 --address-book 200 \
  --posts-per-contact 5 --rotations 25 --mailbox <server cwd>/.local/development-mailbox
SOCIALHUB_SEED_PASSWORD='…' socialhub-tui --session .local/client/seed.json bench
socialhub-tui --api-url http://localhost:8017 --session .local/client/seed.json --debug
```

`seed` refuses any non-local server. It creates, through the core:

- A viewer account, whose journal it writes to `--session`.
- 1,000 member accounts, connected to the viewer; every 8th is a close friend both ways.
- Public, met and close-friends posts, most with a city or place label in the encrypted payload.
- Key rotations: a member ends another connection, so their next posts use a new epoch.
- Comments and likes.
- The viewer's encrypted contact book: all members plus address-book-only people with Signal
  numbers.
- MLS chats, events and spaces.

`bench` unlocks the journal, syncs contacts and pages through the whole feed. It prints
fetch and open times per page, unreadable posts, and requests per route as JSON. Results
are in [docs/reports/tui-real-data.md](../../docs/reports/tui-real-data.md).

## Structure

The structure follows the OpenMates TUI (ratatui 0.30, crossterm 0.29):

| File | Role |
|---|---|
| `app.rs` | `Ui` state and key handling. It does no I/O: keys and replies return `Effect`s. |
| `worker.rs` | The thread that owns the core `Client` and the journal lock, and times every job. |
| `view.rs` | Rendering. |
| `theme.rs` | The web palettes, truecolor with a 256-colour fallback; `NO_COLOR` is respected. |
| `model.rs` | Core JSON → display rows. |
| `demo.rs` | The offline backend. |
| `seed.rs` | The `seed` and `bench` commands. |
| `tests.rs` | Screen tests (`TestBackend`) driven by key events; they run in E2B (`scripts/e2b.sh rust-test`). |
