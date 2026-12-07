**DRAFT for legal review. Not legal advice. Internal.**

Version: 2026-12-07-draft

# Runbook: removal orders for terrorist content (one hour)

Regulation (EU) 2021/784 on addressing the dissemination of terrorist content online (TCO). A competent authority of an EU member state can order us to remove terrorist content or disable access to it **in all member states within one hour of receiving the order** (Art. 3(3)). Orders arrive at the contact point in [authorities.md](authorities.md).

Only public content can be the subject of an order in practice: chats and private posts are end-to-end encrypted and we can't see them.

## 1. Receive (minute 0)

- Note the time the order arrived. The hour starts then.
- The order uses the template in Annex I of the regulation: issuing authority, reference, reasons, the exact URL or other identifier of the content, how to challenge it, and the date and time it was issued, with an electronic signature.
- If it is the first order we ever receive from that authority, the authority must have sent us information on procedures and deadlines at least 12 hours earlier (Art. 3(2)), unless it is an emergency.

## 2. Verify the issuer (minutes 0 to 10)

- Check that the authority is on the European Commission's public list of competent authorities under Art. 12 (search "TCO competent authorities list").
- Check the signature and that the order came from the authority's official channel. When in doubt, call the authority's published number; do not use contact details from the order itself.
- If the order is incomplete or has an obvious error so that we can't act on it (for example, no identifier), tell the issuing authority at once using Annex III and ask for clarification (Art. 3(8)). The hour then starts when the clarification arrives.
- If we can't comply because of force majeure or a technical impossibility not caused by us, tell the authority at once using Annex III (Art. 3(7)).

## 3. Remove or disable (by minute 60)

Find the post or account id from the URL in the order (a post link is `/posts/<id>`, a profile `/@username`). Then, on the server:

```sh
export SOCIALHUB_OPERATOR="<your name>"
# One or more posts or comments:
socialhub-server legal removal-order --order "<order reference>" --issuer "<authority>" --post <post id> [--post <id> …]
# A whole account (suspends it until a person reviews it and removes all its public posts):
socialhub-server legal removal-order --order "<order reference>" --issuer "<authority>" --account <id or username>
# If the authority asks us not to tell the person yet (Art. 11(3)), add --confidential.
```

The command removes the posts at once (they disappear for everyone; the author sees a statement of reasons), records the order in the moderator audit log and counts it for the transparency report. Art. 6 requires us to preserve removed content and related data for six months (for review, complaints and investigations): the command also sets a 183-day legal hold on each author ([data-requests.md](data-requests.md) "Preservation"), so the removed posts stay hidden on the server even if the author deletes them or the account. Then they follow the normal retention.

Check: open the URL from the order logged out. It must show nothing.

## 4. Record and answer the authority (right after)

- Reply to the issuing authority with Annex II (feedback on removal): the time of removal and what was removed.
- `socialhub-server legal audit --limit 5` shows the audit row with the time.
- Keep the order email in the legal mailbox (it is the record of the order).

## 5. Tell the person (unless the authority says not to)

- Without `--confidential`, the author sees on their post: "Removed after a removal order from a public authority under EU Regulation 2021/784 (terrorist content online). You can ask us for a copy of the order and challenge it before a court of the country that issued it."
- If the person asks, send them a copy of the order (Art. 11(2)).
- With `--confidential`, the author sees only a generic reason. The authority may ask for this for up to six weeks, renewable for another six (Art. 11(3)). When that ends, tell the person by email and send the order on request.

## 6. Complaints and appeals

- The person can challenge the order in the courts of the member state that issued it (Art. 9). We can challenge it too.
- The person can also send a complaint to us (Art. 10): the in-app Appeal on the post, or the contact address. We answer within two weeks. If the order is annulled, restore the post with `socialhub-server moderation decide <post id> allow --reason "order <ref> annulled"` and lift a suspension with `socialhub-server moderation lift <account> --reason "…"`.

## Other duties under the TCO Regulation

- If we were exposed to terrorist content (an authority decides that, Art. 5(4)), we must take specific measures and report on them. None so far.
- We publish a yearly transparency report on our action against terrorist content if we took action in that year (Art. 7). The removal orders are counted by `socialhub-server legal transparency`.
- Penalties for systematic or persistent failure to remove within an hour can reach 4% of turnover. Keep the contact point reachable.
