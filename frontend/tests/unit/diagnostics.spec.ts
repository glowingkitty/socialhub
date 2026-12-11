import { expect, test } from "@playwright/test";
import { events, redact, requestFields, valueBytes } from "../../src/lib/diagnostics/log";

test("diagnostics filters message and file contents, identifiers, and credentials", () => {
  const values = [
    "private message text", "private.png", "secret file bytes", "data:image/png;base64,abc",
    "contact-id", "contact name", "private key", "Bearer secret", "session=secret",
    { url: "https://example.test/contacts/contact-id", token: "secret" },
  ];
  for (const value of values) expect(redact([1000, events.console, value])).toBeUndefined();
  expect(redact([1000, events.console, 1, "extra"])).toBeUndefined();
  expect(redact([1000, events.console, 1])).toEqual([1000, events.console, 1]);
  expect(requestFields("https://example.test/api/calls/contact-id?key=secret", "https://example.test", 404, 5))
    .toEqual([3, 404, 5]);
  expect(requestFields("https://third-party.test/private.png", "https://example.test", 200, 8)).toBeUndefined();
  expect(valueBytes("private message text")).toBe(20);
});
