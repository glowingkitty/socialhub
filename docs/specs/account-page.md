# Settings → Account

Name, username, email, the person's data and leaving, on one page (boards PhDPage to PhDDel,
approved by the owner on 1 January 2027). Guests get the same page without username and email.

Web: `frontend/src/lib/components/refined-settings/AccountPages.tsx`. Apple:
`RefinedAccountPages.swift`, `RefinedAllowedPage.swift`. Tests:
`tests/flows/refined-settings/account.spec.ts`, `tests/real/privacy.spec.ts`,
`AccountPagesTests.swift`, `RefinedAccountUITests.swift`.

| Page | What it does |
| --- | --- |
| Your name | Opens the own profile, where the name is edited. |
| Username, Email | [account-changes.md](account-changes.md). The email asks "Confirm it's you" first. |
| Download my data | The export of [privacy.md](privacy.md), put together on the device. |
| What we keep | One line per kind of data: what, why, how long. |
| What you've allowed | Device permissions, and the networks posts also go to. |
| Object, pause or ask | [data-requests-in-app.md](data-requests-in-app.md). |
| Delete account | What goes, what can stay, then DELETE; an account confirms it's them. |

## Facts on "What we keep"

They live in `frontend/src/lib/privacy/kept.ts` and `KeptData.swift`, the same ids in both, and were
checked against `crates/socialhub-server/src/privacy.rs`. Whoever changes a retention time there
changes them in the same commit. Two rules:

- No sentence that isn't true at release, and no claim of full legal compliance.
- Safety copies say "for a limited time" until a fixed number of days holds for every copy.

## Permissions

A web page can ask for a permission, but only the browser can take it back. The switch then says
where. The web has no Contacts row, because browsers have no such permission. On Apple the first tap
asks and later ones open the system's settings.
