import SpokenText from "./SpokenText";
import { stopChatSpeech } from "#lib/chat-speech";
import { estimatedSpokenOffset, spokenWordCount } from "#lib/spoken-progress";
/**
 * Voice messages and files in a chat bubble (docs/specs/chat-files.md).
 *
 * Voice: play/pause, the waveform from the message (computed on the sender's device) whose played
 * part grows smoothly and which can be dragged or tapped to seek (also arrow keys), the time, and
 * the playback speed (1×, 1.5×, 2×). One plays at a time; when one ends, the next voice message
 * from the same sender plays by itself (`voice-playback.ts`). An on-device summary replaces the
 * transcript when ready, with a link to read the full text. Otherwise the entire transcript is shown.
 * Files: an icon for the type, the name, the size and Download; a PDF opens in the full-screen
 * viewer. Apps, scripts and archives warn before they are saved (nothing encrypted can be checked).
 * Apple: `ChatFileViews.swift`.
 */
import { useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent } from "react";
import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { chatMediaBlob, chatMediaFilename, chatMediaUrl, mediaClock } from "#lib/chat-media";
import { allowMedia, mediaPolicy } from "#lib/media-sync";
import { fileKind, fitBars, formatBytes, isPdf, riskyFile, riskyWarning } from "#lib/chat-files";
import { notify } from "#lib/demo";
import { ended, paused as pausedNow, playing as playingNow, sameSlot, useVoicePlayback, type VoiceSlot } from "#lib/voice-playback";
import { prepareVoiceSilence } from "#lib/voice-silence-audio";
import { cancelSummary, loadSummary, runSummary, shareTo, summaryKey, useSharedSummary, useSummary, useSummaryRequest } from "#lib/summaries";
import { summaryParagraph } from "#lib/message-summary";
import { compactVoiceTime, cutsCoverSpeech, originalVoiceTime, type SilenceCut } from "#lib/voice-silence";
import { prepareVoiceTiming, transcribeHere, useRoughState, useVoiceTimings, useVoiceTranscript } from "#lib/voice-transcripts";
import MessageSummary, { SummaryProgress, summaryNote } from "./MessageSummary";
import { errorCode, friendlyError } from "#lib/backend/errors";
import type { ChatMedia, Conversation, Message } from "#lib/types";
import { t, useLanguage } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import { communityMediaProtected } from "./ChatPhotoProtection";
import "./ChatFiles.css";

interface Props {
  chat: Conversation;
  message: Message;
  /** Opens a PDF in the full-screen viewer. */
  onOpen: (index: number) => void;
  /** The sender's failed upload: try again. */
  onRetry?: () => void;
  /** Bullets already available to this view, indexed by attachment. */
  selectingText?: boolean;
  voiceSummaries?: Readonly<Record<number, readonly string[]>>;
}

type TranscriptWord = import("#lib/whistle/engine").TranscriptWord;

const SPEEDS = [1, 1.5, 2];
const NO_CUTS: readonly SilenceCut[] = [];

export function VoiceBars({ bars }: { bars: readonly number[] }) {
  const row = (layer: "base" | "played") => (
    <div className="cf-bars" data-layer={layer} aria-hidden={layer === "played" || undefined} data-component="ChatFiles">
      {bars.map((bar, i) => <span key={i} style={{ height: `${12 + (bar / 255) * 88}%` }} data-component="ChatFiles" />)}
    </div>
  );
  return <>{row("base")}{row("played")}</>;
}

export function Voice({ chat, message, index, item, summary, selectingText }: {
  chat: Conversation; message: Message; index: number; item: ChatMedia; summary?: readonly string[]; selectingText?: boolean;
}) {
  const audio = useRef<HTMLAudioElement>(null);
  const [playing, setPlaying] = useState(false);
  const [time, setTime] = useState(0);
  const [transcriptTime, setTranscriptTime] = useState<number>();
  const [speed, setSpeed] = useState(1);
  const [wanted, setWanted] = useState(false);
  const [original, setOriginal] = useState(false);
  const position = useRef(0);
  const [prepared, setPrepared] = useState<{
    source: string; url?: string; cuts: SilenceCut[]; originalDuration: number; bars?: number[];
  }>();

  const slot: VoiceSlot = { chatId: chat.id, messageId: message.id, index };
  const playback = useVoicePlayback();
  const mine = message.authorId === "me";
  const [acceptedUnchecked, setAcceptedUnchecked] = useState(false);
  const requireOpen = communityMediaProtected(chat, message) && !acceptedUnchecked;
  const transcript = useVoiceTranscript(chat, message, index, item);
  const timings = useVoiceTimings(chat.id, message.id, index, transcript);
  const sharedVoice = useSharedSummary(message.id, `voice-${index}`);
  // The audio is decrypted when you first press play (the waveform is already in the message).
  const source = wanted ? chatMediaUrl(chat, message, index, "full") : null;
  const sourceUrl = source?.url;
  const ready = prepared?.source === sourceUrl ? prepared : undefined;
  const analysing = !!sourceUrl && !ready;
  const originalDuration = ready?.originalDuration ?? item.duration ?? 0;
  // Pauses that hold words the transcript heard are not pauses: then no skipping, and the real length.
  const speech = !!ready && cutsCoverSpeech(ready.cuts, ready.originalDuration, timings,
    transcript?.text.trim() ? transcript.text.trim().split(/\s+/u).length : 0);
  const skippable = !!ready?.cuts.length && !speech;
  const cuts = original || !skippable ? NO_CUTS : ready.cuts;
  const playerUrl = ready ? (!original && skippable && ready.url ? ready.url : sourceUrl) : undefined;
  const duration = compactVoiceTime(originalDuration, cuts);
  const displayTime = compactVoiceTime(time, cuts);

  useEffect(() => {
    if (!sourceUrl) return;
    const controller = new AbortController();
    let compactUrl: string | undefined;
    void prepareVoiceSilence(sourceUrl, { chatId: chat.id, messageId: message.id, index }, !message.expiry, controller.signal)
      .then(({ wav, ...result }) => {
        if (controller.signal.aborted) return;
        compactUrl = wav ? URL.createObjectURL(new Blob([wav], { type: "audio/wav" })) : undefined;
        setPrepared({ ...result, source: sourceUrl, url: compactUrl });
      }).catch(() => {
        if (!controller.signal.aborted) setPrepared({ source: sourceUrl, cuts: [], originalDuration: item.duration ?? 0 });
      });
    return () => {
      controller.abort();
      if (compactUrl) URL.revokeObjectURL(compactUrl);
    };
  }, [sourceUrl, chat.id, message.id, index, item.duration, !!message.expiry]);
  useEffect(() => {
    if (playing && source?.url && transcript && !timings) void prepareVoiceTiming(chat, message, index, transcript);
  }, [playing, source?.url, transcript, timings]);
  // Unknown senders (and the auto-download settings): a download button instead of play.
  const tap = !wanted && mediaPolicy(chat, message, index) === "tap";
  // The sender's 64 bars, resampled to what fits (3 px bars, 2 px gaps), so the whole message
  // shows on a phone instead of its end being cut off.
  const wave = useRef<HTMLDivElement>(null);
  const [fit, setFit] = useState(0);
  useEffect(() => {
    const element = wave.current;
    if (!element || typeof ResizeObserver === "undefined") return;
    const measure = () => setFit(Math.max(8, Math.floor((element.clientWidth + 2) / 5)));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  const raw = (!original && ready?.bars) || (item.waveform?.length ? item.waveform : Array.from({ length: 48 }, () => 40));
  const bars = fit ? fitBars(raw, fit) : raw;
  const share = duration ? Math.min(1, displayTime / duration) : 0;

  const current = sameSlot(playback.current, slot);
  useEffect(() => {
    if (!current) {
      audio.current?.pause();
      setPlaying(false);
      return;
    }
    if (requireOpen || tap || source?.state === "expired" || source?.state === "unavailable"
        || source?.state === "requested" || source?.state === "failed") {
      pausedNow(slot);
      return;
    }
    if (!wanted) { setWanted(true); return; }
    const element = audio.current;
    if (!element || !playerUrl || !element.paused) return;
    if (playback.auto) {
      element.currentTime = 0;
      position.current = 0;
      setTime(0);
    }
    void element.play().catch(() => pausedNow(slot));
  }, [current, playback.auto, requireOpen, tap, wanted, playerUrl, source?.state]);
  useEffect(() => () => pausedNow({ chatId: chat.id, messageId: message.id, index }), [chat.id, message.id, index]);
  useEffect(() => { if (audio.current) audio.current.playbackRate = speed; }, [speed, playerUrl]);
  // Smooth progress: the played part follows the audio every frame, not every timeupdate (~4/s).
  useEffect(() => {
    if (!playing) return;
    let frame = 0;
    const tick = () => {
      const element = audio.current;
      if (element && !element.paused) setTime(originalVoiceTime(element.currentTime, cuts));
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [playing, cuts]);
  function toggle() {
    if (requireOpen) setAcceptedUnchecked(true);
    if (current) { pausedNow(slot); return; }
    stopChatSpeech();
    allowMedia(chat, message, index);
    setWanted(true);
    playingNow(slot);
    // Keep an already-loaded manual start inside the click's user activation.
    if (audio.current?.src) void audio.current.play().catch(() => pausedNow(slot));
  }
  function switchPauses() {
    if (audio.current) {
      position.current = audio.current.ended ? 0 : originalVoiceTime(audio.current.currentTime, cuts);
      audio.current.pause();
    }
    pausedNow(slot);
    setPlaying(false);
    setTime(position.current);
    setTranscriptTime(position.current);
    setOriginal((value) => !value);
  }
  function seek(seconds: number) {
    const value = Math.max(0, Math.min(duration, seconds));
    const originalTime = originalVoiceTime(value, cuts);
    position.current = originalTime;
    setTime(originalTime);
    setTranscriptTime(originalTime);
    if (audio.current?.src) audio.current.currentTime = value;
  }
  function scrub(event: PointerEvent<HTMLDivElement>) {
    if (event.type === "pointermove" && !(event.buttons & 1)) return;
    const box = event.currentTarget.getBoundingClientRect();
    seek(((event.clientX - box.left) / box.width) * duration);
  }
  function keys(event: KeyboardEvent<HTMLDivElement>) {
    const step = event.key === "ArrowRight" ? 5 : event.key === "ArrowLeft" ? -5 : 0;
    if (step) { event.preventDefault(); seek(displayTime + step); }
    if (event.key === "Home") { event.preventDefault(); seek(0); }
    if (event.key === "End") { event.preventDefault(); seek(duration); }
  }
  if (source?.state === "expired")
    return <p className="cf-expired" data-component="ChatFiles">{t("chats.voiceExpired")}</p>;
  if (source?.state === "requested")
    return <p className="cf-expired" role="status" data-component="ChatFiles">{t("chats.voiceRequested")}</p>;
  if (source?.state === "unavailable")
    return <p className="cf-expired" role="status" data-component="ChatFiles">{t("chats.voiceNotHere")}</p>;
  return (
    <div className="cf-voice" data-playing={playing || undefined} data-component="ChatFiles">
      {requireOpen && <span className="cf-time">{t("groups.communityReviewUnchecked")}</span>}
      <button type="button" className="cf-play" aria-label={requireOpen ? t("groups.communityReviewContinue") : tap ? (item.size ? t("chats.a11yDownloadVoiceSize", { size: formatBytes(item.size) }) : t("chats.a11yDownloadVoice")) : current ? t("chats.a11yPauseVoice") : t("chats.a11yPlayVoice")}
        onClick={toggle} data-tap={tap || undefined} data-component="ChatFiles">
        {wanted && (source?.state === "loading" || analysing) ? <span className="cf-spinner" aria-hidden="true" data-component="ChatFiles" />
          : tap ? <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
          : current ? <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path fill="currentColor" d="M7 5h4v14H7zm6 0h4v14h-4z" /></svg>
          : <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path fill="currentColor" d="M8 5.5v13l11-6.5z" /></svg>}
      </button>
      {/* Tap or drag to seek. The bright copy of the bars is clipped at the position, so the
          played part grows smoothly, also within a bar. */}
      <div ref={wave} className="cf-wave" role="slider" tabIndex={0} aria-label={t("chats.a11yVoicePosition")} aria-valuemin={0} aria-valuemax={Math.round(duration)}
        aria-valuenow={Math.round(displayTime)} aria-valuetext={t("chats.voicePositionValue", { time: mediaClock(displayTime), duration: mediaClock(duration) })}
        onPointerDown={(event) => { event.currentTarget.setPointerCapture(event.pointerId); scrub(event); }} onPointerMove={scrub} onKeyDown={keys}
        style={{ ["--played" as string]: `${share * 100}%` }} data-component="ChatFiles">
        <VoiceBars bars={bars} />
      </div>
      <span className="cf-time" data-component="ChatFiles">{mediaClock(playing || displayTime ? displayTime : duration)}</span>
      <button type="button" className="cf-speed" aria-label={t("chats.a11yPlaybackSpeed", { speed: formatNumber(speed) })} onClick={() => setSpeed(SPEEDS[(SPEEDS.indexOf(speed) + 1) % SPEEDS.length])} data-component="ChatFiles">
        {formatNumber(speed)}×
      </button>
      {skippable && (
        <button type="button" className="cf-silence" aria-label={t("chats.skipVoicePauses")} aria-pressed={!original}
          onClick={switchPauses} data-component="ChatFiles">
          {t(original ? "chats.voiceOriginalPauses" : "chats.voicePausesSkipped")}
        </button>
      )}
      {playerUrl ? (
        <audio key={playerUrl} ref={audio} src={playerUrl} preload="auto"
          onLoadedMetadata={({ currentTarget }) => { currentTarget.currentTime = compactVoiceTime(position.current, cuts); }}
          onPlay={({ currentTarget }) => {
            if (current) { setPlaying(true); setTranscriptTime(originalVoiceTime(currentTarget.currentTime, cuts)); }
            else currentTarget.pause();
          }}
          onPause={({ currentTarget }) => {
            if (audio.current !== currentTarget) return;
            setPlaying(false);
            if (!currentTarget.ended) pausedNow(slot);
          }}
          onEnded={() => { position.current = 0; setPlaying(false); setTime(0); setTranscriptTime(Infinity); ended(chat, slot); }}
          onError={() => pausedNow(slot)}
          onTimeUpdate={({ currentTarget }) => {
            if (!currentTarget.ended) {
              position.current = originalVoiceTime(currentTarget.currentTime, cuts);
              setTime(position.current);
              setTranscriptTime(position.current);
            }
          }} data-component="ChatFiles" />
      ) : null}
      {transcript && !requireOpen ? (
        <div className="cf-voice-message" data-component="ChatFiles">
          <MessageSummary key={JSON.stringify([transcript.text, transcript.lang])} text={transcript.text} lang={transcript.lang}
            chatId={chat.id} messageId={message.id} part={`voice-${index}`} shared={sharedVoice} auto suppliedSummary={summary}
            followingPlayback={playing} forceFull={selectingText}>
            <Transcript text={transcript.text} lang={transcript.lang} rough={transcript.rough} timings={timings}
              time={selectingText ? undefined : playing ? time : transcriptTime} duration={originalDuration} full messageSelectable />
          </MessageSummary>
        </div>
      )
        : !mine ? <TranscribeHere chat={chat} message={message} index={index} /> : null}
    </div>
  );
}

/**
 * No transcript yet (docs/specs/voice-transcription.md "Web"): a rough one can be made right here.
 * The transcriber (WASM and a one-time 17 MB model, cached) loads only when this is pressed; the
 * audio and text stay in this browser.
 */
function TranscribeHere({ chat, message, index }: { chat: Conversation; message: Message; index: number }) {
  const state = useRoughState(chat.id, message.id, index);
  if (state?.phase === "working") {
    return (
      <div className="cf-rough-busy" role="status" data-component="ChatFiles">
        <span className="cf-spinner" aria-hidden="true" data-component="ChatFiles" /> {t("chats.transcribingHere")}
      </div>
    );
  }
  // This build has no transcriber (WASM or model missing): as before, the app transcribes.
  if (state?.phase === "failed" && /^transcriber_(unavailable|model_unavailable)$/.test(state.error)) {
    return <small className="cf-transcribe-note" data-component="ChatFiles">{t("chats.openAppToTranscribe")}</small>;
  }
  if (state?.phase === "failed" && state.error === "transcriber_empty") {
    return <small className="cf-transcribe-note" data-component="ChatFiles">{t("chats.noSpeech")}</small>;
  }
  return (
    <div className="cf-transcribe-here" data-component="ChatFiles">
      <button type="button" onClick={() => void transcribeHere(chat, message, index)} data-component="ChatFiles">
        {state?.phase === "failed" ? t("chats.transcribeRetry") : t("chats.transcribeHere")}
      </button>
      <small data-component="ChatFiles">{t("chats.roughNote")}</small>
    </div>
  );
}

type TranscriptProps = {
  text: string; lang?: string; rough?: boolean; timings?: TranscriptWord[]; time?: number;
  duration?: number; followingPlayback?: boolean;
};

export function Transcript({ text, lang, rough, timings, time, duration, followingPlayback, full, messageSelectable }: TranscriptProps & { full?: boolean; messageSelectable?: boolean }) {
  const clean = text.trim();
  const segments = useMemo(() => clean.split(/(\s+)/u), [clean]);
  const aligned = useMemo(() => timings && segments.length === timings.length * 2 - 1
    && timings.every((word, i) => word.word.trim() === segments[i * 2]) ? timings : undefined, [segments, timings]);
  const wordEnds = useMemo(() => Array.from(clean.matchAll(/\S+/gu), (word) => word.index + word[0].length), [clean]);
  const progressive = duration !== undefined && time !== undefined;
  const following = time !== undefined && (followingPlayback ?? !!aligned);
  const active = time === undefined || duration !== undefined ? -1
    : aligned?.findIndex((word) => word.start <= time && time < word.end) ?? -1;
  const spokenEnd = time === undefined ? 0 : time === Infinity ? clean.length
    : aligned ? wordEnds[spokenWordCount(aligned, time) - 1] ?? 0 : estimatedSpokenOffset(wordEnds, time, duration ?? 0);
  const [open, setOpen] = useState(false);
  const [long, setLong] = useState(false);
  const body = useRef<HTMLParagraphElement>(null);
  const expanded = full || open || following;
  useEffect(() => {
    const element = body.current;
    if (!element || expanded) return;
    const measure = () => setLong(element.scrollHeight > element.clientHeight + 1);
    measure();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, [text, expanded]);
  return (
    <div className="cf-transcript" data-open={expanded || undefined} data-component="ChatFiles">
      <p ref={body} data-message-selectable={messageSelectable || undefined} lang={lang} aria-label={t("chats.a11yTranscript")} data-component="ChatFiles" className={progressive ? "speech-progress" : undefined}>
        {duration !== undefined ? <SpokenText text={clean} through={progressive ? spokenEnd : undefined} />
          : active < 0 ? clean : <>{segments.slice(0, active * 2).join("")}<mark>{segments[active * 2]}</mark>{segments.slice(active * 2 + 1).join("")}</>}
      </p>
      {!full && !following && (long || open) ? (
        <button type="button" aria-expanded={open} onClick={() => setOpen(!open)} data-component="ChatFiles">{open ? t("common.showLess") : t("common.showMore")}</button>
      ) : null}
      {rough ? <small className="cf-rough" title={t("chats.roughTranscriptHint")} data-component="ChatFiles">{t("chats.roughTranscript")}</small> : null}
    </div>
  );
}

function FileIcon({ name, mime }: { name: string; mime?: string }) {
  const kind = fileKind(name, mime);
  const label = kind === "file" || kind === "code" ? (name.split(".").pop() ?? "").slice(0, 4).toUpperCase() || "FILE" : kind.toUpperCase();
  return (
    <span className="cf-icon" data-kind={kind} aria-hidden="true" data-component="ChatFiles">
      <svg viewBox="0 0 32 40" width="32" height="40"><path d="M3 1h18l8 8v28a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V3a2 2 0 0 1 2-2z" fill="currentColor" opacity=".16" /><path d="M21 1v8h8" fill="none" stroke="currentColor" strokeWidth="1.6" /></svg>
      <small data-component="ChatFiles">{label.slice(0, 5)}</small>
    </span>
  );
}

export function RiskyFileDialog({ name, onCancel, onConfirm }: { name: string; onCancel: () => void; onConfirm: () => void }) {
  useLanguage();
  return (
    <Modal aria-labelledby="risky-title" className="cf-risky" onClose={onCancel} role="alertdialog" data-component="ChatFiles">
      <h2 id="risky-title" data-component="ChatFiles">{t("chats.riskyTitle")}</h2>
      <p data-component="ChatFiles">{riskyWarning(name)}</p>
      <div className="cf-risky-actions" data-component="ChatFiles">
        <button type="button" onClick={onCancel} autoFocus data-component="ChatFiles">{t("common.cancel")}</button>
        <button type="button" className="danger" onClick={onConfirm} data-component="ChatFiles">{t("chats.downloadAnyway")}</button>
      </div>
    </Modal>
  );
}

export function FileRow({ chat, message, index, item, onOpen }: { chat: Conversation; message: Message; index: number; item: ChatMedia; onOpen: () => void }) {
  const [warning, setWarning] = useState(false);
  const [busy, setBusy] = useState(false);
  const name = item.filename ?? chatMediaFilename(message, index);
  const pdf = isPdf(name, item.mime);
  const community = communityMediaProtected(chat, message);
  const thumb = item.thumbnail && !community ? chatMediaUrl(chat, message, index, "thumb").url : undefined;
  const viewable = pdf || !!item.thumbnail;
  async function save() {
    setWarning(false);
    setBusy(true);
    try {
      const blob = await chatMediaBlob(chat, message, index);
      const href = URL.createObjectURL(blob);
      const link = Object.assign(document.createElement("a"), { href, download: name });
      document.body.append(link);
      link.click();
      link.remove();
      setTimeout(() => URL.revokeObjectURL(href), 1000);
    } catch (error) {
      notify(/^410\b|expired/.test((error as Error).message)
        ? /requested/.test((error as Error).message) ? t("chats.fileRequested", { file: name }) : t("chats.fileGone", { file: name })
        : t("chats.fileDownloadError", { file: name }));
    } finally {
      setBusy(false);
    }
  }
  const download = () => (riskyFile(name) ? setWarning(true) : void save());
  return (
    <div className="cf-file" data-pdf-preview={pdf && !!thumb ? "" : undefined} data-component="ChatFiles">
      {pdf && thumb && (
        <button type="button" className="cf-pdf-preview" onClick={onOpen} aria-label={t("chats.previewOf", { file: name })} data-component="ChatFiles">
          <img className="cf-document-thumb" src={thumb} alt="" />
        </button>
      )}
      {(() => {
        const body = (
          <>
            {pdf && thumb ? null : thumb ? <img className="cf-document-thumb" src={thumb} alt="" /> : <FileIcon name={name} mime={item.mime} />}
            <span className="cf-file-text" data-component="ChatFiles">
              <strong data-component="ChatFiles">{name}</strong>
              <small data-component="ChatFiles">{[item.size ? formatBytes(item.size) : null, item.pages ? t("chats.pageCount", { count: item.pages }) : null, riskyFile(name) ? t("chats.checkBeforeOpening") : null].filter(Boolean).join(" · ")}</small>
            </span>
          </>
        );
        return viewable ? (
          <button type="button" className="cf-file-main" onClick={onOpen}
            aria-label={t("chats.a11yOpenFile", { file: name, size: item.size ? formatBytes(item.size) : t("chats.fileWord") })} data-component="ChatFiles">{body}</button>
        ) : <span className="cf-file-main" data-component="ChatFiles">{body}</span>;
      })()}
      <button type="button" className="cf-download" aria-label={t("chats.a11yDownloadFile", { file: name })} onClick={download} disabled={busy} data-component="ChatFiles">
        {busy ? <span className="cf-spinner" aria-hidden="true" data-component="ChatFiles" />
          : <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>}
      </button>
      {pdf && !community && <DocumentSummary chat={chat} message={message} index={index} legacy={item.summary} />}
      {warning ? <RiskyFileDialog name={name} onCancel={() => setWarning(false)} onConfirm={() => void save()} /> : null}
    </div>
  );
}

/**
 * A PDF's summary: only on request ("Summarize" in the message menu), made on this device from its pages
 * with real progress, kept sealed in this browser. Older messages may carry one their sender made.
 */
function DocumentSummary({ chat, message, index, legacy }: { chat: Conversation; message: Message; index: number; legacy?: readonly string[] }) {
  const part = `pdf-${index}`;
  const key = summaryKey(chat.id, message.id, part);
  const state = useSummary(key);
  const request = useSummaryRequest(key);
  const shared = useSharedSummary(message.id, part);
  const context = { id: `pdf:${message.id}:${index}` };
  useEffect(() => { void loadSummary(key, context, shareTo(chat.id, { target: message.id, part }, false), !!shared); }, [key]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (!request) return;
    void runSummary(key, "document", undefined,
      async (signal, progress) => (await import("#lib/document-preview")).pdfSummaryText(await chatMediaBlob(chat, message, index), signal, progress),
      { context, share: shareTo(chat.id, { target: message.id, part }, !!shared || !!legacy?.length || state.status === "done") });
  }, [request]); // eslint-disable-line react-hooks/exhaustive-deps
  const text = state.status === "done" ? state.text : shared?.text ?? (legacy?.length ? summaryParagraph(legacy) : "");
  const note = state.status === "done" ? summaryNote("browser") : shared ? summaryNote(shared.model) : null;
  return (
    <>
      {state.status === "working" && <SummaryProgress progress={state.progress} onCancel={() => cancelSummary(key)} />}
      {text && (
        <div className="cf-document-summary" data-component="ChatFiles">
          <strong><span aria-hidden="true">✦ </span>{t("voice.summaryTitle")}</strong>
          <p>{text}</p>
          {note && <p className="message-summary-note">{note}</p>}
        </div>
      )}
      {state.status === "failed" && request > 0 && <p className="message-summary-note" role="status">{t("voice.summaryTooShort")}</p>}
    </>
  );
}

export default function ChatFiles({ chat, message, onOpen, onRetry, voiceSummaries, selectingText }: Props) {
  useStore();
  useLanguage();
  const entries = (message.media ?? []).map((item, index) => ({ item, index })).filter(({ item }) => item.kind === "audio" || item.kind === "file");
  if (!entries.length) return null;
  const upload = message.upload;
  const onlyFiles = (message.media ?? []).every((item) => item.kind === "audio" || item.kind === "file");
  return (
    <div className="cf" data-component="ChatFiles">
      {entries.map(({ item, index }) => item.kind === "audio"
        ? <Voice key={index} chat={chat} message={message} index={index} item={item} summary={voiceSummaries?.[index]} selectingText={selectingText} />
        : <FileRow key={index} chat={chat} message={message} index={index} item={item} onOpen={() => onOpen(index)} />)}
      {upload && onlyFiles ? (
        <div className="cf-upload" role="status" data-phase={upload.phase} data-component="ChatFiles">
          {upload.phase === "failed" ? (
            <>
              <button type="button" onClick={onRetry} data-component="ChatFiles">{t("chats.notSentRetry")}</button>
              {/* Why it failed, so a failure can be told apart (Apple: ChatFilesUploadRow). */}
              {upload.error ? (
                <small className="cf-upload-error" data-component="ChatFiles">
                  {friendlyError(upload.error, t("chats.sendFailed"))} ({errorCode(upload.error)})
                </small>
              ) : null}
            </>
          ) : (
            <span data-component="ChatFiles">
              {upload.phase === "preparing" ? t("chats.preparing") : upload.phase === "sending" ? t("chats.sending")
                : t("chats.uploading", { percent: upload.total ? Math.round((100 * upload.done) / upload.total) : 0 })}
            </span>
          )}
          {upload.phase === "uploading" ? <progress max={upload.total || 1} value={upload.done} aria-label={t("chats.a11yUploadProgress")} data-component="ChatFiles" /> : null}
        </div>
      ) : null}
    </div>
  );
}
