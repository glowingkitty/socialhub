# CI baseline cleanup, 21 December 2026

The browser baseline compares historical main `4879de0e9a2c` with dev `9ba903e97dd3`.
`scripts/ci/web-baseline.json` tracks cases with the same test identity and diagnostic in both
runs. Every case still runs. Tier 2 reports accepted baseline failures separately and blocks
on new failures, changed diagnostics, flakes, incomplete runs, and any Apple, Rust, or CLI error.
The browser allowance expires on 28 December.

| Area | Finding | Check |
|---|---|---|
| Wide profile panel | Six tests waited for controls that the desktop shell hides while a profile is open. They now check that both controls are absent and keep the layout checks for the navigation, add button and detail pane. | All 11 wide-shell cases passed on `429f21617f41`. |
| Scan viewport | Nine cases report document overflow while the scanner's own layout fits. Measure which container moves during an actual scroll in the scanner before changing the expectation. | Reproduced on main and dev. |
| iPhone UI | First 14 shard reports contain 289 failures. Post composer presses target a zero-frame accessibility element in several cases. The Events and Profiles failures also include missing controls. | Apple [run 50743734453](https://github.com/glowingkitty/socialhub/actions/runs/50743734453), still collecting results. |

Use the full-run report and the matching GitHub job or E2B suite log to triage each row in the
baseline. Remove its allowance once the repair passes on the exact candidate. Keep product
defects in the report until the behavior is fixed.
