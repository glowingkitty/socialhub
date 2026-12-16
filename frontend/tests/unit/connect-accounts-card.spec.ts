/** Who sees the Posts connect card (lib/connect-accounts-card.ts). Native: ConnectAccountsCardTests. */
import { expect, test } from "@playwright/test";
import { CONNECT_CARD_SERVICES, hasBufferAccount, showConnectCard } from "../../src/lib/connect-accounts-card-rules";

const none = { connected: false };
const buffer = { connected: true, accounts: [{ id: "a", key_hint: "1234", provider: "buffer" as const }] };
const direct = { connected: true, accounts: [{ id: "d", key_hint: "1234", provider: "discord" as const }] };

test("shows only to an account without Buffer that hasn't closed it", () => {
  expect(showConnectCard({ account: true, view: none, dismissed: false })).toBe(true);
  expect(showConnectCard({ account: true, view: direct, dismissed: false })).toBe(true);
  expect(showConnectCard({ account: true, view: buffer, dismissed: false })).toBe(false);
  expect(showConnectCard({ account: true, view: none, dismissed: true })).toBe(false);
  expect(showConnectCard({ account: false, view: none, dismissed: false })).toBe(false);
});

test("stays hidden while the connection or the choice is unknown", () => {
  expect(showConnectCard({ account: true, view: null, dismissed: false })).toBe(false);
  expect(showConnectCard({ account: true, view: none, dismissed: null })).toBe(false);
});

test("a connection without an account list counts as Buffer", () => {
  expect(hasBufferAccount({ connected: true })).toBe(true);
});

test("lists the networks Buffer posts to, not the direct ones", () => {
  expect(CONNECT_CARD_SERVICES).not.toContain("discord");
  expect(CONNECT_CARD_SERVICES).not.toContain("telegram");
  expect(CONNECT_CARD_SERVICES).toHaveLength(7);
});
