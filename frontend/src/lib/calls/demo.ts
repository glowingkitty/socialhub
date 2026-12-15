/**
 * The demo's calls: simulated in this browser (no microphone or camera, nothing sent). The person
 * "answers" after a moment, the call runs with a security code, and the history gets the same
 * lines an account's call writes ("Voice call started", "Call ended · 4 min 12 s"). Video uses
 * generated canvas streams (demo-media.ts). `?call=incoming&caller=Lena` shows the incoming sheet
 * (`&video=1` a video call, `&screen=1` Lena shares her screen once connected, `&transcribe=2`
 * Lena's app asks to transcribe the call, again after each stop, twice in all).
 *
 * Call transcription (transcribe.ts): this browser says it can't transcribe (level 0) and the other
 * person's simulated app says it has Apple Intelligence on a Mac (level 4), so every device elects
 * that app. It asks (or allows when this browser asks), "transcribes" a scripted conversation while
 * everyone allows, keeps each stopped run as a section, and when the call ends puts the sections and
 * an AI summary made "on device" into the chat.
 */
import { demo, saveDemo } from "#lib/demo";
import { t } from "#lib/i18n";
import { formatTime } from "#lib/i18n/format";
import { callLabel, calls, keepsEndedScreen, ENDED_SCREEN_MS, type CallEnd, type CallEngine, type CallMedia, type CallView } from "./state";
import type { CallRecord, CallTranscriptLine, CallTranscriptSection } from "#lib/types";
import { connectTone, endTone, startTone, stopTone } from "./ringtone";
import { demoCamera, demoScreen } from "./demo-media";
import { canRequest, newSectionId, toggleAction, transcribeIdle, transcribeStep, transcriberOf, type TranscribeEvent } from "./transcribe";
import { createDemoGroupCalls, demoCallAnswer } from "./demo-group";

/** A fixed, plausible code for the demo (the real one comes from the call's keys). */
const DEMO_CODE = { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] };
const ANSWER_MS = Number(import.meta.env.VITE_SOCIALHUB_DEMO_CALL_ANSWER_MS) || 2400;
/** The simulated network failure ("unreachable"): how long the answered call stays on Connecting. */
const UNREACHABLE_MS = 6000;
export { demoCallAnswer, type DemoCallAnswer } from "./demo-group";
const RING_MS = 1000;
/** The simulated app asks this long after the call connects (and after a stop); a line per tick. */
const ASK_MS = 1200;
const LINE_MS = 1500;
/** The demo's scripted conversation (original text). */
const SCRIPT: { peer: boolean; text: string }[] = [
  { peer: true, text: "So, are we still on for Saturday morning?" },
  { peer: false, text: "Yes, nine o’clock at the market works for me." },
  { peer: true, text: "Great. I’ll bring the bikes if you bring coffee." },
  { peer: false, text: "Deal. Should we ask Sam to join us?" },
  { peer: true, text: "Good idea, I’ll message him tonight." },
  { peer: false, text: "Perfect, see you then." },
];

export function createDemoCallEngine(): CallEngine & { incoming(chatId: string, options?: { video?: boolean; screen?: boolean; transcribe?: number; peerCap?: number }): void } {
  let timers: ReturnType<typeof setTimeout>[] = [];
  let remoteScreenOnConnect = false;
  /** How many more times the simulated app asks to transcribe this call. */
  let asks = 0;
  /** What the simulated person's device can do (`&peercap=`, default 4: Apple Intelligence on a Mac). */
  let peerCap = 4;
  /** The simulated app's run and the sections it kept. */
  let run: { id: string; startedAt: number; lines: CallTranscriptLine[]; next: number } | null = null;
  let sections: CallTranscriptSection[] = [];
  let lineTimer: ReturnType<typeof setInterval> | undefined;
  const clear = () => {
    timers.forEach(clearTimeout);
    timers = [];
    if (lineTimer) clearInterval(lineTimer);
    lineTimer = undefined;
  };
  const later = (ms: number, run: () => void) => timers.push(setTimeout(run, ms));
  const stop = (stream: MediaStream | null | undefined) => stream?.getTracks().forEach((t) => t.stop());
  /** Group chats: the simulated group call (demo-group.ts). */
  const group = createDemoGroupCalls();
  const inGroup = () => !!calls.current?.group;

  function view(chatId: string, direction: CallView["direction"], phase: CallView["phase"], media: CallMedia): CallView | null {
    const chat = demo.conversations.find((c) => c.id === chatId);
    if (!chat || chat.group) return null;
    return {
      id: `demo-call-${Date.now()}`, chatId, personId: chat.personIds[0], title: chat.title, direction, media,
      phase, startedAt: null, muted: false, relayed: null, code: null, ended: null, demo: true, me: "me", canTranscribe: false,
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
      time: formatTime(now, { hour: "2-digit", minute: "2-digit" }),
      sentAt: now.toISOString(),
      call: { id: call.id, media: call.media, outcome, seconds, outgoing: call.direction === "outgoing" },
    });
    saveDemo();
  }
  /** One transcription event as this browser sees it ("me"); the simulated app ("peer") follows. */
  function apply(event: TranscribeEvent) {
    const c = calls.current;
    if (!c?.transcribe) return;
    const before = c.transcribe;
    const { state, ended } = transcribeStep(before, event, "me");
    c.transcribe = state;
    c.canTranscribe = canRequest(state);
    if (state.status === "asked" && before.status !== "asked") calls.minimized = false;
    if (ended && run?.id === ended) {
      sections.push({ startedAt: run.startedAt, seconds: Math.round((Date.now() - run.startedAt) / 1000), lines: run.lines });
      run = null;
    }
    // This browser asked: the simulated person allows after a moment.
    if (state.status === "asking" && state.requester === "me" && before.status !== "asking") {
      const section = state.section!;
      later(ASK_MS, () => { if (calls.current?.transcribe?.section === section) apply({ type: "allow", by: "peer", section }); });
    }
    if (state.status === "active" && transcriberOf(state) === "peer" && !run) {
      run = { id: state.section!, startedAt: Date.now(), lines: [], next: 0 };
      lineTimer = setInterval(() => {
        const live = calls.current?.transcribe;
        if (!run || live?.status !== "active") return;
        const line = SCRIPT[run.next++ % SCRIPT.length];
        run.lines.push({ speaker: line.peer ? c.personId : "me", at: Math.round((Date.now() - run.startedAt) / 1000), text: line.text });
      }, LINE_MS);
    }
    if (state.status === "off" && before.status !== "off") {
      if (lineTimer) clearInterval(lineTimer);
      lineTimer = undefined;
      run = null;
      askLater();
    }
  }
  function askLater() {
    if (asks <= 0) return;
    asks -= 1;
    later(ASK_MS, () => {
      const c = calls.current;
      if (c?.phase === "active" && c.transcribe?.status === "off") apply({ type: "request", by: "peer", section: newSectionId() });
    });
  }
  /** The simulated app puts the kept sections into the chat (an encrypted message for accounts). */
  function recordTranscript(call: CallView) {
    const chat = demo.conversations.find((c) => c.id === call.chatId);
    if (!chat || !sections.length) return;
    const now = new Date();
    chat.messages.push({
      id: `transcript-${call.id}`,
      authorId: call.personId,
      text: t("calls.transcriptHeading"),
      time: formatTime(now, { hour: "2-digit", minute: "2-digit" }),
      sentAt: now.toISOString(),
      callTranscript: { media: call.media, sections, call: call.id },
    });
    // The elected app has Apple Intelligence: it summarizes on device at the end.
    const heard = sections.flatMap((s) => s.lines.map((l) => l.text)).join(" ");
    const bullets = [
      /bikes|Saturday/.test(heard) ? "Saturday at nine at the market; Lena brings the bikes, you bring coffee." : null, // i18n-ignore: sample generated summary
      /Sam/.test(heard) ? "Sam may join: Lena messages him tonight." : null, // i18n-ignore: sample generated summary
    ].filter((b): b is string => !!b);
    if (bullets.length) {
      chat.messages.push({
        id: `summary-${call.id}`, authorId: call.personId, text: t("calls.summaryTitle"),
        time: formatTime(now, { hour: "2-digit", minute: "2-digit" }), sentAt: now.toISOString(),
        // One paragraph (Marco, 14 Dec 2026): the sentences together, not a list.
        callSummary: { call: call.id, bullets: [bullets.join(" ")], model: "gemma-4-e2b" },
      });
    }
    sections = [];
    saveDemo();
  }
  function finish(reason: CallEnd) {
    const call = calls.current;
    if (!call || call.phase === "ended") return;
    // The transcribing app leaves the call: a running section ends and is kept.
    if (call.transcribe?.section) apply({ type: "leave", participant: "peer" });
    asks = 0;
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
    endTone(reason);
    const outcome = (wasActive ? "completed" : ["declined", "missed", "cancelled", "busy"].includes(reason) ? reason : "failed") as CallRecord["outcome"];
    record(call, outcome, wasActive ? seconds : 0);
    recordTranscript(call);
    later(ENDED_SCREEN_MS, () => {
      if (calls.current?.id === call.id && !keepsEndedScreen(calls.current)) calls.current = null;
      calls.minimized = false;
    });
  }
  function connect(withCamera: boolean) {
    const call = calls.current;
    if (!call) return;
    if (call.direction === "incoming") stopTone();
    call.phase = "connecting";
    later(600, () => {
      const c = calls.current;
      if (!c || c.phase !== "connecting") return;
      connectTone();
      c.phase = "active";
      c.startedAt = Date.now();
      c.code = DEMO_CODE;
      c.relayed = calls.alwaysRelay;
      c.transcribe = transcribeIdle(["me", "peer"]);
      apply({ type: "cap", by: "me", level: 0, power: 2 });
      apply({ type: "cap", by: "peer", level: peerCap, power: 2 });
      record(c, "started", 0);
      askLater();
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
      if (group.isGroup(chatId)) return group.start(chatId, media);
      const call = view(chatId, "outgoing", "calling", media);
      if (!call) return;
      clear();
      remoteScreenOnConnect = false;
      asks = 0;
      peerCap = 4;
      sections = [];
      calls.current = call;
      calls.minimized = false;
      if (media === "video") void setCamera(true);
      startTone("ringback");
      later(RING_MS, () => {
        if (calls.current?.phase !== "calling") return;
        calls.current.phase = "ringing";
      });
      later(ANSWER_MS, () => {
        if (calls.current?.phase !== "ringing" && calls.current?.phase !== "calling") return;
        if (demoCallAnswer.mode === "answer") connect(media === "video");
        else if (demoCallAnswer.mode === "decline") finish("declined");
        else if (demoCallAnswer.mode === "busy") finish("busy");
        else if (demoCallAnswer.mode === "unreachable") {
          // Answered, but no media path: Connecting…, then the network reason (engine.ts CONNECT_SECONDS).
          stopTone();
          calls.current.phase = "connecting";
          later(UNREACHABLE_MS, () => { if (calls.current?.id === call.id && calls.current.phase === "connecting") finish("network_peer"); });
        }
      });
      later(45_000, () => {
        if (calls.current?.id === call.id && (calls.current.phase === "ringing" || calls.current.phase === "calling")) finish("missed");
      });
    },
    incoming(chatId, options = {}) {
      if (group.isGroup(chatId)) return group.incoming(chatId, options.video);
      if (calls.current && calls.current.phase !== "ended") return;
      const call = view(chatId, "incoming", "incoming", options.video ? "video" : "audio");
      if (!call) return;
      clear();
      remoteScreenOnConnect = !!options.screen;
      asks = Math.max(0, Math.min(5, options.transcribe ?? 0));
      peerCap = Math.max(0, Math.min(4, options.peerCap ?? 4));
      sections = [];
      calls.current = call;
      calls.minimized = false;
      startTone("ring");
      later(45_000, () => finish("missed"));
    },
    async join(chatId, media) {
      group.join(chatId, media);
    },
    async accept(video = true) {
      if (inGroup()) return group.accept(video);
      if (calls.current?.phase !== "incoming") return;
      clear();
      connect(video && calls.current.media === "video");
    },
    async decline() {
      if (inGroup()) return group.decline();
      if (calls.current?.phase === "incoming") finish("declined");
    },
    async leaveMessage() {
      // The demo has no real microphone to hand over: the recorder opens its own.
      if (calls.current && calls.current.phase !== "ended") await this.hangUp();
      return null;
    },
    async hangUp() {
      if (inGroup()) return group.hangUp();
      const call = calls.current;
      if (!call) return;
      if (call.phase === "ended") {
        calls.current = null;
        return;
      }
      finish(call.phase === "active" ? "completed" : call.phase === "incoming" ? "declined" : "cancelled");
    },
    setMuted(muted) {
      // Nothing is recorded in the demo; a group call's own tile shows it.
      if (inGroup()) group.setMuted(muted);
    },
    async setCamera(on) {
      if (inGroup()) return group.setCamera(on);
      return setCamera(on);
    },
    transcribe(action) {
      const t = calls.current?.transcribe;
      if (calls.current?.phase !== "active" || !t) return;
      const state = action === "toggle" ? toggleAction(t, false) : t.status === "asked" ? action : null;
      if (!state) return;
      const section = state === "request" ? newSectionId() : t.section;
      if (section) apply({ type: state, by: "me", section });
    },

    async switchCamera() {
      if (inGroup()) return group.switchCamera();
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
