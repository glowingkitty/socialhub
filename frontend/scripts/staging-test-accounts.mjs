/**
 * Test accounts on staging for Playwright and Node scripts (docs/specs/test-accounts.md).
 *
 *   import { markTestAccounts, trackTestAccount } from "./staging-test-accounts.mjs";
 *   await markTestAccounts(context);              // before the app loads: guests/signups are test accounts
 *   trackTestAccount(emailOrAccountId);           // erased when the process exits, also on failure
 *
 * Erasure runs `scripts/staging-test-accounts.sh erase` (full account erasure). Anything a run
 * misses is erased by the server's worker a day later.
 *
 * Shared servers honour the marker only with their secret (owner, 6 Dec 2026): export it first,
 * without printing it: `export SOCIALHUB_TEST_ACCOUNT_SECRET="$(scripts/staging-test-accounts.sh secret)"`.
 * Without it the marker is `1`, which only development and E2B servers accept.
 */
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../../scripts/staging-test-accounts.sh", import.meta.url));
/** The marker value: the server's secret when set, else `1` (development servers only). */
export const TEST_ACCOUNT_VALUE = process.env.SOCIALHUB_TEST_ACCOUNT_SECRET || "1";
/** For direct API calls that create accounts (signup, guest registration). */
export const TEST_ACCOUNT_HEADERS = { "X-SocialHub-Test-Account": TEST_ACCOUNT_VALUE };

/** Make every account this browser context creates a test account. */
export async function markTestAccounts(context) {
  await context.addInitScript((value) => localStorage.setItem("socialhub-test-account", value), TEST_ACCOUNT_VALUE);
}

const tracked = new Set();
let registered = false;
export function eraseTrackedTestAccounts() {
  if (!tracked.size) return;
  const accounts = [...tracked];
  tracked.clear();
  try {
    execFileSync(script, ["erase", ...accounts], { stdio: ["ignore", "ignore", "inherit"] });
  } catch {
    console.error(`could not erase ${accounts.length} test account(s); the daily sweep will`);
  }
}
/** Erase this account (email or id) when the process ends, however it ends. */
export function trackTestAccount(account) {
  tracked.add(account);
  if (registered) return;
  registered = true;
  process.on("exit", eraseTrackedTestAccounts);
  for (const signal of ["SIGINT", "SIGTERM"]) {
    process.on(signal, () => process.exit(130));
  }
  process.on("uncaughtException", (error) => {
    console.error(error);
    process.exit(1);
  });
}
