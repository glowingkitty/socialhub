# Swipe back from full-screen pages

Owner request, 12 Dec 2026: from any page opened on top (a chat, a person's profile, a post,
event, community or project), an edge swipe from the left drags the page out with the finger
while the previous page shows behind it, like iOS navigation. Released past the threshold it
goes back, otherwise it snaps back. Before, Apple had only a release-time drag that scroll views
and row swipes took first (nothing happened), and the web had none.

## Shared rule

- Back when released past half the width, or flicked to the right faster than 500 pt/s; never
  when flicked back to the left faster than 300 pt/s.
- The page behind slides in from -30% of the width (parallax) and is dimmed 12% at the start,
  0% at the end. The page in front casts a soft shadow on its left edge.
- Going back uses the real history (Apple: the section's route stack, `AppModel.pop`; web:
  `closePanel`, which follows `history.back()` for in-app entries).
- Numbers: `InteractivePop` (SocialHubKit) and `frontend/src/lib/edge-swipe-geometry.ts`, tested with the
  same cases (`InteractivePopTests`, `tests/unit/edge-swipe.spec.ts`).

## Apple (iPhone; iPad and Mac show pages in the side pane)

`Shell/InteractivePop.swift` attaches a `UIScreenEdgePanGestureRecognizer` (the recognizer the
system navigation uses) as a high-priority gesture over the shell's page stack in `AppShell`.
Scroll views, chat row swipes and swipe-to-reply wait for it to fail, which happens at once for
touches away from the edge, and taps on the back button are unaffected. While swiping, the page
behind is rendered (the previous route, or the section list); the routes are keyed by their
place in the history, so the page behind stays the same view once the top one goes. A committed
swipe finishes the slide, then pops without a second animation. The app keeps its own route
stack instead of `NavigationStack` because the shell owns the top bar, tab bar and side pane.
macOS keeps a drag from the window's left edge.

## Web (phone layout, touch)

`installEdgeSwipeBack` (`product-entry.tsx`) listens for touches that start within 24 px of the
left edge while `#context-pane` is open in the phone layout (up to 899 px wide) and no dialog or
viewer covers it. A mostly horizontal drag moves the pane; vertical drags scroll as before, and
pointer-based gestures underneath never see the swipe. Behind the pane: the section list, or,
when the page was opened from another page, a still copy of that page taken when it was left
(`lib/pane-snapshots.ts`, keyed by the history depth). After a committed swipe `usePaneMotion`
skips its slide-out. In a Safari tab the browser's own edge swipe can take the touch first; it
goes back through the same history entry. The installed app has no browser gesture.

Allowed difference (AGENTS.md, platform conventions: edge-swipe back): the web shows a still copy
of a previous page, Apple the live page.

## Tests

- `frontend/tests/flows/edge-swipe-back.spec.ts` (CDP touch, phone): follows the finger with
  the list behind it, snaps back short of half, goes back past it; vertical drags and drags away
  from the edge do nothing; a chat opened from a profile shows the profile behind it and returns
  to it.
- `DetailNavigationUITests.testEdgeSwipeBackFromAChat`, `testEdgeSwipeBackFromAProfileToItsSection`
  (written, unrun: no Apple tests on the Mac).
