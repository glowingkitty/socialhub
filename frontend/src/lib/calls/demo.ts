/**
 * The demo's calls: simulated in this browser (no microphone or camera, nothing sent). The person
 * "answers" after a moment, the call runs with a security code, and the history gets the same
 * lines an account's call writes ("Voice call started", "Call ended · 4 min 12 s"). Video uses
 * generated canvas streams (demo-media.ts). `?call=incoming&caller=Lena` shows the incoming sheet
 * (`&video=1` a video call, `&screen=1` Lena shares her screen once connected).
 */
import { demo, saveDemo } from "#lib/demo";
import { callLabel, calls, type CallEnd, type CallEngine, type CallMedia, type CallView } from "./state";
import type { CallRecord } from "#lib/types";
import { endTone, startTone, stopTone } from "./ringtone";
import { demoCamera, demoScreen } from "./demo-media";

/** A fixed, plausible code for the demo (the real one comes from the call's keys). */
const DEMO_CODE = { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] };
const ANSWER_MS = Number(import.meta.env.VITE_SOCIALHUB_DEMO_CALL_ANSWER_MS) || 2400;
const RING_MS = 1000;

export function createDemoCallEngine(): CallEngine & { incoming(chatId: string, options?: { video?: boolean; screen?: boolean }): void } {
  let timers: ReturnType<typeof setTimeout>[] = [];
  let remoteScreenOnConnect = false;
  const clear = () => {
    timers.forEach(clearTimeout);
    timers = [];
  };
  const later = (ms: number, run: () => void) => timers.push(setTimeout(run, ms));
  const stop = (stream: MediaStream | null | undefined) => stream?.getTracks().forEach((t) => t.stop());

  function view(chatId: string, direction: CallView["direction"], phase: CallView["phase"], media: CallMedia): CallView | null {
    const chat = demo.conversations.find((c) => c.id === chatId);
    if (!chat || chat.group) return null;
    return {
      id: `demo-call-${Date.now()}`, chatId, personId: chat.personIds[0], title: chat.title, direction, media,
      phase, startedAt: null, muted: false, relayed: null, code: null, ended: null, demo: true,
      camera: false, facing: "user", canSwitch: true, screen: false, remoteCamera: false, remoteScreen: false, remoteMuted: false,
      videoAllowed: true, streams: { local: null, camera: null, screen: null },
    };
  }
  function record(call: CallView, outcome: CallRecord["outcome"], seconds: number) {
    const chat = demo.conversations.find((c) => c.id === call.chatId);
    if (!chat) return;
    const now = new Date();
    chat.messages.push({
      id: `call-${call.id}-${outcome}`,
      authorId: call.direction === "outgoing" ? "me" : call.personId,
      text: callLabel({ media: call.media, outcome, seconds }),
      time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
      sentAt: now.toISOString(),
      call: { media: call.media, outcome, seconds, outgoing: call.direction === "outgoing" },
    });
    saveDemo();
  }
  function finish(reason: CallEnd) {
    const call = calls.current;
    if (!call || call.phase === "ended") return;
    clear();
    const seconds = call.startedAt ? Math.round((Date.now() - call.startedAt) / 1000) : 0;
    const wasActive = call.phase === "active";
    stop(call.streams.local);
    stop(call.streams.camera);
    stop(call.streams.screen);
    call.phase = "ended";
    call.ended = reason;
    call.camera = false;
    call.screen = false;
    call.streams = { local: null, camera: null, screen: null };
    endTone();
    const outcome = (wasActive ? "completed" : ["declined", "missed", "cancelled", "busy"].includes(reason) ? reason : "failed") as CallRecord["outcome"];
    record(call, outcome, wasActive ? seconds : 0);
    later(2500, () => {
      if (calls.current?.id === call.id) calls.current = null;
      calls.minimized = false;
    });
  }
  function connect(withCamera: boolean) {
    const call = calls.current;
    if (!call) return;
    stopTone();
    call.phase = "connecting";
    later(600, () => {
      const c = calls.current;
      if (!c || c.phase !== "connecting") return;
      c.phase = "active";
      c.startedAt = Date.now();
      c.code = DEMO_CODE;
      c.relayed = calls.alwaysRelay;
      record(c, "started", 0);
      if (c.media === "video") {
        c.remoteCamera = true;
        c.streams = { ...c.streams, camera: demoCamera(c.title, 1) };
        if (withCamera) void setCamera(true);
      }
      if (remoteScreenOnConnect) {
        c.remoteScreen = true;
        c.streams = { ...c.streams, screen: demoScreen(`${c.title}’s weekend plan`) };
      }
    });
  }
  async function setCamera(on: boolean) {
    const c = calls.current;
    if (!c || c.phase === "ended") return;
    stop(c.streams.local);
    c.camera = on;
    c.streams = { ...c.streams, local: on ? demoCamera("You", c.facing === "user" ? 2 : 3) : null };
  }
  return {
    async start(chatId, media) {
      const call = view(chatId, "outgoing", "calling", media);
      if (!call) return;
      clear();
      remoteScreenOnConnect = false;
      calls.current = call;
      calls.minimized = false;
      if (media === "video") void setCamera(true);
      later(RING_MS, () => {
        if (calls.current?.phase !== "calling") return;
        calls.current.phase = "ringing";
        startTone("ringback");
      });
      later(ANSWER_MS, () => {
        if (calls.current?.phase === "ringing" || calls.current?.phase === "calling") connect(media === "video");
      });
    },
    incoming(chatId, options = {}) {
      if (calls.current && calls.current.phase !== "ended") return;
      const call = view(chatId, "incoming", "incoming", options.video ? "video" : "audio");
      if (!call) return;
      clear();
      remoteScreenOnConnect = !!options.screen;
      calls.current = call;
      calls.minimized = false;
      startTone("ring");
      later(45_000, () => finish("missed"));
    },
    async accept(video = true) {
      if (calls.current?.phase !== "incoming") return;
      clear();
      connect(video && calls.current.media === "video");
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
    setCamera,
    async switchCamera() {
      const c = calls.current;
      if (!c?.camera) return;
      c.facing = c.facing === "user" ? "environment" : "user";
      await setCamera(true);
    },
    async setScreen(on) {
      const c = calls.current;
      if (!c || c.phase !== "active") return;
      if (!on) {
        c.screen = false;
        return;
      }
      // The demo shares for real (the browser asks which screen); nothing leaves the browser.
      try {
        const stream = await navigator.mediaDevices.getDisplayMedia({ video: true, audio: false });
        const track = stream.getVideoTracks()[0];
        track.onended = () => { if (calls.current) calls.current.screen = false; };
        c.screen = true;
        later(60_000, () => track.stop());
      } catch {
        /* Cancelled in the browser's picker. */
      }
    },
  };
}
