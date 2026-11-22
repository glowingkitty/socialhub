---
name: verify-ui-change
description: Verify material SocialHub UI appearance, interactions, and responsive flows locally with exact-source checks and Playwright proof.
---

# Verify UI change

Adapted from OpenMates `.claude/skills/verify-ui-change/SKILL.md` (read
2026-10-19). Preserves component-first verification, exact-source evidence, real
browser checks, and reviewed media. Replaces OpenMates session/CI/deployment and
Apple parity workflows with local Vite commands.

Use when accepted work changes visible UI, interaction, responsive behavior, or
browser tests. Mechanical refactors with unchanged behavior do not automatically
require new browser specs.

1. Identify changed behavior, relevant specs, and source revision plus any local changes. Ensure evidence corresponds to the current candidate; rerun affected checks after fixes.
2. For materially changed components, complete `verify-component-preview` before broader flows. Reuse coverage where it verifies the actual behavior.
3. Run the local checks from the repository root, then push and let GitHub CI run the
   component and flow suites (never run them on the dev server; AGENTS.md "Testing and CI"):

   ```bash
   pnpm --dir frontend check
   pnpm --dir frontend build
   pnpm --dir frontend proof
   git push && scripts/ci-watch.sh   # ci-watch in the background; quote its CI line
   ```

   While debugging, run at most one targeted spec locally
   (`npx playwright test tests/flows/x.spec.ts -g "case" --project=phone`).

4. Verify affected full-page flows with real clicks and keyboard input at phone `390x844` and laptop `1440x900`. Assert the resulting state; inspect browser errors and layout/overflow problems. Use deterministic local fixture data rather than external services for this frontend foundation.
5. Review generated video frames and matching WebVTT cues using `create-demo-video`. Fix objective defects and rerun affected verification. Queued, skipped, stale, or unreviewed results are not a pass.
6. Return a concise note listing source state, checks and results, latest relevant media/captions, accepted visual differences, and unresolved blockers or missing artifacts. Do not imply a deployment occurred.

Local browser verification needs no deployment, shared account, or OpenMates
backend/CLI. Never enable Vercel Turbo machines or paid build resources. Broaden
tests only for changed behavior, failures, or unresolved risks.
