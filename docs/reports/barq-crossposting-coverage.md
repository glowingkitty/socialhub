# BARQ profile links and publishing coverage

Checked 11 December 2026. BARQ's public web app lists social network types on profiles. A link or verified handle does not imply a cross-posting feature. The web profile enumeration includes Bluesky, DeviantArt, Discord, Fur Affinity, Instagram, Last.fm, Mastodon, Steam, Telegram, Twitter, Twitter AD and VRChat. The site assets also have a Patreon entry, but the profile enumeration does not expose it. [BARQ](https://barq.app/) · [Public web app](https://web.barq.app/) · [Profile type enumeration in the shipped bundle](https://web.barq.app/static/js/index.6b0979c1.js)

| BARQ network | SocialHub coverage and constraints |
| --- | --- |
| Bluesky, Mastodon, X (Twitter), X AD | Available through Buffer. X AD is a second X account, so connect it as a separate channel and choose it explicitly. Platform and Buffer content rules apply. |
| Instagram | Available through Buffer. Use a photo or video. Publishing to personal profiles can require a reminder and manual completion in Buffer. |
| Discord | Direct publishing is technically feasible to a managed channel through an incoming webhook. It does not publish to a personal profile. It needs a channel webhook setup and separate immediate-send behavior. [Discord webhook documentation](https://docs.discord.com/developers/resources/webhook) |
| Telegram | Direct publishing is technically feasible to a channel where a bot has posting rights. It does not publish as the person's account. It needs a bot token, channel association and separate caption/media rules. [Telegram Bot API](https://core.telegram.org/bots/api) |
| DeviantArt | OAuth and Sta.sh offer an artwork submission workflow. It needs a registered developer app, explicit artist authorization and inputs for a supported submission, so a generic post toggle cannot cover it alone. [DeviantArt developer setup](https://deviantart.readme.io/docs/getting-started) |
| Fur Affinity | No official public submission API verified. |
| Last.fm, Steam, VRChat | No documented public API verified for publishing an equivalent text and media post to a personal feed. Last.fm scrobbling is music activity rather than general publishing. |
| Patreon (asset entry only) | Its public API documents reading posts and management of webhooks. No post creation endpoint verified. [Patreon API](https://docs.patreon.com/) |

Every confirmed overlap between BARQ profile types and Buffer's publishing API is already available in SocialHub. The multi-account change exposes those destinations from each connected account in the same public audience sheet. This pass does not add direct Discord, Telegram or DeviantArt integrations. [Buffer publishing destinations and format requirements](https://developers.buffer.com/guides/integrations/mcp.html)
