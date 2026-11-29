/**
 * Calls for accounts (docs/specs/calls.md): WebRTC peer to peer (or through the TURN relay)
 * with every audio frame encrypted end to end in `frame-worker.ts`.
 *
 * Thin browser glue only: the shared Rust core (through `core()`) starts calls, seals and opens
 * every signal with the chat's MLS-derived call key, and derives the media key material and the
 * security code. The server relays opaque envelopes; it never sees SDP or candidates.
 *
 * Signals: `offer`/`answer` {sdp}, `candidate` {candidate}, `ringing`, `accept`, `decline`,
 * `busy`, `hangup`, `media` {muted}. Each carries `from` (the sender's participant id,
 * `account:join`) and, when meant for one device, `to`.
 *
 * Generic on purpose (video and group calls later, docs/plans/calls-video-groups.md): the
 * worker keys frames per participant and key index, signals name participants, and the media
 * kind travels with each transform.
 */
import { calls, type CallEnd, type CallEngine, type CallView } from "./state";
import { endTone, startTone, stopTone } from "./ringtone";

type Core = <T = unknown>(op: string, args?: object) => Promise<T>;
export interface EngineDeps {
  core: Core;
  /** This account's id (server id). */
  self(): string | null;
  /** A chat's title and other person (app person id), or null when unknown. */
  chat(chatId: string): { title: string; personId: string } | null;
  /** Reload a chat's messages (the call's history line). */
  refreshChat(chatId: string): Promise<void>;
  /** A short notice (errors that are not shown on the call screen). */
  notify(text: string): void;
}
interface IceServer { urls: string | string[]; username?: string; credential?: string }
interface Started { id: string; epoch_id: string; participant: string; ice_servers: IceServer[]; relay_required: boolean; ring_seconds: number }
interface LiveCall {
  id: string; conversation_id: string; caller_id: string; media: string; state: "ringing" | "answered" | "ended";
  answered_by: string | null; relay_required: boolean; ring_seconds: number; created_at: string;
}
interface Opened { seq: number; call_id: string; conversation_id: string; epoch_id: string; sender_id: string; signal: Signal }
interface Signal { kind: string; from: string; to?: string; sdp?: string; candidate?: RTCIceCandidateInit; muted?: boolean; media?: string }
interface Poll { cursor: number; signals: Opened[]; calls: LiveCall[]; dropped: number }

interface Session {
  view: CallView;
  role: "caller" | "callee";
  epoch: string;
  me: string;
  peer: string | null;
  callerId: string;
  pc: RTCPeerConnection | null;
  local: MediaStream | null;
  remote: HTMLAudioElement | null;
  offer: Signal | null;
  /** Candidates that arrived before the peer description or before the peer was known. */
  candidates: { from: string; candidate: RTCIceCandidateInit }[];
  /** Own candidates waiting for the answer to be sent first (callee). */
  outgoing: RTCIceCandidateInit[];
  answerSent: boolean;
  ringTimer?: ReturnType<typeof setTimeout>;
  disconnectTimer?: ReturnType<typeof setTimeout>;
  keysFor: Set<string>;
  recorded: boolean;
}

/** End-to-end encryption needs encoded transforms; without them nothing is sent. */
export function transformSupport(): "script" | "streams" | null {
  if (typeof window === "undefined" || typeof RTCPeerConnection === "undefined") return null;
  if ("RTCRtpScriptTransform" in window) return "script";
  if ("createEncodedStreams" in RTCRtpSender.prototype) return "streams";
  return null;
}
const support = transformSupport();
const TEST = import.meta.env.VITE_SOCIALHUB_TEST === "1" || import.meta.env.VITE_SOCIALHUB_CALL_TEST === "1";

/** The DTLS fingerprint of an SDP (both go into the security code). */
export function fingerprint(sdp: string | undefined): string | null {
  const m = sdp?.match(/^a=fingerprint:\S+ ([0-9A-Fa-f:]+)\s*$/m);
  return m ? m[1].toUpperCase() : null;
}

export function createCallEngine(deps: EngineDeps): CallEngine & { wake(): void; stop(): void } {
  let session: Session | null = null;
  let cursor = 0;
  let pollTimer: ReturnType<typeof setTimeout> | undefined;
  let polling = false;
  let stopped = false;
  /** Calls this device has already shown, answered, declined or ignored. */
  const handled = new Set<string>();
  /** Signals for calls that are not the current one (an offer before its call shows up). */
  const early = new Map<string, Opened[]>();
  let worker: Worker | null = null;
  const taps: { participant: string; kind: string; frame: string }[] = [];

  function frames(): Worker {
    if (!worker) {
      worker = new Worker(new URL("./frame-worker.ts", import.meta.url), { type: "module", name: "socialhub-call-frames" });
      worker.onmessage = (event) => {
        if (event.data?.type === "tap") {
          const bytes = new Uint8Array(event.data.frame as ArrayBuffer);
          let text = "";
          for (const b of bytes) text += String.fromCharCode(b);
          taps.push({ participant: event.data.participant, kind: event.data.kind, frame: btoa(text) });
        }
      };
    }
    return worker;
  }
  if (TEST && typeof window !== "undefined") {
    (window as unknown as Record<string, unknown>).__socialhubCalls = {
      tap: (count: number) => frames().postMessage({ type: "tap", count }),
      taps,
      session: () => session && { id: session.view.id, chat: session.view.chatId, epoch: session.epoch, me: session.me, peer: session.peer },
      stats: async () => {
        const report = await session?.pc?.getStats();
        const out: Record<string, unknown>[] = [];
        report?.forEach((entry) => out.push({ ...entry }));
        return out;
      },
      sdp: () => ({ local: session?.pc?.localDescription?.sdp, remote: session?.pc?.remoteDescription?.sdp }),
      /** Test builds only: both participants' key material, to check wire frames against the Rust reference. */
      keys: async () => {
        const s = session;
        if (!s?.peer) return null;
        const r = await deps.core<{ media: Record<string, string> }>("call_keys", { chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, participants: [s.me, s.peer] });
        return { me: s.me, peer: s.peer, media: r.media };
      },
    };
  }

  // ---- polling -----------------------------------------------------------------------------
  function interval() {
    if (session && session.view.phase !== "ended") return session.view.phase === "active" ? 1500 : 500;
    return document.visibilityState === "visible" ? 3000 : 15000;
  }
  function schedule(ms = interval()) {
    if (stopped) return;
    if (pollTimer) clearTimeout(pollTimer);
    pollTimer = setTimeout(() => void poll(), ms);
  }
  async function poll() {
    if (polling || stopped) return;
    polling = true;
    try {
      const r = await deps.core<Poll>("call_poll", { after: cursor, wait: 0 });
      cursor = Math.max(cursor, r.cursor ?? 0);
      for (const s of r.signals) await onSignal(s);
      await onCalls(r.calls ?? []);
    } catch {
      /* Offline for a moment: try again on the next tick. */
    } finally {
      polling = false;
      schedule();
    }
  }
  const onVisible = () => schedule(0);
  document.addEventListener("visibilitychange", onVisible);
  schedule(0);

  // ---- helpers -----------------------------------------------------------------------------
  const send = (s: Session, signal: Omit<Signal, "from">) =>
    deps.core("call_signal", { chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, signal: { ...signal, from: s.me } });
  const setState = (callId: string, state: "answered" | "ended", reason?: string) =>
    deps.core("call_state", { call_id: callId, state, ...(reason ? { reason } : {}) });

  function view(id: string, chatId: string, direction: CallView["direction"], phase: CallView["phase"]): CallView | null {
    const chat = deps.chat(chatId);
    if (!chat) return null;
    return { id, chatId, personId: chat.personId, title: chat.title, direction, media: "audio", phase, startedAt: null, muted: false, relayed: null, code: null, ended: null };
  }
  function show(s: Session) {
    session = s;
    calls.current = s.view;
    calls.minimized = false;
  }
  /** Put the current view's changes on screen (the store tracks the object it was given). */
  function update(change: Partial<CallView>) {
    if (!session) return;
    Object.assign(session.view, change);
    if (calls.current?.id === session.view.id) Object.assign(calls.current, change);
  }

  async function keys(s: Session) {
    if (!s.peer) return;
    const wanted = [s.me, s.peer].filter((p) => !s.keysFor.has(p));
    if (!wanted.length) return;
    const r = await deps.core<{ media: Record<string, string> }>("call_keys", {
      chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, participants: wanted,
    });
    for (const p of wanted) {
      const material = Uint8Array.from(atob(r.media[p]), (c) => c.charCodeAt(0)).buffer;
      frames().postMessage({ type: "key", participant: p, index: 0, material }, [material]);
      s.keysFor.add(p);
    }
  }
  async function securityCode(s: Session) {
    const local = fingerprint(s.pc?.localDescription?.sdp);
    const remote = fingerprint(s.pc?.remoteDescription?.sdp);
    if (!local || !remote || !s.peer) return;
    const r = await deps.core<{ code: { emoji: string[]; names: string[] } }>("call_keys", {
      chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, participants: [], fingerprints: [local, remote],
    });
    if (session === s) update({ code: { emoji: r.code.emoji, names: r.code.names } });
  }
  async function relayed(s: Session) {
    const report = await s.pc?.getStats().catch(() => null);
    if (!report) return;
    let pairId: string | undefined;
    report.forEach((e) => { if (e.type === "transport" && e.selectedCandidatePairId) pairId = e.selectedCandidatePairId; });
    let localId: string | undefined;
    report.forEach((e) => {
      if (e.type === "candidate-pair" && (e.id === pairId || (!pairId && e.nominated && e.state === "succeeded"))) localId = e.localCandidateId;
    });
    let type: string | undefined;
    report.forEach((e) => { if (e.id === localId) type = e.candidateType; });
    if (session === s && type) update({ relayed: type === "relay" });
  }

  function attachSender(sender: RTCRtpSender, s: Session) {
    const options = { direction: "send", participant: s.me, kind: sender.track?.kind ?? "audio" };
    if (support === "script") sender.transform = new RTCRtpScriptTransform(frames(), options);
    else {
      const { readable, writable } = (sender as unknown as { createEncodedStreams(): { readable: ReadableStream; writable: WritableStream } }).createEncodedStreams();
      frames().postMessage({ type: "stream", ...options, readable, writable }, [readable as unknown as Transferable, writable as unknown as Transferable]);
    }
  }
  function attachReceiver(receiver: RTCRtpReceiver, s: Session) {
    const options = { direction: "receive", participant: s.peer ?? "", kind: receiver.track.kind };
    if (support === "script") receiver.transform = new RTCRtpScriptTransform(frames(), options);
    else {
      const { readable, writable } = (receiver as unknown as { createEncodedStreams(): { readable: ReadableStream; writable: WritableStream } }).createEncodedStreams();
      frames().postMessage({ type: "stream", ...options, readable, writable }, [readable as unknown as Transferable, writable as unknown as Transferable]);
    }
  }

  async function microphone(): Promise<MediaStream | null> {
    try {
      return await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true }, video: false });
    } catch {
      return null;
    }
  }
  function connection(s: Session, servers: IceServer[], relay: boolean): RTCPeerConnection {
    const config: RTCConfiguration & { encodedInsertableStreams?: boolean } = {
      iceServers: servers,
      // Only relay candidates leave this device: the other side never learns its address.
      iceTransportPolicy: relay ? "relay" : "all",
      bundlePolicy: "max-bundle",
    };
    if (support === "streams") config.encodedInsertableStreams = true;
    const pc = new RTCPeerConnection(config);
    pc.onicecandidate = (event) => {
      if (!event.candidate || session !== s) return;
      const candidate = event.candidate.toJSON();
      if (s.role === "callee" && !s.answerSent) s.outgoing.push(candidate);
      else void send(s, { kind: "candidate", candidate, ...(s.peer ? { to: s.peer } : {}) }).catch(() => {});
    };
    pc.ontrack = (event) => {
      attachReceiver(event.receiver, s);
      const el = s.remote ?? new Audio();
      el.autoplay = true;
      el.srcObject = event.streams[0] ?? new MediaStream([event.track]);
      s.remote = el;
      void el.play().catch(() => {});
    };
    pc.onconnectionstatechange = () => {
      if (session !== s) return;
      if (pc.connectionState === "connected") {
        if (s.disconnectTimer) clearTimeout(s.disconnectTimer);
        if (s.view.phase !== "active") {
          stopTone();
          update({ phase: "active", startedAt: Date.now() });
          void securityCode(s).catch(() => {});
        }
        void relayed(s);
      } else if (pc.connectionState === "failed") {
        void finish(s, "failed", true);
      } else if (pc.connectionState === "disconnected") {
        if (s.disconnectTimer) clearTimeout(s.disconnectTimer);
        s.disconnectTimer = setTimeout(() => { if (pc.connectionState !== "connected") void finish(s, "failed", true); }, 10_000);
      }
    };
    return pc;
  }
  async function addCandidates(s: Session) {
    if (!s.pc?.remoteDescription || !s.peer) return;
    const ready = s.candidates.filter((c) => c.from === s.peer);
    s.candidates = s.candidates.filter((c) => c.from !== s.peer);
    for (const c of ready) await s.pc.addIceCandidate(c.candidate).catch(() => {});
  }

  /** End the call on this device; `tell` sends hang up/decline to the other side first. */
  async function finish(s: Session, reason: CallEnd, tell: boolean) {
    if (s.view.phase === "ended") return;
    const wasActive = s.view.phase === "active";
    const seconds = s.view.startedAt ? Math.round((Date.now() - s.view.startedAt) / 1000) : 0;
    if (s.ringTimer) clearTimeout(s.ringTimer);
    if (s.disconnectTimer) clearTimeout(s.disconnectTimer);
    update({ phase: "ended", ended: reason });
    endTone();
    s.local?.getTracks().forEach((t) => t.stop());
    s.pc?.close();
    if (s.remote) s.remote.srcObject = null;
    frames().postMessage({ type: "forget" });
    handled.add(s.view.id);
    const serverReason = reason === "completed" || reason === "declined" || reason === "missed" || reason === "cancelled" || reason === "busy" ? reason : "failed";
    if (tell && reason !== "answered_elsewhere") {
      const kind = s.view.direction === "incoming" && !wasActive && reason === "declined" ? "decline" : "hangup";
      await send(s, { kind }).catch(() => {});
      await setState(s.view.id, "ended", serverReason).catch(() => {});
    }
    // The caller's device writes the history line (an ordinary encrypted chat message).
    if (s.role === "caller" && !s.recorded && reason !== "unsupported" && reason !== "microphone" && reason !== "not_allowed") {
      s.recorded = true;
      const outcome = wasActive ? "completed" : serverReason;
      await deps.core("call_record", { chat_id: s.view.chatId, call_id: s.view.id, media: "audio", outcome, seconds: wasActive ? seconds : 0 }).catch(() => {});
      await deps.refreshChat(s.view.chatId).catch(() => {});
    }
    setTimeout(() => {
      if (session === s) session = null;
      if (calls.current?.id === s.view.id && calls.current.phase === "ended") calls.current = null;
      calls.minimized = false;
    }, 2500);
  }

  // ---- incoming ------------------------------------------------------------------------------
  async function selfId() {
    return deps.self() ?? (await deps.core<{ account?: { id: string } | null }>("status").catch(() => null))?.account?.id ?? null;
  }
  async function onCalls(list: LiveCall[]) {
    const self = await selfId();
    const s = session;
    if (s && s.view.phase !== "ended") {
      const live = list.find((c) => c.id === s.view.id);
      if (s.role === "callee" && s.view.phase === "incoming") {
        if (!live) await finish(s, "missed", false);
        else if (live.state === "answered") await finish(s, "answered_elsewhere", false);
      } else if (!live && s.view.phase !== "calling") {
        // Ended on the other side (or by the server after the ring time).
        await finish(s, s.view.phase === "active" ? "completed" : s.role === "caller" ? "missed" : "cancelled", false);
      }
    }
    for (const c of list) {
      if (c.caller_id === self || handled.has(c.id) || c.state !== "ringing" || c.media !== "audio") continue;
      handled.add(c.id);
      const busy = session && session.view.phase !== "ended";
      const me = (await deps.core<{ participant: string }>("call_participant")).participant;
      const epochGuess = early.get(c.id)?.[0]?.epoch_id;
      if (busy) {
        if (epochGuess) {
          const fake = { view: { id: c.id, chatId: c.conversation_id } as CallView, epoch: epochGuess, me } as Session;
          await send(fake, { kind: "busy" }).catch(() => {});
        }
        await setState(c.id, "ended", "busy").catch(() => {});
        continue;
      }
      const v = view(c.id, c.conversation_id, "incoming", "incoming");
      if (!v) continue;
      const next: Session = {
        view: v, role: "callee", epoch: epochGuess ?? "", me, peer: null, callerId: c.caller_id, pc: null, local: null, remote: null,
        offer: null, candidates: [], outgoing: [], answerSent: false, keysFor: new Set(), recorded: false,
      };
      show(next);
      startTone("ring");
      for (const sig of early.get(c.id) ?? []) await onSignal(sig);
      early.delete(c.id);
    }
  }

  async function onSignal(o: Opened) {
    const s = session;
    const self = await selfId();
    const sig = o.signal;
    if (!s || s.view.id !== o.call_id) {
      if (!handled.has(o.call_id)) early.set(o.call_id, [...(early.get(o.call_id) ?? []), o]);
      return;
    }
    if (sig.from === s.me || s.view.phase === "ended") return;
    if (!s.epoch) s.epoch = o.epoch_id;
    const fromOwnAccount = o.sender_id === self;
    if (s.role === "callee") {
      if (fromOwnAccount) {
        // Another of this account's devices took or declined the call.
        if (s.view.phase === "incoming" && (sig.kind === "accept" || sig.kind === "answer")) await finish(s, "answered_elsewhere", false);
        if (s.view.phase === "incoming" && sig.kind === "decline") await finish(s, "declined", false);
        return;
      }
      if (o.sender_id !== s.callerId) return;
      if (sig.kind === "offer") {
        s.offer = sig;
        s.peer = sig.from;
        if (s.view.phase === "incoming") await send(s, { kind: "ringing", to: sig.from }).catch(() => {});
      } else if (sig.kind === "candidate" && sig.candidate) {
        s.candidates.push({ from: sig.from, candidate: sig.candidate });
        await addCandidates(s);
      } else if (sig.kind === "hangup") {
        await finish(s, s.view.phase === "active" ? "completed" : "cancelled", false);
      } else if (sig.kind === "media") {
        update({});
      }
      return;
    }
    // Caller.
    if (fromOwnAccount) return;
    if (sig.to && sig.to !== s.me) return;
    switch (sig.kind) {
      case "ringing":
        if (s.view.phase === "calling") {
          update({ phase: "ringing" });
          startTone("ringback");
        }
        break;
      case "accept":
        if (!s.peer) s.peer = sig.from;
        if (s.view.phase === "calling" || s.view.phase === "ringing") {
          stopTone();
          update({ phase: "connecting" });
        }
        break;
      case "answer":
        if (s.peer && s.peer !== sig.from) return;
        s.peer = sig.from;
        if (s.ringTimer) clearTimeout(s.ringTimer);
        stopTone();
        if (s.view.phase !== "active") update({ phase: "connecting" });
        await keys(s);
        await s.pc?.setRemoteDescription({ type: "answer", sdp: sig.sdp });
        await addCandidates(s);
        break;
      case "candidate":
        if (sig.candidate) {
          s.candidates.push({ from: sig.from, candidate: sig.candidate });
          await addCandidates(s);
        }
        break;
      case "decline":
        await finish(s, "declined", false);
        await setState(s.view.id, "ended", "declined").catch(() => {});
        break;
      case "busy":
        await finish(s, "busy", false);
        break;
      case "hangup":
        await finish(s, s.view.phase === "active" ? "completed" : "cancelled", false);
        break;
    }
  }

  // ---- actions -------------------------------------------------------------------------------
  async function start(chatId: string) {
    const draft = view(`pending-${Date.now()}`, chatId, "outgoing", "calling");
    if (!draft) return;
    const s: Session = {
      view: draft, role: "caller", epoch: "", me: "", peer: null, callerId: (await selfId()) ?? "", pc: null, local: null, remote: null,
      offer: null, candidates: [], outgoing: [], answerSent: true, keysFor: new Set(), recorded: true,
    };
    show(s);
    if (!support) return void finish(s, "unsupported", false);
    s.local = await microphone();
    if (!s.local) return void finish(s, "microphone", false);
    let started: Started;
    try {
      started = await deps.core<Started>("call_start", { chat_id: chatId, media: "audio" });
    } catch (error) {
      const message = String((error as Error).message ?? error);
      return void finish(s, /not_connected|guest_voice_only|account_suspended/.test(message) ? "not_allowed" : message.includes("call_in_progress") ? "busy" : "failed", false);
    }
    if (session !== s) return;
    s.view.id = started.id;
    update({ id: started.id });
    s.epoch = started.epoch_id;
    s.me = started.participant;
    s.recorded = false;
    handled.add(started.id);
    const pc = connection(s, started.ice_servers, started.relay_required || calls.alwaysRelay);
    s.pc = pc;
    for (const track of s.local.getTracks()) attachSender(pc.addTrack(track, s.local), s);
    // Our own key first, so the first frames already leave encrypted.
    const own = await deps.core<{ media: Record<string, string> }>("call_keys", { chat_id: chatId, call_id: started.id, epoch_id: s.epoch, participants: [s.me] });
    const material = Uint8Array.from(atob(own.media[s.me]), (c) => c.charCodeAt(0)).buffer;
    frames().postMessage({ type: "key", participant: s.me, index: 0, material }, [material]);
    s.keysFor.add(s.me);
    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await send(s, { kind: "offer", sdp: pc.localDescription?.sdp, media: "audio" });
    s.ringTimer = setTimeout(() => { if (session === s && (s.view.phase === "calling" || s.view.phase === "ringing")) void finish(s, "missed", true); }, (started.ring_seconds ?? 45) * 1000);
    schedule(0);
  }

  async function accept() {
    const s = session;
    if (!s || s.role !== "callee" || s.view.phase !== "incoming") return;
    stopTone();
    update({ phase: "connecting" });
    if (!support) return void finish(s, "unsupported", true);
    try {
      await setState(s.view.id, "answered");
    } catch {
      return void finish(s, "answered_elsewhere", false);
    }
    s.local = await microphone();
    if (!s.local) return void finish(s, "microphone", true);
    const turn = await deps.core<{ ice_servers: IceServer[]; relay_required: boolean }>("call_turn", { call_id: s.view.id }).catch(() => null);
    if (!turn) return void finish(s, "failed", true);
    // The offer may still be on its way.
    for (let i = 0; i < 40 && !s.offer && session === s; i++) {
      await poll();
      if (!s.offer) await new Promise((r) => setTimeout(r, 250));
    }
    if (!s.offer?.sdp || !s.peer) return void finish(s, "failed", true);
    const pc = connection(s, turn.ice_servers, turn.relay_required || calls.alwaysRelay);
    s.pc = pc;
    await keys(s);
    await send(s, { kind: "accept", to: s.peer });
    await pc.setRemoteDescription({ type: "offer", sdp: s.offer.sdp });
    for (const track of s.local.getTracks()) attachSender(pc.addTrack(track, s.local), s);
    await addCandidates(s);
    const answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await send(s, { kind: "answer", to: s.peer, sdp: pc.localDescription?.sdp });
    s.answerSent = true;
    for (const candidate of s.outgoing.splice(0)) await send(s, { kind: "candidate", to: s.peer, candidate }).catch(() => {});
    schedule(0);
  }

  async function decline() {
    const s = session;
    if (!s || s.role !== "callee" || s.view.phase !== "incoming") return;
    await finish(s, "declined", true);
  }
  async function hangUp() {
    const s = session;
    if (!s) return;
    if (s.view.phase === "ended") {
      calls.current = null;
      return;
    }
    if (s.role === "callee" && s.view.phase === "incoming") return decline();
    await finish(s, s.view.phase === "active" ? "completed" : "cancelled", true);
  }
  function setMuted(muted: boolean) {
    const s = session;
    if (!s) return;
    s.local?.getAudioTracks().forEach((t) => (t.enabled = !muted));
    void send(s, { kind: "media", muted, ...(s.peer ? { to: s.peer } : {}) }).catch(() => {});
  }
  return {
    start, accept, decline, hangUp, setMuted,
    wake: () => schedule(0),
    stop() {
      stopped = true;
      if (pollTimer) clearTimeout(pollTimer);
      document.removeEventListener("visibilitychange", onVisible);
      if (session) void finish(session, "completed", true);
      worker?.terminate();
      worker = null;
    },
  };
}
