import { expect, test } from "@playwright/test";
import { networkProfileUrl } from "../../src/lib/network-profile";
import { suggestedTimes } from "../../src/lib/post-schedule";

test("an account's own page comes from its public handle, and only when that is clear", () => {
  const url = (service: string, handle: string | null) => networkProfileUrl({ service, handle });
  expect(url("mastodon", "ada@example.social")).toBe("https://example.social/@ada");
  expect(url("bluesky", "@ada.example.org")).toBe("https://bsky.app/profile/ada.example.org");
  expect(url("instagram", "ada.makes")).toBe("https://www.instagram.com/ada.makes/");
  expect(url("mastodon", "ada")).toBeUndefined();
  expect(url("mastodon", "ada@example.social/evil")).toBeUndefined();
  expect(url("bluesky", "ada/../x?y")).toBeUndefined();
  expect(url("linkedin", "ada-example")).toBeUndefined();
  expect(url("instagram", null)).toBeUndefined();
});

test("Tonight is 20:00, later in the evening 22:00, then no longer offered; Tomorrow is 9:00", () => {
  const at = (hour: number, minute = 0) => suggestedTimes(new Date(2026, 11, 31, hour, minute));
  expect(at(14).tonight).toEqual(new Date(2026, 11, 31, 20));
  expect(at(19, 57).tonight).toEqual(new Date(2026, 11, 31, 22));
  expect(at(22, 30).tonight).toBeNull();
  expect(at(22, 30).tomorrow).toEqual(new Date(2027, 0, 1, 9));
});
