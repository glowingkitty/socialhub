---
name: figma-reference
description: Resolve an exact Figma frame and inspect visual evidence before implementing SocialHub UI from a design reference.
---

# Figma reference

The refined design in `docs/ui/refined/README.md` is binding and replaces the older Figma frames. Use
this skill only when Marco names a Figma frame that is newer than 25 Dec 2026.

Adapted from OpenMates `.claude/skills/figma-reference/SKILL.md` (read
2026-10-19). Retains exact-node selection, design interpretation, privacy, and
visual comparison; omits OpenMates private index scripts and Apple parity.

1. Use the supplied Figma URL's file key and node ID. If only a broad description is available, search accessible design metadata and identify the exact frame; ask for a link only when the target cannot be established reliably.
2. Use the available Figma integration to inspect that exact node and obtain a reference PNG. Load any required Figma tool skills before calling their tools. Never claim visual alignment from node JSON alone.
3. Display the reference image before editing the target screen. Save local references and rendered comparison evidence under `frontend/test-results/figma/<slug>/`; keep private material out of git.
4. Inspect the current implementation and rendered state. Write a compact brief: target frame and size, exact or directional scope, reusable components/tokens, accepted differences, and evidence locations. A polished concept is not automatically the current product specification.
5. Implement the requested hierarchy, grouping, copy, states, and responsive behavior while preserving existing functionality outside scope. Use SocialHub tokens; do not claim automatic token parity.
6. Follow `verify-component-preview`, then `verify-ui-change`. Compare the requested visual aspects using both reference and rendered evidence, and report accepted differences explicitly.

Never print tokens or commit private design exports. On `403`, check integration
access without exposing credentials. On `429`, respect `Retry-After` and use a
known cached export with its timestamp. Report unavailable evidence and do not
invent unseen layout details.

## Layout is structural (moved from AGENTS.md)

Figma layout is structural: preserve oversized shapes beyond frame edges, overlaps, framing, content order and relative screen positions. Color/style exploration must not add hero copy, marketing sections, default toolbars, or new card content. Verify reference and rendered images together plus key geometry before claiming alignment.
