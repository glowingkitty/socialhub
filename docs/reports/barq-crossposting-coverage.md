# BARQ profile links and publishing coverage

Checked 11 December 2026. BARQ's public web app lists social network types on profiles. A link or verified handle does not imply a cross-posting feature. The web profile enumeration includes Bluesky, DeviantArt, Discord, Fur Affinity, Instagram, Last.fm, Mastodon, Steam, Telegram, Twitter, Twitter AD and VRChat. The site assets also have a Patreon entry, but the profile enumeration does not expose it. [BARQ](https://barq.app/) · [Public web app](https://web.barq.app/) · [Profile type enumeration in the shipped bundle](https://web.barq.app/static/js/index.6b0979c1.js)

| BARQ network | SocialHub coverage and constraints |
| --- | --- |
| Bluesky, Mastodon, X (Twitter), X AD | Available through Buffer. X AD is a second X account, so connect it as a separate channel and choose it explicitly. Platform and Buffer content rules apply. |
| Instagram | Available through Buffer. Use a photo or video. Publishing to personal profiles can require a reminder and manual completion in Buffer. |
| Discord | Available directly to a managed channel with an incoming webhook. Immediate delivery only. The webhook cannot publish as your personal profile. [Discord webhook documentation](https://docs.discord.com/developers/resources/webhook) |
| Telegram | Available directly to a channel where a bot has administrator posting rights. Enter the bot token and channel. Immediate delivery only, as the bot, with Telegram caption and attachment limits. [Telegram Bot API](https://core.telegram.org/bots/api) |
| DeviantArt | OAuth and Sta.sh offer an artwork submission workflow. It needs a registered developer app, explicit artist authorization and inputs for a supported submission, so a generic post toggle cannot cover it alone. [DeviantArt developer setup](https://deviantart.readme.io/docs/getting-started) |
| Fur Affinity | No official public submission API verified. Fur Affinity permits some third-party apps under its policy. A supported upload integration would need an approved and reliable interface. [Fur Affinity policy](https://www.furaffinity.net/announcements) |
| Last.fm, Steam, VRChat | No documented public API verified for publishing an equivalent text and media post to a personal feed. Last.fm scrobbling records music activity. VRChat documents limits on acting on a user’s behalf. [Last.fm](https://www.last.fm/api/scrobbling) · [Steamworks](https://partner.steamgames.com/doc/webapi) · [VRChat](https://hello.vrchat.com/creator-guidelines) |
| Patreon (asset entry only) | Its public API documents reading posts and management of webhooks. No post creation endpoint verified. [Patreon API](https://docs.patreon.com/) |

Every confirmed overlap between BARQ profile types and Buffer's publishing API is already available in SocialHub. The multi-account change exposes those destinations from each connected account in the same public audience sheet. Discord and Telegram use their direct APIs. A DeviantArt connector remains open until a registered OAuth client and artwork submission flow are available. [Buffer publishing destinations and format requirements](https://developers.buffer.com/guides/integrations/mcp.html)
