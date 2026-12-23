import { expect, test } from "@playwright/test";
import { overflowAccount, textOverflow } from "../../src/lib/text-overflow";
import type { BufferChannel } from "../../src/lib/crosspost";

const channel = (id: string, service: string, name: string): BufferChannel => ({ id, organization_id: "o", service, name, supported: true });
const sky = channel("sky", "bluesky", "ada.example.org");
const masto = channel("masto", "mastodon", "Ada on Mastodon");

test("the mark starts at the lowest limit that is exceeded and names that account", () => {
  const problems = {
    sky: [{ level: "block" as const, text: "", constraint: "text" as const, over_from: 300, over_by: 88, limit: 300 }],
    masto: [{ level: "block" as const, text: "", constraint: "text" as const, over_from: 500, over_by: 12, limit: 500 }],
  };
  const found = textOverflow([masto, sky], ["sky", "masto"], problems);
  expect(found).toMatchObject({ from: 300, overBy: 88, limit: 300 });
  expect(overflowAccount(found!.channel)).toBe("Bluesky (ada.example.org)");
  // An account left out of this post doesn't mark anything.
  expect(textOverflow([masto, sky], ["masto"], problems)?.from).toBe(500);
  expect(textOverflow([masto, sky], [], problems)).toBeNull();
});
