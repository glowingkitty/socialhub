# Feed, profiles, chats and People loading

3 December 2026. A fresh Chromium browser context at 390 × 844 opened each staging section three times. Times are from navigation to the first visible card and include loading the app. The preview request is a separate browser resource timing, which may overlap that interval.

| Guest staging view | First visible card | Public preview request | Image requests started by that point |
|---|---:|---:|---:|
| People | 694–958 ms | 22–56 ms | 19–22 |
| Posts | 751–818 ms | 24–91 ms | 25 |

Five direct GETs to the staging preview endpoint took 11–61 ms end to end and returned about 1.4 KB each. The guest feed has no private content to decrypt. The visible card timing includes client startup, fixture population and rendering, so the gap cannot be assigned to any one of them. These measurements cover the staging guest web app. Signed-in traces that split network, verification, decryption, image decoding and rendering, and equivalent traces on a physical Apple device, remain outstanding.

Five GETs to one staging public author's post endpoint returned 168 bytes in 43–79 ms. The guest directory had zero opt-in profiles at the time, so this measures the endpoint without an in-browser profile render. Three separate cold People visits measured 18–39 ms for the first visible sample image's request, 1–43 ms from finding its element until the image was decoded, and 807–1,113 ms from navigation to the first two animation frames after decode. The decode wait can include an in-flight download. The sample image timing does not measure opening an encrypted contact photo.

## What showed from device storage on 3 December

| View | What happens when it opens |
|---|---|
| Posts | The clients request 30 rows, verify and open the page in Rust, then show its text. Both keep loaded data during the session. They fetch the thumb before the feed size and defer full pictures and videos until the viewer opens. The browser keeps session object URLs and the Apple app keeps session media files. A cold launch still requests the feed. |
| Profile posts | Each profile requests its own author page even when some of those posts are already in the feed. Both clients merge by post ID and render what they already have while loading the rest. The guest author endpoint currently provides post text and time. |
| Chats | The clients read the chat list and request details for each chat they have yet to see. Details and group thumbnails stay in memory during the session. The first open of a conversation reads its archive, while later opens incrementally catch up. The encrypted device journal persists chat state. The list still depends on the network to discover its membership at launch. |
| People | The card can show initials or a generated avatar before its photo arrives. Connection photos and group photos have version checks and session caches. Live contact photos load through the encrypted core and reuse a browser object URL or an Apple thumbnail for the session. Browser-local fixture photos have a separate IndexedDB store. |

Relevant paths are [web loading](../../frontend/src/lib/backend/real.ts), [web post media](../../frontend/src/lib/demo-post-store.ts), [Apple feed and media](../../apple/SocialHub/Sources/Features/Posts/PostActions.swift), [Apple chat loading](../../apple/SocialHubKit/Sources/SocialHubKit/LiveSession.swift) and the [Rust author page](../../crates/socialhub-client-core/src/posting.rs).

## Fix order

1. Instrument a cold start, a warm reopen and a scroll to the second screen in both clients. Capture time to first useful content and network, verification and decryption, media fetch and decode, and rendering separately. Compare the same synthetic dataset at 100 and 1,000 people.
2. Show the last successfully verified feed, author page and chat list immediately from the encrypted core journal. Refresh in the background. Keep account isolation, stale access grants, blocked senders, sign-out and deletions in the cache invalidation design.
3. Return enough chat metadata in the list response to display unknown chats without one successive request per chat. Fetch chat transcripts only when opened and page the initial archive read where projection and history rules allow it.
4. Prioritize visible thumbnails and a small lookahead. Both clients already request thumbnails ahead of full media, but can queue work for an entire result page before the first screen finishes. Keep the existing Next and Show more behavior and measure memory and requests while scrolling.
5. After the above measurements, decide whether more verification or decoding work needs to move off the UI thread, and whether the native lists need tighter virtualization. Web cryptography already runs in a worker. Apple uses its native core bridge and already defers full-size media.

The small changes in this pass avoid repeated chat lookups when adding waiting timestamps and deduplicate author and audience IDs before the server’s page lookups. The encrypted cache and batched chat API are separate changes that need approval.

## Public posts follow-up, 4 December 2026

The guest feed projection had omitted public avatar versions, post locations and attachment
descriptors. The public feed and author feed now include those fields. Guests fetch public
avatars directly, and the public video route serves authenticated byte ranges from the published
attachment. The December 1 embroidery clip is 19,859,755 bytes for 6.1 seconds. Chromium and
WebKit played it with the updated staging web app. A 64-byte range returned exactly 64 bytes.

Both clients restrict autoplay to visible cards and play one muted video at a time. Private
videos still download and decrypt on the viewing device when playback is requested. The
3 December cold-start timings predate these changes. Private feed latency on physical Apple
devices still needs a measured breakdown.

After the deploy, three cold 390 × 844 browser contexts per engine measured the first real
public post card. Chromium rendered it in 1.05–1.55 s and WebKit in 2.30–3.19 s. The public
preview request took 39–105 ms in Chromium and 68–102 ms in WebKit. In one additional trace
per engine, the browser started that request 581 ms and 793 ms after navigation, respectively.
Those measurements select the first real public card, while the 3 December headline numbers
select the first visible card in the whole section. The results locate part of the wait before
the API request begins and leave the cost of startup and rendering to be measured separately.
