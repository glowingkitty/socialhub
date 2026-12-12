import { expect, test } from "@playwright/test";
import { needsShowMore, sharedFromLink, sharedFromWire, wireShared } from "../../src/lib/shared-item-wire";

const origin = "https://app.example.org";

test("a shared post's wire form round-trips and private posts lose their content", () => {
  const item = { kind: "post" as const, id: "post-1", audience: "public" as const, author: "Ana", authorId: "acct_1",
    createdAt: "2026-12-12T10:00:00Z", text: "Lake", location: "Lisbon", mediaCount: 3, mediaKind: "video" as const, ai: true };
  expect(sharedFromWire(wireShared(item))).toEqual(item);
  const close = sharedFromWire({ kind: "post", id: "p", audience: "close", author: "Ana", text: "secret", location: "Home", media_count: 2, ai: true });
  expect(close).toEqual({ kind: "post", id: "p", audience: "close", author: "Ana" });
});

test("malformed references are dropped, gatherings keep their snapshot", () => {
  expect(sharedFromWire(null)).toBeUndefined();
  expect(sharedFromWire({ kind: "post", id: "bad id", audience: "public" })).toBeUndefined();
  expect(sharedFromWire({ kind: "post", id: "p", audience: "everyone" })).toBeUndefined();
  expect(sharedFromWire({ kind: "person", id: "p" })).toBeUndefined();
  expect(sharedFromWire({ kind: "space", id: "sp-1", name: "Garden", starts_at: "2026", area: "Mitte" }))
    .toEqual({ kind: "space", id: "sp-1", name: "Garden", area: "Mitte" });
  expect(sharedFromWire({ kind: "post", id: "p", audience: "public", media_count: 900 })).toMatchObject({ mediaCount: 50 });
});

test("a bare link of this app to a post, event, space or project becomes a reference", () => {
  expect(sharedFromLink(`${origin}/p/craft-night`, origin)).toEqual({ kind: "post", id: "craft-night", audience: "public" });
  expect(sharedFromLink(` ${origin}/?panel=event:ev-1#events `, origin)).toEqual({ kind: "event", id: "ev-1" });
  expect(sharedFromLink(`${origin}/?panel=project:pr-1`, origin)).toEqual({ kind: "project", id: "pr-1" });
  expect(sharedFromLink(`${origin}/?panel=space:sp-1#events`, origin)).toBeUndefined();
  expect(sharedFromLink(`https://other.example/p/craft-night`, origin)).toBeUndefined();
  expect(sharedFromLink(`look ${origin}/p/craft-night`, origin)).toBeUndefined();
  expect(sharedFromLink(`${origin}/p/craft-night?x=1`, origin)).toBeUndefined();
  expect(sharedFromLink("not a link", origin)).toBeUndefined();
});

test("Show more appears for long or many-line text", () => {
  expect(needsShowMore("short")).toBe(false);
  expect(needsShowMore("a\nb\nc\nd")).toBe(false);
  expect(needsShowMore("a\nb\nc\nd\ne")).toBe(true);
  expect(needsShowMore("x".repeat(200))).toBe(true);
});
