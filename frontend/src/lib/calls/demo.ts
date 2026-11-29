/**
 * The demo's calls: simulated in this browser (no microphone, nothing sent). The person
 * "answers" after a moment, the call runs with a security code, and hanging up leaves the same
 * history line an account's call does. `?call=incoming` (or `simulateIncomingCall`) shows the
 * incoming call sheet for the open chat.
 */
import { demo, saveDemo } from "#lib/demo";
import { calls, type CallEnd, type CallEngine, type CallView } from "./state";
import type { CallRecord } from "#lib/types";
import { endTone, startTone, stopTone } from "./ringtone";

/** A fixed, plausible code for the demo (the real one comes from the call's keys). */
const DEMO_CODE = { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] };
const ANSWER_MS = Number(import.meta.env.VITE_SOCIALHUB_DEMO_CALL_ANSWER_MS) || 2400;
const RING_MS = 1000;

function callLine(media: "audio", outcome: string, seconds: number) {
  const time = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  if (outcome === "completed") return `Voice call · ${time}`;
  if (outcome === "declined") return "Declined voice call";
  if (outcome === "cancelled") return "Cancelled voice call";
  return media === "audio" ? "Missed voice call" : "Missed call";
}

export function createDemoCallEngine(): CallEngine & { incoming(chatId: string): void } {
  let timers: ReturnType<typeof setTimeout>[] = [];
  const clear = () => {
    timers.forEach(clearTimeout);
    timers = [];
  };
  const later = (ms: number, run: () => void) => timers.push(setTimeout(run, ms));

  function view(chatId: string, direction: CallView["direction"], phase: CallView["phase"]): CallView | null {
    const chat = demo.conversations.find((c) => c.id === chatId);
    if (!chat || chat.group) return null;
    return {
      id: `demo-call-${Date.now()}`, chatId, personId: chat.personIds[0], title: chat.title, direction, media: "audio",
      phase, startedAt: null, muted: false, relayed: null, code: null, ended: null, demo: true,
    };
  }
  function record(call: CallView, outcome: string, seconds: number) {
    const chat = demo.conversations.find((c) => c.id === call.chatId);
    if (!chat) return;
    const now = new Date();
    chat.messages.push({
      id: `call-${call.id}`,
      authorId: call.direction === "outgoing" ? "me" : call.personId,
      text: callLine("audio", outcome, seconds),
      time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
      sentAt: now.toISOString(),
      call: { media: "audio", outcome: outcome as CallRecord["outcome"], seconds, outgoing: call.direction === "outgoing" },
    });
    saveDemo();
  }
  function finish(reason: CallEnd) {
    const call = calls.current;
    if (!call || call.phase === "ended") return;
    clear();
    const seconds = call.startedAt ? Math.round((Date.now() - call.startedAt) / 1000) : 0;
    const wasActive = call.phase === "active";
    call.phase = "ended";
    call.ended = reason;
    endTone();
    record(call, wasActive ? "completed" : reason, wasActive ? seconds : 0);
    later(2500, () => {
      if (calls.current?.id === call.id) calls.current = null;
      calls.minimized = false;
    });
  }
  function connect() {
    const call = calls.current;
    if (!call) return;
    stopTone();
    call.phase = "connecting";
    later(600, () => {
      if (!calls.current || calls.current.phase !== "connecting") return;
      calls.current.phase = "active";
      calls.current.startedAt = Date.now();
      calls.current.code = DEMO_CODE;
      calls.current.relayed = calls.alwaysRelay;
    });
  }
  return {
    async start(chatId) {
      const call = view(chatId, "outgoing", "calling");
      if (!call) return;
      clear();
      calls.current = call;
      calls.minimized = false;
      later(RING_MS, () => {
        if (calls.current?.phase !== "calling") return;
        calls.current.phase = "ringing";
        startTone("ringback");
      });
      later(ANSWER_MS, () => {
        if (calls.current?.phase === "ringing" || calls.current?.phase === "calling") connect();
      });
    },
    incoming(chatId) {
      if (calls.current && calls.current.phase !== "ended") return;
      const call = view(chatId, "incoming", "incoming");
      if (!call) return;
      clear();
      calls.current = call;
      calls.minimized = false;
      startTone("ring");
      later(45_000, () => finish("missed"));
    },
    async accept() {
      if (calls.current?.phase !== "incoming") return;
      clear();
      connect();
    },
    async decline() {
      if (calls.current?.phase === "incoming") finish("declined");
    },
    async hangUp() {
      const call = calls.current;
      if (!call) return;
      if (call.phase === "ended") {
        calls.current = null;
        return;
      }
      finish(call.phase === "active" ? "completed" : call.phase === "incoming" ? "declined" : "cancelled");
    },
    setMuted() {
      /* Nothing is recorded in the demo. */
    },
  };
}
