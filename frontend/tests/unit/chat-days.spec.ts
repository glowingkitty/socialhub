import { expect, test } from "@playwright/test";
import { chatRowTime, messageClock, messageDay } from "../../src/lib/message-presentation";

const at = (day: number, hour = 16) => new Date(2026, 11, day, hour, 2).toISOString();
const now = new Date(2026, 11, 25, 9, 0).getTime();

test("a chat names the day above its messages", () => {
  expect(messageDay(at(25, 8), now)).toBe("Today");
  // The calendar day counts, not 24 hours.
  expect(messageDay(at(24, 23), now)).toBe("Yesterday");
  expect(messageDay(at(23), now)).toBe("Wednesday");
  expect(messageDay(at(10), now)).toBe("December 10, 2026");
  expect(messageDay(undefined, now)).toBeUndefined();
  expect(messageDay("nonsense", now)).toBeUndefined();
});

test("bubbles show the clock, rows the clock today and the day before that", () => {
  expect(messageClock({ sentAt: at(10), time: "old" })).toBe(chatRowTime({ sentAt: at(10), time: "old" }, new Date(2026, 11, 10, 20).getTime()));
  expect(messageClock({ time: "09:42" })).toBe("09:42");
  expect(messageClock({ time: "Yesterday" })).toBe("");
  expect(chatRowTime({ sentAt: at(24), time: "" }, now)).toBe("Yesterday");
  expect(chatRowTime({ sentAt: at(10), time: "" }, now)).toBe("12/10/26");
  expect(chatRowTime({ time: "Monday" }, now)).toBe("Monday");
});
