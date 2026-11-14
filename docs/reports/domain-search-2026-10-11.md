# SocialHub domain check

**Naming update:** Available domains here do not establish that **SocialHub** is a good launch brand. A later [name assessment](name-assessment-2026-10-11.md) recommends choosing a more distinctive outward-facing name because of established exact-name software and app-store uses.

Checked 2026-10-11, first around 08:23 UTC and refreshed with OpenMates CLI around 08:50, 09:01 and 09:14 UTC, EUR pricing with German tax context. This is a read-only availability snapshot, not a reservation or purchase recommendation.

The initial `openmates apps hosting search_domains` CLI attempts returned HTTP 502, and the dev `/health` endpoint also returned HTTP 502. A later CLI retry succeeded. Its exact-name checks are the primary source for the rows marked **CLI** below. Earlier rows marked **Gandi direct** used Gandi's anonymous exact-name lookup as a fallback, following [OpenMates' Gandi research](/home/superdev/projects/OpenMates/docs/apis/gandi.md). The shop endpoint is undocumented; all statuses and quotes must be rechecked at checkout. The CLI's broad `socialhub` query also generated many irrelevant suggestions, so the shortlist uses exact-name checks.

| Domain | Source | Lookup status | First registration year, incl. DE tax | First renewal year, incl. DE tax |
| --- | --- | --- | ---: | ---: |
| `socialhub.app` | CLI | Unavailable | — | — |
| `socialhubapp.com` | CLI | Unavailable | — | — |
| `socialhubapp.org` | CLI | Unavailable | — | — |
| `socialhubapp.app` | CLI | Available | €10.70 | €47.60 |
| `socialhubapp.eu` | CLI | Available, discounted first year | €4.75 | €35.70 |
| `socialhubapp.social` | CLI | Available | €45.59 | €95.20 |
| `socialhubapp.net` | CLI | Available | €14.27 | €47.60 |
| `socialhubapp.de` | CLI | Available | €7.13 | €38.06 |
| `socialhubapp.io` | CLI | Available | €34.50 | €77.34 |
| `socialhub-app.com` | CLI | Available | €13.09 | €38.06 |
| `socialhub-app.org` | CLI | Available | €9.51 | €38.06 |
| `thesocialhub.com` | CLI | Unavailable | — | — |
| `thesocialhub.org` | CLI | Unavailable | — | — |
| `thesocialhub.app` | CLI | Unavailable | — | — |
| `thesocialhub.eu` | CLI | Unavailable | — | — |
| `thesocialhub.social` | CLI | Unavailable | — | — |
| `social-hub.app` | CLI | Unavailable | — | — |
| `mysocialhub.com` | CLI | Unavailable | — | — |
| `joinsocialhub.app` | CLI | Unavailable | — | — |
| `socialhubconnect.app` | CLI | Available | €10.70 | €47.60 |
| `socialhubfriends.app` | CLI | Available | €10.70 | €47.60 |
| `socialhubpeople.app` | CLI | Available | €10.70 | €47.60 |
| `socialhubplace.app` | CLI | Available | €10.70 | €47.60 |
| `socialhubworld.app` | CLI | Available | €10.70 | €47.60 |
| `socialhub.group` | CLI | Available, discounted first year | €11.89 | €47.60 |
| `socialhub.place` | CLI | Available | €23.95 | €59.50 |
| `socialhub.today` | CLI | Available | €28.46 | €59.50 |
| `socialhub.city` | CLI | Available | €29.87 | €71.40 |
| `socialhub.earth` | CLI | Available | €30.89 | €71.40 |
| `socialhub.chat` | CLI | Available | €45.59 | €95.20 |
| `socialhub.link` | CLI | Available, premium | €337.32 | €344.46 |
| `socialhubconnect.com` | CLI | Available | €13.09 | €38.06 |
| `socialhubfriends.com` | CLI | Available | €13.09 | €38.06 |
| `socialhubfriends.org` | CLI | Available | €9.51 | €38.06 |
| `socialhubconnect.org` | CLI | Available | €9.51 | €38.06 |
| `socialhubpeople.org` | CLI | Available | €9.51 | €38.06 |
| `socialhubgroup.org` | CLI | Available | €9.51 | €38.06 |
| `socialhubplace.org` | CLI | Available | €9.51 | €38.06 |
| `socialhubfriends.eu` | Gandi direct | Available | €4.75 | €35.70 |
| `socialhubpeople.com` | Gandi direct | Available | €13.09 | €38.06 |
| `socialhubpeople.eu` | Gandi direct | Available | €4.75 | €35.70 |

The OpenMates CLI independently returned `unavailable` for the exact `socialhub.com`, `.org`, `.app`, `.social`, `.eu`, `.de`, `.io`, `.xyz`, `.team`, `.global`, `.live`, `.online` and `.info`. It also returned `unavailable` for `socialhubnow.com`, `socialhubber.com` and `joinsocialhub.com`. Earlier direct Gandi checks additionally returned `unavailable` for `socialhub.net`, `.network`, `.me`, `.space`, `.life`, `.community`, `.club`, `.world`, `.one`, `.co`, `.fun` and `getsocialhub.com`. Gandi returned `error` for `socialhub.friends`, so that name is **unknown**, not confirmed unavailable. The availability of any unchecked name is unknown.

Considering domain fit alone, `socialhub.place` is the broadest exact-word address checked and `socialhubapp.eu` is a lower-cost App-suffixed address. Neither is now recommended as a launch brand/domain until the naming concerns in the [assessment](name-assessment-2026-10-11.md) are resolved. `socialhubapp.com` and `.org` are unavailable; `socialhub-app.com` is an available `.com` with a hyphen. Domain availability does not establish trademark clearance or ownership of social handles. Recheck status and renewal pricing before selecting or buying any name.

The exact `socialhub.app` and checked `thesocialhub` names are unavailable. More significantly for naming, [The Social Hub](https://www.thesocialhub.co/) is an established European hospitality/community brand, and an [official Canadian trademark record](https://ised-isde.canada.ca/cipo/trademark-search/2213058?wbdisable=true) lists online communities and social networking among its services. This is a concrete reason to avoid adopting **The Social Hub** as the product name without proper jurisdiction-specific clearance; the record alone does not decide infringement or availability of **SocialHub**. The available `.app` variants above have longer names and the same quoted `.app` renewal price.

Reproducible CLI shape: `openmates apps hosting search_domains --input '{"requests":[{"query":"socialhub.group","availability":"all"}]}' --json`. Provider lookup format: `https://shop.gandi.net/api/v5/suggest/lookup?search=DOMAIN&currency=EUR&country=DE&grid=A`. Both responses supplied separate create/renew price tiers; the table uses the one-year price including tax. Statuses and prices can change at any time.
