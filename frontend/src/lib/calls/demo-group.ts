/**
 * The demo's group calls: simulated in this browser (no microphone or camera, nothing sent).
 * Calling a group: its members join one after another (a video call fills the three video seats
 * first, everyone after that is audio only); an incoming group call (`?call=incoming&chat=<group>`)
 * shows the sheet and, once joined, the others are already there. The history gets the same lines
 * an account's group call writes ("Group voice call started", "Group voice call · 4 min").
 */
import { demo, personById, saveDemo } from "#lib/demo";
import { callLabel, calls, keepsEndedScreen, ENDED_SCREEN_MS, GROUP_SEATS, type CallEnd, type CallMedia, type CallParticipant, type CallView } from "./state";
import type { CallRecord } from "#lib/types";
import { connectTone, endTone, startTone, stopTone } from "./ringtone";
import { demoCamera } from "./demo-media";

const DEMO_CODE = { emoji: ["🦊", "🎸", "🌵", "⚓"], names: ["fox", "guitar", "cactus", "anchor"] };
const JOIN_MS = Number(import.meta.env.VITE_SOCIALHUB_DEMO_CALL_ANSWER_MS) || 1600;
/**
 * How the simulated people react to your call: answer (default), never answer, decline or be
 * busy (a group: anything but answer means nobody joins). Tests and proofs set it with
 * `?callAnswer=never|decline|busy` (CallLayer) for "Leave a message" (leave-message.ts).
 */
/** `unreachable`: the call is answered but the devices never reach each other (network failure). */
export type DemoCallAnswer = "answer" | "never" | "decline" | "busy" | "unreachable";
export const demoCallAnswer = { mode: "answer" as DemoCallAnswer };

export function createDemoGroupCalls() {
  let timers: ReturnType<typeof setTimeout>[] = [];
  const later = (ms: number, run: () => void) => timers.push(setTimeout(run, ms));
  const clear = () => {
    timers.forEach(clearTimeout);
    timers = [];
  };
  const stopStream = (stream: MediaStream | null | undefined) => stream?.getTracks().forEach((t) => t.stop());

  const isGroup = (chatId: string) => !!demo.conversations.find((c) => c.id === chatId)?.group;
  function members(chatId: string) {
    const chat = demo.conversations.find((c) => c.id === chatId);
    return (chat?.personIds ?? []).map((id) => ({ id, name: personById(id).name }));
  }
  function view(chatId: string, direction: CallView["direction"], phase: CallView["phase"], media: CallMedia, starter: { id: string; name: string }): CallView | null {
    const chat = demo.conversations.find((c) => c.id === chatId);
    if (!chat?.group) return null;
    return {
      id: `demo-group-call-${Date.now()}`, chatId, personId: starter.id, title: chat.title, direction, media, phase, startedAt: null,
      muted: false, relayed: null, code: null, ended: null, demo: true, camera: false, facing: "user", canSwitch: true, screen: false,
      remoteCamera: false, remoteScreen: false, remoteMuted: false, videoAllowed: true, streams: { local: null, camera: null, screen: null },
      postQuantum: chat.postQuantum !== false,
      group: { participants: [], videoSeats: GROUP_SEATS.video, maxParticipants: GROUP_SEATS.total, starterId: starter.id, starterName: starter.name, videoFull: false, transport: "mesh" },
    };
  }
  function self(call: CallView): CallParticipant {
    return { id: "me", personId: "me", name: "You", self: true, video: call.media === "video", camera: call.camera, muted: call.muted, state: "connected", stream: call.streams.local };
  }
  /** A simulated member joins: video while a video seat is free, else audio only. */
  function arrive(call: CallView, who: { id: string; name: string }, index: number) {
    const g = call.group!;
    if (g.participants.length >= g.maxParticipants || g.participants.some((p) => p.personId === who.id)) return;
    const video = call.media === "video" && g.participants.filter((p) => p.video).length < g.videoSeats;
    const meSeated = g.participants.find((p) => p.self)?.video ?? false;
    g.participants = [...g.participants, {
      id: `${who.id}:demo`, personId: who.id, name: who.name, video, camera: video && meSeated, muted: index % 3 === 2, state: "connected",
      stream: video && meSeated ? demoCamera(who.name, index % 4) : null,
    }];
    if (call.phase !== "active") {
      connectTone();
      call.phase = "active";
      call.startedAt = Date.now();
      call.code = DEMO_CODE;
      call.relayed = calls.alwaysRelay;
      if (call.direction === "outgoing") record(call, "started", 0);
    }
    calls.current = { ...call };
  }
  function record(call: CallView, outcome: CallRecord["outcome"], seconds: number) {
    const chat = demo.conversations.find((c) => c.id === call.chatId);
    if (!chat) return;
    const now = new Date();
    const outgoing = call.direction === "outgoing";
    chat.messages.push({
      id: `call-${call.id}-${outcome}`,
      authorId: outgoing ? "me" : call.group!.starterId,
      text: callLabel({ media: call.media, outcome, seconds, group: true }),
      time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
      sentAt: now.toISOString(),
      call: { id: call.id, media: call.media, outcome, seconds, outgoing, group: true },
    });
    saveDemo();
  }
  function finish(reason: CallEnd) {
    const call = calls.current;
    if (!call?.group || call.phase === "ended") return;
    clear();
    const wasActive = call.phase === "active";
    const seconds = call.startedAt ? Math.round((Date.now() - call.startedAt) / 1000) : 0;
    stopStream(call.streams.local);
    call.group.participants.forEach((p) => { if (!p.self) stopStream(p.stream); });
    endTone(reason);
    call.phase = "ended";
    call.ended = reason;
    call.camera = false;
    call.streams = { local: null, camera: null, screen: null };
    // In the demo you are the last one out: the line says how it went.
    record(call, wasActive ? "completed" : "missed", wasActive ? seconds : 0);
    delete calls.running[call.chatId];
    calls.current = { ...call };
    later(ENDED_SCREEN_MS, () => {
      if (calls.current?.id === call.id && !keepsEndedScreen(calls.current)) calls.current = null;
      calls.minimized = false;
    });
  }
  function enter(call: CallView, withCamera: boolean, others: { id: string; name: string }[], delay: number) {
    call.group!.participants = [self(call)];
    calls.current = call;
    calls.minimized = false;
    if (withCamera) setCamera(true);
    others.forEach((who, i) => later(delay + i * JOIN_MS, () => {
      const c = calls.current;
      if (c?.id === call.id && c.phase !== "ended") arrive(c, who, i);
    }));
  }
  function setCamera(on: boolean) {
    const c = calls.current;
    if (!c?.group || c.phase === "ended") return;
    const g = c.group;
    const mine = g.participants.find((p) => p.self);
    if (on && !mine?.video && g.participants.filter((p) => p.video).length >= g.videoSeats) return;
    stopStream(c.streams.local);
    c.camera = on;
    c.streams = { ...c.streams, local: on ? demoCamera("You", c.facing === "user" ? 2 : 3) : null };
    g.participants = g.participants.map((p) => (p.self ? { ...p, video: p.video || on, camera: on, stream: c.streams.local } : p));
    calls.current = { ...c };
  }

  return {
    isGroup,
    start(chatId: string, media: CallMedia) {
      const call = view(chatId, "outgoing", "calling", media, { id: "me", name: "You" });
      if (!call) return;
      clear();
      startTone("ringback");
      enter(call, media === "video", demoCallAnswer.mode === "answer" ? members(chatId).slice(0, 4) : [], JOIN_MS);
    },
    incoming(chatId: string, video = false) {
      if (calls.current && calls.current.phase !== "ended") return;
      const people = members(chatId);
      const starter = people[0];
      if (!starter) return;
      const call = view(chatId, "incoming", "incoming", video ? "video" : "audio", starter);
      if (!call) return;
      clear();
      const already = people.slice(0, 2);
      call.group!.participants = already.map((p) => ({ id: `${p.id}:demo`, personId: p.id, name: p.name, video, camera: false, muted: false, state: "connected" as const, stream: null }));
      calls.running[chatId] = { id: call.id, chatId, media: call.media, count: already.length, videoCount: video ? already.length : 0, joined: false };
      calls.current = call;
      calls.minimized = false;
      startTone("ring");
      later(45_000, () => { if (calls.current?.id === call.id && calls.current.phase === "incoming") calls.current = null; });
    },
    accept(video = true) {
      const c = calls.current;
      if (!c?.group || c.phase !== "incoming") return;
      clear();
      stopTone();
      const others = c.group.participants.map((p) => ({ id: p.personId, name: p.name }));
      c.phase = "connecting";
      delete calls.running[c.chatId];
      enter({ ...c }, video && c.media === "video" && !c.group.videoFull, others, 500);
    },
    join(chatId: string, media: CallMedia) {
      const running = calls.running[chatId];
      const people = members(chatId);
      const call = view(chatId, "incoming", "connecting", running?.media ?? media, people[0] ?? { id: "me", name: "You" });
      if (!call) return;
      clear();
      delete calls.running[chatId];
      enter(call, media === "video", people.slice(0, Math.max(1, running?.count ?? 2)), 500);
    },
    decline() {
      const c = calls.current;
      if (!c?.group || c.phase !== "incoming") return;
      clear();
      stopTone();
      calls.current = null;
    },
    hangUp() {
      const c = calls.current;
      if (!c?.group) return;
      if (c.phase === "ended") {
        calls.current = null;
        return;
      }
      if (c.phase === "incoming") return this.decline();
      finish(c.phase === "active" ? "completed" : "nobody_joined");
    },
    setMuted(muted: boolean) {
      const c = calls.current;
      if (!c?.group) return;
      c.group.participants = c.group.participants.map((p) => (p.self ? { ...p, muted } : p));
      calls.current = { ...c };
    },
    setCamera,
    switchCamera() {
      const c = calls.current;
      if (!c?.camera) return;
      c.facing = c.facing === "user" ? "environment" : "user";
      setCamera(true);
    },
  };
}
