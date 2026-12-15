import BottomSheet from "./BottomSheet";
import SketchEditor from "./SketchEditor";
import ComposerActionRow, { ComposerActionIcon, type ComposerAction } from "./ComposerActionRow";
import PlacePicker from "./PlacePicker";
import { chatPlace, type ChatPlace } from "#lib/chat-place";
import PostPollEditor, { blankQuestion } from "./PostPollEditor";
import { projectCover } from "./StoryView";
import { Suspense, lazy, useEffect, useId, useLayoutEffect, useRef, useState, type ChangeEvent, type KeyboardEvent } from "react";
import { isChatMediaFile, mediaClock, MAX_CHAT_MEDIA, type PreparedChatMedia } from "#lib/chat-media";
import { isSvgFile } from "#lib/svg-attachments";
import { useStore } from "#lib/store";
import { t, useLanguage } from "#lib/i18n";
import { useLocalValue } from "./component-state";
import "./MessageComposer.css";
import Icon from "./Icon";
import { easeInOut, reducedMotion } from "#lib/motion";
import type { ChatMediaPolicy, LinkPreview, MeetingPlace, MessageMention, MessageSticker, PostPollDefinition } from "#lib/types";
import { canFetchLinkPreview, fetchLinkPreview, standaloneChatLink } from "#lib/link-preview";
import { ownMessageSticker } from "#lib/sticker-library";
import { chatFileSizeError, MAX_VOICE_SECONDS, VOICE_WARN_SECONDS, type PreparedChatFile } from "#lib/chat-files";
import {
  cancelRecording, chooseOriginalVoice, clearPreview, pauseRecording, restoreVoiceDraft, resumeRecording, showingChat, startRecording, stopRecording, useVoice,
  voiceState, type VoiceLive, type VoicePreview,
} from "#lib/voice-session";
import { holdOffset, holdOutcome, isTap, HOLD_CANCEL_PX, HOLD_LOCK_PX } from "#lib/voice-hold";
import { demo, notify } from "#lib/demo";
import ChatMediaComposer from "./ChatMediaComposer";
import ChatCamera, { cameraAvailability, type CameraAvailability } from "./ChatCamera";
import { takeVideoMessage, videoMessage, VIDEO_MESSAGE_SECONDS } from "#lib/calls/leave-message";
import ChatLinkCard from "./ChatLinkCard";
import { congressEvents } from "#lib/conference-schedule";
import { itemProjects } from "#lib/gatherings";
import { projectOptions } from "#lib/post-gatherings";
import MentionPicker from "./MentionPicker";
import MentionCard from "./MentionCard";
import { backend } from "#lib/backend";
import { circleContext } from "#lib/circles";
import { knownCity } from "#lib/places";
import { insertMention, mentionCandidates, mentionQuery, mentionsInText, projectMention, type MentionCandidate } from "#lib/chat-mentions";

import MessageSchedule from "./MessageSchedule";
import { useScheduleHold } from "#lib/use-schedule-hold";
import type { MessageSchedules } from "#lib/scheduled-messages";

// The emoji/sticker panel loads with its first opening, not with every chat.
const EmojiPanel = lazy(() => import("./EmojiPanel"));

export interface MessageDraft {
  text: string;
  mentions: MessageMention[];
}

interface Props {
  draft?: MessageDraft;
  /** `mentions`: the spaces and events named with "@" (docs/specs/chat-mentions.md). */
  onSend: (text: string, preview?: LinkPreview, mentions?: MessageMention[]) => void | Promise<void>;
  onSharePlace?: (place: ChatPlace) => void | Promise<void>;
  /** Typing "@" opens the space and event picker (chats; not message requests). */
  mentions?: boolean;
  schedules?: MessageSchedules;
  scheduleReplyTo?: string;
  onScheduled?: () => void;
  /** Tapping a sticker in the panel sends it as its own message. */
  /**
   * Photos and videos (several at once) and other files; the draft is the caption. `prepared`
   * holds the photos and videos already prepared on this device (`prepareMedia`), in order.
   */
  onSendFile?: (text: string, files: File[], prepared?: PreparedChatMedia[], expiry?: ChatMediaPolicy) => Promise<void>;
  /** Prepare a photo or video as soon as it is chosen (sizes, thumbnail), with progress 0…1. */
  mediaSettings?: { canExpire: boolean };
  prepareMedia?: (file: File, onProgress: (share: number) => void) => Promise<PreparedChatMedia>;
  onSticker?: (sticker: MessageSticker) => void;
  disabled?: boolean;
  /** Files are for accounts only: the attach button stays visible but disabled, with this hint. */
  attachLockedReason?: string;
  onLockedAttachment?: () => void;
  /**
   * A recorded voice message (docs/specs/chat-files.md): the microphone button records, Pause
   * lets the user play the recording, and Send sends it. Voice messages count as files (accounts only).
   */
  onSendVoice?: (voice: PreparedChatFile) => Promise<void>;
  /**
   * The chat this composer writes to: its recording lives at app level (voice-session.ts), so it
   * keeps running while you move around the app, and its draft is restored here.
   */
  voiceChat?: { id: string; title: string };
}

type VoiceView = VoiceLive | ({ phase: "preview" } & VoicePreview);

/** The recording time, or the time left once the soft limit is close ("0:30 left"). */
function VoiceTimer({ elapsed }: { elapsed: number }) {
  const left = MAX_VOICE_SECONDS - elapsed;
  const warn = left <= VOICE_WARN_SECONDS;
  return (
    <span className="voice-time" role="timer" aria-label={t("chats.a11yRecordingTime")} data-warn={warn || undefined} data-component="MessageComposer">
      {warn ? t("chats.voiceTimeLeft", { time: mediaClock(Math.max(0, left)) }) : mediaClock(elapsed)}
    </span>
  );
}

/** Send button entrance: a quick ease-out with a slight spring. */
const SPRING = "cubic-bezier(0.34, 1.4, 0.64, 1)";
let micHintSeen = false;

const touchFirst = () => typeof window !== "undefined" && window.matchMedia("(pointer: coarse)").matches;

/**
 * Message field with an emoji/sticker panel that takes the keyboard's place, and a Send
 * button that only appears when there is something to send (the field widens otherwise).
 */
/** A chosen file: photos and videos are prepared on this device right away. */
interface Attachment {
  id: string;
  file: File;
  kind: "image" | "video" | "file";
  status: "preparing" | "ready" | "failed";
  progress: number;
  prepared?: PreparedChatMedia;
  thumb?: string;
  duration?: number;
}

export default function MessageComposer(props: Props) {
  useStore();
  useLanguage();
  const { onSend, onSendFile, onSticker, disabled = false, attachLockedReason, onLockedAttachment, prepareMedia, onSendVoice, voiceChat } = props;
  const voices = useVoice();
  const voiceChatId = voiceChat?.id;
  const livePreview = voiceChatId ? voices.previews[voiceChatId] : undefined;
  const voice: VoiceView | null = voices.live && voices.live.chatId === voiceChatId ? voices.live
    : livePreview ? { phase: "preview", ...livePreview } : null;
  // Press and hold: the finger's slide (dx left, dy up) while held; null when not holding.
  const [hold, setHold] = useState<{ dx: number; dy: number; x: number; y: number } | null>(null);
  const [previewPlaying, setPreviewPlaying] = useState(false);
  const previewAudio = useRef<HTMLAudioElement>(null);
  const [attachments, setAttachments] = useState<Attachment[]>([]);
  const [sketch, setSketch] = useState(false);
  const [toolsOpen, setToolsOpen] = useState(false);
  const [secondaryPanel, setSecondaryPanel] = useState<"location" | "poll" | "project" | "schedule" | null>(null);
  const [sharingPlace, setSharingPlace] = useState(false);
  const [sharedPlace, setSharedPlace] = useState<MeetingPlace | null>(null);
  const [poll, setPoll] = useState<PostPollDefinition>({ questions: [blankQuestion()] });
  const [mediaDraft, setMediaDraft] = useState<File[]>();
  const jobs = useRef(new Map<string, Promise<void>>());
  // The latest list (preparations finish while Send waits for them).
  const attachmentsRef = useRef(attachments);
  attachmentsRef.current = attachments;
  const attachHint = useLocalValue(false);
  // The locked hint is a tooltip: it shows on tap for about 3 s, and while a mouse hovers.
  const hintTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  function showHint(seconds = 3) {
    attachHint.current = true;
    if (hintTimer.current) clearTimeout(hintTimer.current);
    hintTimer.current = seconds ? setTimeout(() => { attachHint.current = false; hintTimer.current = null; }, seconds * 1000) : null;
  }
  function openLockedAttachment() {
    if (onLockedAttachment) onLockedAttachment();
    else showHint();
  }
  function hideHint() {
    if (hintTimer.current) clearTimeout(hintTimer.current);
    hintTimer.current = null;
    attachHint.current = false;
  }
  useEffect(() => () => { if (hintTimer.current) clearTimeout(hintTimer.current); }, []);
  const hintHover = attachLockedReason ? {
    onPointerEnter: (event: { pointerType: string }) => { if (event.pointerType === "mouse") showHint(0); },
    onPointerLeave: (event: { pointerType: string }) => { if (event.pointerType === "mouse") hideHint(); },
  } : {};
  const draftRef = useLocalValue(props.draft?.text ?? "");
  function setDraft(text: string) {
    draftRef.current = text;
    if (props.draft) props.draft.text = text;
  }
  // "@" mentions: the query being typed, the highlighted row and what was picked so far.
  const [mention, setMention] = useState<{ start: number; caret: number; query: string } | null>(null);
  const [mentionActive, setMentionActive] = useState(0);
  const chosenMentions = useRef<MessageMention[]>(props.draft?.mentions ?? []);
  function setChosenMentions(mentions: MessageMention[]) {
    chosenMentions.current = mentions;
    if (props.draft) props.draft.mentions = mentions;
  }
  const mentionListId = useId();
  const selectedMentions = mentionsInText(draftRef.current, chosenMentions.current);
  const available = (kind: MessageMention["kind"], id: string) => !selectedMentions.some((item) => item.kind === kind && item.id === id);
  const mentionResults = mention && props.mentions ? mentionCandidates(mention.query, {
    spaces: demo.spaces.filter(({ id }) => available("space", id)),
    events: [...demo.events, ...congressEvents].filter(({ id }) => available("event", id)),
    projects: [...demo.projects, ...itemProjects.values()].filter(({ id }) => available("project", id)),
    meId: demo.me.id, here: knownCity(circleContext(demo.me).city),
  }) : null;
  const mentionRows: MentionCandidate[] = mentionResults ? [...mentionResults.spaces, ...mentionResults.events, ...mentionResults.projects] : [];
  const mentionsLoaded = useRef(false);
  useEffect(() => {
    // The picker searches this device's lists; load them once if this session hasn't yet
    // (the same list requests the Spaces and Events pages make, without the chat).
    if (!mention || mentionsLoaded.current) return;
    mentionsLoaded.current = true;
    if (!demo.spaces.length) void backend().spaces?.refresh().catch(() => undefined);
    if (!demo.events.length) void backend().events?.refresh().catch(() => undefined);
    void backend().projects?.of("me").catch(() => undefined);
  }, [mention]);
  function trackMention(field: HTMLTextAreaElement) {
    if (!props.mentions) return;
    const caret = field.selectionStart ?? field.value.length;
    const found = field.selectionStart === field.selectionEnd ? mentionQuery(field.value, caret, chosenMentions.current.map((m) => m.name)) : null;
    setMention((current) => {
      if (!found) return null;
      if (current?.start !== found.start || current.query !== found.query) setMentionActive(0);
      return { ...found, caret };
    });
  }
  function pickMention(candidate: MentionCandidate) {
    if (!mention) return;
    const next = insertMention(draftRef.current, mention.start, mention.caret, candidate.mention.name);
    setDraft(next.text);
    setChosenMentions([...chosenMentions.current.filter((m) => !(m.kind === candidate.mention.kind && m.id === candidate.mention.id)), candidate.mention]);
    setMention(null);
    requestAnimationFrame(() => {
      const field = inputRef.current;
      if (!field) return;
      field.focus();
      field.setSelectionRange(next.caret, next.caret);
    });
  }
  const draftMentions = props.mentions ? mentionsInText(draftRef.current, chosenMentions.current) : [];
  const attachmentRef = useLocalValue("");
  const linkRequest = useRef<AbortController | null>(null);
  const [linkPreview, setLinkPreview] = useState<{ href: string; data?: LinkPreview; loading: boolean }>();
  const draftAddress = voice || attachments.length || attachmentRef.current || mediaDraft ? undefined : standaloneChatLink(draftRef.current);
  const draftHref = draftAddress?.href;
  const currentPreview = linkPreview?.href === draftHref ? linkPreview : undefined;
  useEffect(() => {
    setLinkPreview(undefined);
    return () => linkRequest.current?.abort();
  }, [draftHref]);

  async function addLinkPreview(url: URL) {
    linkRequest.current?.abort();
    const request = new AbortController();
    linkRequest.current = request;
    setLinkPreview({ href: url.href, loading: true });
    const data = await fetchLinkPreview(url, request.signal).catch(() => undefined);
    if (!request.signal.aborted) setLinkPreview({ href: url.href, loading: false, data });
  }
  const panelRef = useLocalValue(false);
  // Mounted after the first opening, so closing can animate.
  const panelMountedRef = useLocalValue(false);
  const sendingRef = useLocalValue(false);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const cameraInputRef = useRef<HTMLInputElement>(null);
  // The camera button (next to the emoji button, left of the microphone): hidden without a camera.
  const [cameraKind, setCameraKind] = useState<CameraAvailability>("none");
  const [cameraOpen, setCameraOpen] = useState(false);
  /** "Record a video message" from an unanswered video call: the camera opens recording. */
  const [callVideo, setCallVideo] = useState<{ stream: MediaStream | null } | null>(null);
  useEffect(() => {
    let active = true;
    void cameraAvailability().then((kind) => { if (active) setCameraKind(kind); }, () => undefined);
    const devices = navigator.mediaDevices;
    const refresh = () => void cameraAvailability().then((kind) => { if (active) setCameraKind(kind); }, () => undefined);
    devices?.addEventListener?.("devicechange", refresh);
    return () => { active = false; devices?.removeEventListener?.("devicechange", refresh); };
  }, []);
  const inputRef = useRef<HTMLTextAreaElement>(null);
  const sendRef = useRef<HTMLButtonElement>(null);
  const caret = useRef<number | null>(null);
  const panelId = useId();
  const holding = !!hold && voices.live?.chatId === voiceChatId;
  const hasContent = !!draftRef.current.trim() || !!attachmentRef.current || attachments.length > 0 || voice?.phase === "preview"
    || (!hold && (voice?.phase === "recording" || voice?.phase === "paused"));

  const [scheduleView, setScheduleView] = useState<"new" | null>(null);
  const hintKey = "socialhub.schedule-hint-seen";
  const [scheduleHintDismissed, setScheduleHintDismissed] = useState(() => {
    try { return localStorage.getItem(hintKey) !== null; } catch { return false; }
  });
  const canSchedule = !!props.schedules && !!draftRef.current.trim() && !disabled
    && !attachments.length && !attachmentRef.current && !voice && !mediaDraft;
  const holdToSchedule = useScheduleHold(canSchedule, () => {
    setSecondaryPanel("schedule");
    setScheduleView("new");
  });

  function dismissScheduleHint() {
    setScheduleHintDismissed(true);
    try { localStorage.setItem(hintKey, "1"); } catch { /* Keep the dismissal for this session. */ }
  }

  async function scheduleDraft(dueAt: string) {
    if (!canSchedule || !props.schedules) return;
    const text = draftRef.current.trim();
    await props.schedules.save({
      text, due_at: dueAt, reply_to: props.scheduleReplyTo, link_preview: currentPreview?.data,
      mentions: props.mentions ? mentionsInText(text, chosenMentions.current).map((mention) => ({
        kind: mention.kind, id: mention.id, name: mention.name, starts_at: mention.startsAt, area: mention.area,
      })) : undefined,
    });
    dismissScheduleHint();
    setDraft("");
    setChosenMentions([]);
    setMention(null);
    linkRequest.current?.abort();
    props.onScheduled?.();
  }

  // ---- voice messages (recorded at app level: voice-session.ts; the gesture: voice-hold.ts) ----
  /** Keyboard and assistive technology: the microphone starts a hands-free (locked) recording. */
  function record() {
    if (attachLockedReason) { openLockedAttachment(); return; }
    if (voice || !voiceChat) return;
    if (panelRef.current) closePanel(false);
    setSecondaryPanel(null);
    void startRecording(voiceChat.id, voiceChat.title).then((started) => { if (started) showMicHint(); });
  }
  const micPointerClick = useRef(false);
  const holdGesture = useRef<{ id: number; x: number; y: number; at: number; stop: () => void } | null>(null);
  const [micHint, setMicHint] = useState(false);
  const micHintTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  function showMicHint() {
    const key = "socialhub.voice-tap-hint-seen";
    if (micHintSeen) return;
    try {
      if (localStorage.getItem(key)) return;
      localStorage.setItem(key, "1");
    } catch { /* The in-memory flag still covers this visit. */ }
    micHintSeen = true;
    setMicHint(true);
    if (micHintTimer.current) clearTimeout(micHintTimer.current);
    micHintTimer.current = setTimeout(() => setMicHint(false), 2500);
  }
  function endHold() {
    holdGesture.current?.stop();
    holdGesture.current = null;
    setHold(null);
  }
  // Leaving the chat mid-hold keeps the recording (as if locked); the pill shows it.
  useEffect(() => () => { holdGesture.current?.stop(); if (micHintTimer.current) clearTimeout(micHintTimer.current); }, []);
  function holdStart(event: React.PointerEvent<HTMLButtonElement>) {
    if (event.pointerType === "mouse" && event.button !== 0) return;
    if (attachLockedReason) return;
    if (disabled || sendingRef.current || voice || !voiceChat || holdGesture.current) return;
    event.preventDefault();
    micPointerClick.current = true;
    if (panelRef.current) closePanel(false);
    setSecondaryPanel(null);
    setMicHint(false);
    const rect = event.currentTarget.getBoundingClientRect();
    const x0 = event.clientX, y0 = event.clientY, id = event.pointerId, chatId = voiceChat.id;
    // Only ever this chat's recording (another chat's keeps running: "Finish your voice message first").
    const cancelMine = () => { if (voiceState().live?.chatId === chatId) cancelRecording(); };
    const move = (e: PointerEvent) => {
      if (e.pointerId !== id) return;
      const { dx, dy } = holdOffset(x0, y0, e.clientX, e.clientY);
      const outcome = holdOutcome(dx, dy);
      if (outcome === "cancel") { endHold(); cancelMine(); return; }
      if (outcome === "lock") { endHold(); return; }
      setHold((current) => (current ? { ...current, dx, dy } : current));
    };
    const up = (e: PointerEvent) => {
      if (e.pointerId !== id) return;
      const at = holdGesture.current?.at ?? 0;
      endHold();
      const live = voiceState().live;
      if (live?.chatId !== chatId) return; // Blocked by another chat's recording, or already over.
      if (isTap(performance.now() - at)) { showMicHint(); return; }
      if (live.phase === "starting") { cancelMine(); return; }
      void (async () => {
        const preview = await stopRecording();
        if (preview) await sendVoice(preview);
      })();
    };
    // The browser took the pointer (a system gesture): keep recording, hands-free.
    const lost = (e: PointerEvent) => { if (e.pointerId === id) endHold(); };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", up);
    window.addEventListener("pointercancel", lost);
    holdGesture.current = {
      id, x: x0, y: y0, at: performance.now(),
      stop: () => {
        window.removeEventListener("pointermove", move);
        window.removeEventListener("pointerup", up);
        window.removeEventListener("pointercancel", lost);
      },
    };
    setHold({ dx: 0, dy: 0, x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 });
    void startRecording(voiceChat.id, voiceChat.title).then((started) => {
      if (started && holdGesture.current?.id === id) showMicHint();
      if (!started && holdGesture.current?.id === id) endHold();
    });
  }
  const playbackUrl = voice?.phase === "preview" ? voice.url
    : voice?.phase === "paused" ? voice.playbackUrl : undefined;
  function previewPlayer() {
    return <>
      <button type="button" className="voice-play" disabled={!playbackUrl}
        aria-label={previewPlaying ? t("chats.a11yPausePlayback") : t("chats.a11yPlayRecording")}
        onClick={() => {
          const audio = previewAudio.current;
          if (!audio) return;
          if (audio.paused) void audio.play().catch(() => setPreviewPlaying(false));
          else audio.pause();
        }} data-component="MessageComposer">
        {previewPlaying ? "❚❚" : "▶"}
      </button>
      {playbackUrl && <audio ref={previewAudio} src={playbackUrl} onPlay={() => setPreviewPlaying(true)}
        onPause={() => setPreviewPlaying(false)} onEnded={() => setPreviewPlaying(false)} />}
    </>;
  }
  async function sendVoice(preview: VoicePreview) {
    if (!onSendVoice) return;
    sendingRef.current = true;
    try {
      await onSendVoice(preview.prepared);
      if (voiceChatId) await clearPreview(voiceChatId);
    } catch {
      return; // The preview stays, ready to try again.
    } finally {
      sendingRef.current = false;
    }
    setPreviewPlaying(false);
  }
  function discardVoice() {
    previewAudio.current?.pause();
    setPreviewPlaying(false);
    if (voice?.phase === "preview") { if (voiceChatId) clearPreview(voiceChatId); }
    else cancelRecording();
    setPreviewPlaying(false);
  }
  // A recording cut off by a closed or reloaded page comes back as this chat's draft.
  useEffect(() => { if (voiceChatId) void restoreVoiceDraft(voiceChatId); }, [voiceChatId]);
  useEffect(() => (voiceChatId ? showingChat(voiceChatId) : undefined), [voiceChatId]);
  useEffect(() => {
    const pending = voiceChatId ? takeVideoMessage(voiceChatId) : null;
    if (pending && attachLockedReason) {
      pending.stream?.getTracks().forEach((track) => track.stop());
      onLockedAttachment?.();
    } else if (pending) setCallVideo({ stream: pending.stream });
  }, [voiceChatId, videoMessage.pending]);

  function update(id: string, change: Partial<Attachment>) {
    setAttachments((list) => list.map((item) => (item.id === id ? { ...item, ...change } : item)));
  }
  function remove(id: string) {
    setAttachments((list) => {
      const gone = list.find((item) => item.id === id);
      if (gone?.thumb) URL.revokeObjectURL(gone.thumb);
      return list.filter((item) => item.id !== id);
    });
    jobs.current.delete(id);
  }

  async function send() {
    if (disabled || sendingRef.current) return;
    if (voice?.phase === "preview" && onSendVoice) {
      await sendVoice(voice);
      return;
    }
    // Locked (hands-free): Send stops and sends in one step, unless long pauses were shortened:
    // then the preview stays for a look ("Shortened from 1:12 to 0:58 · Send original") and the
    // next Send sends it (Marco, 14 Dec 2026).
    if (voice && (voice.phase === "recording" || voice.phase === "paused") && onSendVoice) {
      previewAudio.current?.pause();
      const preview = await stopRecording();
      if (preview && !preview.pauses) await sendVoice(preview);
      return;
    }
    const text = [
      draftRef.current.trim(),
      !onSendFile && attachmentRef.current ? t("chats.localAttachmentText", { file: attachmentRef.current }) : null,
    ]
      .filter(Boolean)
      .join("\n");
    if (!hasContent) return;
    if (onSendFile && attachments.length) {
      sendingRef.current = true;
      try {
        // Photos and videos still being prepared finish first.
        await Promise.all(attachments.map((item) => jobs.current.get(item.id)));
        const ready = attachmentsRef.current.filter((item) => item.status !== "failed");
        await onSendFile(text, ready.map((item) => item.file),
          ready.flatMap((item) => (item.prepared ? [item.prepared] : [])));
      } catch {
        return; // The owning chat reports the failure and keeps this draft.
      } finally {
        sendingRef.current = false;
      }
      for (const item of attachmentsRef.current) if (item.thumb) URL.revokeObjectURL(item.thumb);
      setAttachments([]);
      jobs.current.clear();
    } else {
      sendingRef.current = true;
      try { await onSend(text, currentPreview?.data, props.mentions ? mentionsInText(text, chosenMentions.current) : undefined); }
      catch { return; }
      finally { sendingRef.current = false; }
    }
    setDraft("");
    setChosenMentions([]);
    setMention(null);
    linkRequest.current?.abort();
    attachmentRef.current = "";
    if (fileInputRef.current) fileInputRef.current.value = "";
    // With the panel open on a phone, stay in the panel (no keyboard jump).
    if (!panelRef.current || !touchFirst()) inputRef.current?.focus();
  }
  function keydown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (mention && !event.nativeEvent.isComposing) {
      if (event.key === "Escape") {
        event.preventDefault();
        event.stopPropagation();
        setMention(null);
        return;
      }
      if (mentionRows.length && (event.key === "ArrowDown" || event.key === "ArrowUp")) {
        event.preventDefault();
        const step = event.key === "ArrowDown" ? 1 : -1;
        setMentionActive((mentionActive + step + mentionRows.length) % mentionRows.length);
        return;
      }
      if (mentionRows.length && (event.key === "Tab" || (event.key === "Enter" && !event.shiftKey))) {
        event.preventDefault();
        pickMention(mentionRows[Math.min(mentionActive, mentionRows.length - 1)]);
        return;
      }
    }
    if (event.key === "Enter" && !event.shiftKey && !event.nativeEvent.isComposing) {
      event.preventDefault();
      send();
    }
  }
  function attach(event: ChangeEvent<HTMLInputElement>) {
    const files = [...(event.currentTarget.files ?? [])];
    event.currentTarget.value = "";
    addFiles(files);
  }
  /** Chosen or captured files take the same way: tiles, preparation on this device, the media preview. */
  function addFiles(files: File[]) {
    if (!onSendFile) {
      // The demo without uploads: a local note, as before.
      attachmentRef.current = files[0]?.name ?? "";
      return;
    }
    // Up to MAX_CHAT_MEDIA items in one message (photos, videos and files together).
    const room = MAX_CHAT_MEDIA - attachments.length;
    let count = 0;
    const visuals: File[] = [];
    const added: Attachment[] = [];
    for (const file of files) {
      const kind = isChatMediaFile(file) ? (/^video\//.test(file.type) || /\.(mp4|webm|mov|m4v)$/i.test(file.name) ? "video" : "image") : "file";
      const sizeError = kind === "file" ? chatFileSizeError(file) : undefined;
      if (sizeError) {
        notify(sizeError);
        continue;
      }
      if (++count > room) {
        notify(t("chats.tooManyAttachments", { max: MAX_CHAT_MEDIA }));
        break;
      }
      if (kind !== "file" && props.mediaSettings) {
        visuals.push(file);
        continue;
      }
      const id = crypto.randomUUID();
      added.push({ id, file, kind, status: kind === "file" || !prepareMedia ? "ready" : "preparing", progress: 0,
        thumb: kind === "image" && !prepareMedia && !isSvgFile(file) ? URL.createObjectURL(file) : undefined });
      if (kind !== "file" && prepareMedia) {
        jobs.current.set(id, prepareMedia(file, (share) => update(id, { progress: share })).then(
          (prepared) => update(id, { status: "ready", prepared, progress: 1, thumb: URL.createObjectURL(prepared.thumbnail), duration: prepared.duration }),
          () => update(id, { status: "failed" }),
        ));
      }
    }
    setAttachments((list) => [...list, ...added]);
    if (visuals.length) {
      if (panelRef.current) closePanel(false);
      setMediaDraft(visuals);
    }
  }

  function openPanel() {
    panelMountedRef.current = true;
    panelRef.current = true;
    // Phones: the panel replaces the on-screen keyboard. Desktop: keep typing in the field.
    if (touchFirst()) inputRef.current?.blur();
    else inputRef.current?.focus();
  }
  function closePanel(focus = true) {
    panelRef.current = false;
    if (focus) inputRef.current?.focus();
  }
  // Insert at the caret (or over the selection) and keep the caret after the emoji.
  function insertEmoji(char: string) {
    const field = inputRef.current;
    const value = draftRef.current;
    const start = field?.selectionStart ?? value.length;
    const end = field?.selectionEnd ?? start;
    setDraft(value.slice(0, start) + char + value.slice(end));
    caret.current = start + char.length;
  }
  useLayoutEffect(() => {
    if (caret.current === null || !inputRef.current) return;
    inputRef.current.setSelectionRange(caret.current, caret.current);
    caret.current = null;
  });

  // The field grows with its text (up to its max height, then it scrolls), so a wrapped
  // line is never cut off.
  function fitField() {
    const field = inputRef.current;
    if (!field) return;
    field.style.height = "auto";
    field.style.height = `${field.scrollHeight}px`;
  }
  useLayoutEffect(fitField, [draftRef.current]);
  // The width changes too (Send slides in and out): re-fit when it does.
  useEffect(() => {
    const field = inputRef.current;
    if (!field) return;
    let width = field.getBoundingClientRect().width;
    const observer = new ResizeObserver(() => {
      const next = field.getBoundingClientRect().width;
      if (Math.abs(next - width) < 0.5) return;
      width = next;
      fitField();
    });
    observer.observe(field);
    return () => observer.disconnect();
  }, []);

  // Send appears/disappears with scale + fade; the field resizes with the slot (CSS).
  const shown = useRef(hasContent);
  useLayoutEffect(() => {
    if (shown.current === hasContent) return;
    shown.current = hasContent;
    const button = sendRef.current;
    if (!button || reducedMotion()) return;
    button.getAnimations().forEach((animation) => animation.cancel());
    if (hasContent)
      button.animate(
        { opacity: [0, 1], transform: ["scale(0.4)", "scale(1)"] },
        { duration: 200, easing: SPRING },
      );
    else
      button.animate(
        { opacity: [1, 0], transform: ["scale(1)", "scale(0.4)"], visibility: ["visible", "visible"] },
        { duration: 160, easing: "ease-in" },
      );
  }, [hasContent]);

  // Escape closes the panel from anywhere inside the composer.
  function wrapKeys(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key === "Escape" && panelRef.current && !secondaryPanel) {
      event.preventDefault();
      event.stopPropagation();
      closePanel();
    }
  }
  useEffect(() => {
    if (disabled && panelRef.current) closePanel(false);
  }, [disabled]);

  const panelOpen = panelRef.current;
  const ownProjects = projectOptions().filter((item) => item.own || item.ownerId === demo.me.id);
  const pollReady = poll.questions.every(({ prompt, options }) =>
    prompt.trim() && options.length >= 2 && options.every((option) => option.trim()));
  const chatActions: ComposerAction[] = [
    { icon: "file", label: t("composer.addAttachment"), unavailable: !!attachLockedReason && !onLockedAttachment, run: () => {
      if (attachLockedReason) openLockedAttachment(); else fileInputRef.current?.click();
    } },
    ...(props.onSharePlace ? [
      { icon: "location" as const, label: t("chats.sharePlace"), run: () => { setSharedPlace(null); setSecondaryPanel("location"); } },
    ] : []),
    ...(props.mentions ? [
      { icon: "poll" as const, label: t("posts.pollAdd"), run: () => setSecondaryPanel("poll") },
    ] : []),
    ...(onSendFile ? [{ icon: "sketch" as const, label: t("chats.a11yAddSketch"),
      disabled: !!attachLockedReason || attachments.length >= MAX_CHAT_MEDIA, run: () => setSketch(true) }] : []),
    ...(props.mentions ? [{ icon: "project" as const, label: t("composer.referenceProject"), run: () => {
      setSecondaryPanel("project");
      void backend().projects?.of("me").catch(() => undefined);
    } }] : []),
    ...(props.schedules ? [{ icon: "schedule" as const, label: t("schedule.messages"),
      run: () => { setScheduleView(null); setSecondaryPanel("schedule"); } }] : []),
  ];

  function appendDraft(text: string) {
    setDraft([draftRef.current.trimEnd(), text].filter(Boolean).join("\n"));
    setSecondaryPanel(null);
  }

  async function sharePlace() {
    if (!sharedPlace || sharingPlace || disabled || !props.onSharePlace) return;
    setSharingPlace(true);
    try {
      await props.onSharePlace(chatPlace(sharedPlace));
      setSecondaryPanel(null);
    } catch {
      notify(t("chats.sendError"));
    } finally {
      setSharingPlace(false);
    }
  }

  return (
    <div className="composer-wrap" data-component="MessageComposer" onKeyDown={wrapKeys}>
      {!disabled && mention && mentionResults && !voice && (
        <MentionPicker id={mentionListId} query={mention.query} spaces={mentionResults.spaces} events={mentionResults.events} projects={mentionResults.projects}
          active={Math.min(mentionActive, Math.max(0, mentionRows.length - 1))} onPick={pickMention} onHover={setMentionActive} />
      )}
      {!disabled && !mention && !voice && draftMentions.some(({ kind }) => kind !== "project") && (
        <div className="mention-composer-chips" aria-label={t("chats.a11yMentioned")} data-component="MessageComposer">
          {draftMentions.filter(({ kind }) => kind !== "project").map((m) =>
            <MentionCard key={`${m.kind}:${m.id}`} mention={m} />)}
        </div>
      )}
      {!disabled && !voice && draftMentions.filter(({ kind }) => kind === "project").map((item) => {
        const project = ownProjects.find(({ id }) => id === item.id);
        const cover = project && projectCover(project);
        return <div className="composer-project-row" key={item.id}>
          {cover ? <img src={cover} alt="" width={48} height={48} /> : <ComposerActionIcon icon="project" />}
          <strong>{item.name}</strong>
        </div>;
      })}
      {!disabled && draftAddress && canFetchLinkPreview(draftAddress) && (
        <div className="chat-link-draft">
          {currentPreview?.data && <ChatLinkCard text={draftAddress.href} preview={currentPreview.data} draft />}
          {currentPreview?.data ? <button type="button" className="button outline chat-link-remove" aria-label={t("chats.a11yRemoveLinkPreview")} onClick={() => setLinkPreview(undefined)}>
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
                <path d="m6 6 12 12M18 6 6 18" />
              </svg>
            </button>
            : <button type="button" className="button outline" disabled={currentPreview?.loading} onClick={() => void addLinkPreview(draftAddress)}>
              {currentPreview?.loading ? t("chats.linkPreviewLoading") : t("chats.linkPreviewAdd")}
            </button>}
          {currentPreview && !currentPreview.loading && !currentPreview.data && <span role="status">{t("chats.linkPreviewUnavailable")}</span>}
        </div>
      )}
      {mediaDraft && onSendFile && props.mediaSettings && <ChatMediaComposer
        chatName={voiceChat?.title ?? t("chats.chatFallbackName")}
        initialFiles={mediaDraft}
        initialCaption={draftRef.current}
        limit={MAX_CHAT_MEDIA - attachments.length}
        canExpire={props.mediaSettings.canExpire && !attachments.length}
        onClose={() => setMediaDraft(undefined)}
        onSend={async (caption, files, expiry) => {
          await onSendFile(caption, [...files, ...attachments.map(({ file }) => file)], undefined, expiry);
          setMediaDraft(undefined);
          setAttachments([]);
          setDraft("");
        }}
      />}
      {attachments.length ? (
        <ul className="attachments" aria-label={t("chats.a11yAttachments")} data-component="MessageComposer">
          {attachments.map((item, index) => (
            <li key={item.id} className="attachment-tile" data-kind={item.kind} data-status={item.status} data-component="MessageComposer">
              {item.thumb ? <img src={item.thumb} alt="" draggable={false} data-component="MessageComposer" /> : null}
              {item.kind === "file" ? (
                <span className="tile-file" aria-hidden="true" data-component="MessageComposer">
                  <Icon name="attachment"></Icon>
                  <small>{(item.file.name.split(".").pop() ?? "").slice(0, 5).toUpperCase()}</small>
                </span>
              ) : null}
              {item.kind === "video" && item.status === "ready" ? (
                <span className="tile-video" aria-hidden="true" data-component="MessageComposer">
                  <svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor"><path d="M8 5.5v13l11-6.5z" /></svg>
                  {item.duration ? mediaClock(item.duration) : null}
                </span>
              ) : null}
              {item.status === "preparing" ? (
                <span className="tile-progress" role="progressbar" aria-label={item.kind === "video" ? t("chats.a11yPreparingVideo", { number: index + 1 }) : t("chats.a11yPreparingPhoto", { number: index + 1 })}
                  aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(item.progress * 100)}
                  style={{ ["--progress" as string]: `${Math.round(item.progress * 100)}%` }} data-component="MessageComposer" />
              ) : null}
              {item.status === "failed" ? <span className="tile-failed" aria-hidden="true" data-component="MessageComposer">!</span> : null}
              <button type="button" className="tile-remove"
                aria-label={t(item.kind === "video" ? "chats.a11yRemoveVideo" : item.kind === "image" ? "chats.a11yRemovePhoto" : "chats.a11yRemoveFile", { number: index + 1 })}
                onClick={() => remove(item.id)} data-component="MessageComposer">
                ×
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      {attachmentRef.current ? (
        <div className="attachment" data-component="MessageComposer">
          <span data-component="MessageComposer">{onSendFile ? t("chats.attachedFile", { file: attachmentRef.current }) : t("chats.localAttachmentFile", { file: attachmentRef.current })}</span>
          <button
            type="button"
            aria-label={t("chats.a11yRemoveAttachment")}
            onClick={() => {
              attachmentRef.current = "";
              if (fileInputRef.current) fileInputRef.current.value = "";
            }}
            data-component="MessageComposer"
          >
            {t("common.remove")}
          </button>
          <small data-component="MessageComposer">{onSendFile ? t("chats.attachmentEncryptedNote") : t("chats.attachmentLocalNote")}</small>
        </div>
      ) : null}
      {canSchedule && !scheduleHintDismissed && !toolsOpen && !secondaryPanel &&
        <div className="composer-schedule-hint" data-testid="schedule-hold-hint">
          <span>{t("schedule.holdHint")}</span>
          <button type="button" aria-label={t("common.close")} onClick={dismissScheduleHint}>
            <span aria-hidden="true">×</span>
          </button>
        </div>}
      <form
        onPointerDownCapture={() => { micPointerClick.current = false; }}
        onClickCapture={(event) => {
          // A touch can synthesize a click on Send after the recording bar replaces the mic.
          if (!micPointerClick.current || event.detail === 0) return;
          micPointerClick.current = false;
          event.preventDefault();
          event.stopPropagation();
        }}
        onSubmit={(event) => {
          event.preventDefault();
          send();
        }}
        className="composer"
        data-has-content={hasContent || undefined}
        data-component="MessageComposer"
      >
        <input
          ref={fileInputRef}
          type="file"
          multiple={!!onSendFile}
          aria-label={onSendFile ? t("chats.a11yChooseAttachment") : t("chats.a11yChooseLocalAttachment")}
          onChange={attach}
          disabled={disabled || sendingRef.current || !!attachLockedReason}
          className="file"
          data-component="MessageComposer"
        />
        {/* Phones without a live camera view: the system camera (photo or video). */}
        <input ref={cameraInputRef} type="file" accept="image/*,video/*" capture="environment" hidden
          aria-label={t("chats.a11ySystemCamera")} onChange={attach} data-component="MessageComposer" />
        {sketch && <SketchEditor onCancel={() => setSketch(false)} onDone={(file) => { setSketch(false); addFiles([file]); }} />}
        {cameraOpen ? <ChatCamera onClose={() => setCameraOpen(false)} onCapture={(file) => addFiles([file])} /> : null}
        {callVideo ? <ChatCamera message={{ stream: callVideo.stream, maxSeconds: VIDEO_MESSAGE_SECONDS }}
          onClose={() => setCallVideo(null)} onCapture={(file) => addFiles([file])} /> : null}
        {attachLockedReason ? (
          <span id="composer-attach-hint" role="status" className={["attach-hint", attachHint.current ? "shown" : "sr-only"].join(" ")} data-component="MessageComposer">
            {attachLockedReason}
          </span>
        ) : null}
        {micHint ? (
          <span id="composer-mic-hint" role="status" className="attach-hint shown mic-hint" data-component="MessageComposer">{t("chats.holdToRecord")}</span>
        ) : null}
        {holding ? (
          // Under the finger: the lock above (slide up), the enlarged microphone following the slide.
          <div className="voice-hold-float" aria-hidden="true" style={{ left: hold.x, top: hold.y }} data-component="MessageComposer">
            <span className="voice-lock" data-near={-hold.dy > HOLD_LOCK_PX * 0.6 || undefined}
              style={{ translate: `-50% calc(-100% - 2.4rem + ${Math.max(hold.dy, -HOLD_LOCK_PX) * 0.5}px)` }} data-component="MessageComposer">
              <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <rect x="5" y="11" width="14" height="9" rx="2" />
                <path d={-hold.dy > HOLD_LOCK_PX * 0.6 ? "M8 11V8a4 4 0 0 1 8 0v3" : "M8 11V8a4 4 0 0 1 7.5-2"} />
              </svg>
              <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="m6 15 6-6 6 6" /></svg>
            </span>
            <span className="voice-hold-mic" style={{ translate: `calc(-50% + ${hold.dx}px) calc(-50% + ${hold.dy}px)` }} data-component="MessageComposer">
              <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <rect x="9" y="3" width="6" height="11" rx="3" />
                <path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21" />
              </svg>
            </span>
          </div>
        ) : null}
        <ComposerActionRow open={toolsOpen} onOpen={(open) => {
          if (open) {
            inputRef.current?.blur();
            setMention(null);
            setSecondaryPanel(null);
            if (panelRef.current) closePanel(false);
          }
          setToolsOpen(open);
        }} actions={chatActions} disabled={disabled || !!voice}>
        {holding && voice && voice.phase !== "preview" ? (
          <div className="voice-strip voice-holding" data-phase={voice.phase} data-component="MessageComposer">
            <span className="voice-dot" aria-hidden="true" data-component="MessageComposer" />
            <VoiceTimer elapsed={voice.elapsed} />
            <span className="voice-slide" aria-hidden="true" data-component="MessageComposer"
              style={{ translate: `${Math.max(hold.dx, -HOLD_CANCEL_PX) * 0.6}px 0`, opacity: 1 - Math.min(1, -hold.dx / HOLD_CANCEL_PX) * 0.8 }}>
              ‹ {t("chats.slideToCancel")}
            </span>
            <span className="sr-only" role="status">{t("chats.recordingStatus")}</span>
          </div>
        ) : voice ? (
          <div className="voice-strip" data-phase={voice.phase} data-shortened={(voice.phase === "preview" && !!voice.pauses) || undefined} data-component="MessageComposer">
            <button type="button" className="voice-cancel" aria-label={voice.phase === "preview" ? t("chats.a11yDeleteRecording") : t("chats.a11yCancelRecording")}
              onClick={discardVoice} data-component="MessageComposer">
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path d="M5 7h14M10 7V5h4v2m-6 0 1 12h6l1-12" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
            </button>
            {voice.phase === "preview" ? (
              <>
                {previewPlayer()}
                <span className="voice-bars" aria-hidden="true" data-component="MessageComposer">
                  {(voice.prepared.waveform ?? []).map((bar, i) => <span key={i} style={{ height: `${12 + (bar / 255) * 88}%` }} />)}
                </span>
                <span className="voice-time" data-component="MessageComposer">{mediaClock(voice.prepared.duration ?? 0)}</span>
                {voice.recovered ? <span className="voice-recovered" role="status" data-component="MessageComposer">{t("chats.voiceRecovered")}</span> : null}
                {/* Long pauses were shortened on this device before sending (voice-pauses.ts). */}
                {voice.pauses ? (
                  <span className="voice-shortened" data-component="MessageComposer">
                    <span title={t("chats.voiceShortenedHint")} role="status" data-component="MessageComposer">
                      {voice.pauses.useOriginal ? t("chats.voiceOriginalChosen", { from: mediaClock(voice.pauses.from) })
                        : t("chats.voiceShortened", { from: mediaClock(voice.pauses.from), to: mediaClock(voice.pauses.to) })}
                    </span>
                    <button type="button" className="voice-shortened-switch" onClick={() => {
                      previewAudio.current?.pause();
                      setPreviewPlaying(false);
                      if (voiceChatId) chooseOriginalVoice(voiceChatId, !voice.pauses?.useOriginal);
                    }} data-component="MessageComposer">
                      {voice.pauses.useOriginal ? t("chats.voiceSendShortened") : t("chats.voiceSendOriginal")}
                    </button>
                  </span>
                ) : null}
              </>
            ) : (
              <>
                <span className="voice-dot" aria-hidden="true" data-paused={voice.phase === "paused" || undefined} data-component="MessageComposer" />
                {voice.phase === "paused" && previewPlayer()}
                {voice.phase === "paused" && <span className="sr-only" role="status">{voice.interrupted ? t("chats.voicePausedInterrupted") : t("chats.voicePaused")}</span>}
                <span className="voice-bars live" role="img" aria-label={t("chats.a11yRecordingLevel")} data-component="MessageComposer">
                  {voice.levels.map((level, i) => <span key={i} style={{ height: `${12 + level * 88}%` }} />)}
                </span>
                <VoiceTimer elapsed={voice.elapsed} />
                {voice.phase === "finishing" ? <span className="voice-recovered" role="status" data-component="MessageComposer">{t("chats.voiceShortening")}</span> : null}
                {voice.phase === "recording" || voice.phase === "paused" ? (
                  <button type="button" className="voice-pause" aria-label={voice.phase === "paused" ? t("chats.a11yResumeRecording") : t("chats.a11yPauseRecording")}
                    onClick={voice.phase === "paused" ? () => { previewAudio.current?.pause(); setPreviewPlaying(false); resumeRecording(); } : pauseRecording} data-component="MessageComposer">
                    {voice.phase === "paused"
                      ? <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><circle cx="12" cy="12" r="6" fill="#d33" /></svg>
                      : <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path fill="currentColor" d="M7 5h4v14H7zm6 0h4v14h-4z" /></svg>}
                  </button>
                ) : null}

              </>
            )}
          </div>
        ) : null}
        <div className="input-wrap composer-field-surface" hidden={!!voice} data-component="MessageComposer">
          <textarea
            ref={inputRef}
            aria-label={t("chats.a11yMessage")}
            placeholder={t("chats.composerPlaceholder")}
            data-composer-input
            rows={1}
            onKeyDown={keydown}
            disabled={disabled || sendingRef.current}
            value={draftRef.current}
            onInput={(event) => {
              setDraft(event.currentTarget.value);
              trackMention(event.currentTarget);
            }}
            onSelect={(event) => trackMention(event.currentTarget)}
            onBlur={() => setMention(null)}
            aria-autocomplete={props.mentions ? "list" : undefined}
            aria-controls={mention ? mentionListId : undefined}
            aria-activedescendant={mention && mentionRows.length ? `${mentionListId}-${Math.min(mentionActive, mentionRows.length - 1)}` : undefined}
            // Tapping the field brings the keyboard back in place of the panel.
            onPointerDown={(event) => {
              if (panelRef.current && event.pointerType !== "mouse") closePanel(false);
            }}
            data-component="MessageComposer"
          ></textarea>
          <button
            type="button"
            aria-label={panelOpen ? t("chats.a11yShowKeyboard") : t("chats.a11yShowEmoji")}
            aria-expanded={panelOpen}
            aria-controls={panelMountedRef.current ? panelId : undefined}
            onMouseDown={(event) => {
              // Desktop: keep the caret in the field while toggling.
              if (!touchFirst()) event.preventDefault();
            }}
            onClick={() => { setSecondaryPanel(null); if (panelOpen) closePanel(); else openPanel(); }}
            disabled={disabled || sendingRef.current}
            className="emoji"
            data-component="MessageComposer"
          >
            {panelOpen ? (
              <svg className="keyboard-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <rect x="2" y="5" width="20" height="14" rx="3" />
                <path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 16h8" />
              </svg>
            ) : (
              <Icon name="emoji"></Icon>
            )}
          </button>
        </div>
          {onSendFile && (cameraKind !== "none" || onLockedAttachment) && !voice && !hasContent ? (
            <button type="button" className="camera composer-circle" aria-label={t("chats.a11yTakePhotoVideo")}
              aria-disabled={attachLockedReason && !onLockedAttachment ? true : undefined}
              aria-describedby={attachLockedReason ? "composer-attach-hint" : undefined}
              {...hintHover}
              onClick={() => {
                if (attachLockedReason) { openLockedAttachment(); return; }
                if (panelRef.current) closePanel(false);
                setSecondaryPanel(null);
                if (cameraKind === "camera") setCameraOpen(true);
                else cameraInputRef.current?.click();
              }}
              disabled={disabled || sendingRef.current}
              data-component="MessageComposer">
              <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <path d="M4 8.5A1.5 1.5 0 0 1 5.5 7H8l1.2-2h5.6L16 7h2.5A1.5 1.5 0 0 1 20 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 17.5z" />
                <circle cx="12" cy="13" r="3.5" />
              </svg>
            </button>
          ) : null}
          {onSendVoice && (holding || (!voice && !hasContent)) ? (
            <button type="button" className="mic composer-circle" aria-label={t("chats.a11yRecordVoice")}
              aria-disabled={attachLockedReason && !onLockedAttachment ? true : undefined}
              aria-describedby={attachLockedReason ? "composer-attach-hint" : micHint ? "composer-mic-hint" : undefined}
              {...hintHover}
              onPointerDown={holdStart}
              onContextMenu={(event) => event.preventDefault()}
              // Keyboard and screen readers (a click without a pointer press) record hands-free.
              onClick={(event) => { if (attachLockedReason || event.detail === 0) record(); }}
              disabled={disabled || sendingRef.current}
              data-component="MessageComposer">
              <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <rect x="9" y="3" width="6" height="11" rx="3" />
                <path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21" />
              </svg>
            </button>
          ) : null}
        <div className="send-slot" data-component="MessageComposer">
          <button
            ref={sendRef}
            {...holdToSchedule}
            onKeyDown={(event) => {
              if (canSchedule && event.shiftKey && event.key === "F10") {
                event.preventDefault();
                setSecondaryPanel("schedule");
                setScheduleView("new");
              }
            }}
            type="submit"
            aria-hidden={!hasContent || undefined}
            inert={!hasContent || undefined}
            tabIndex={hasContent ? undefined : -1}
            disabled={disabled || !hasContent || sendingRef.current}
            className="send"
            data-component="MessageComposer"
          >
            {t("common.send")}
          </button>
        </div>
        </ComposerActionRow>
      </form>
      {props.schedules && secondaryPanel === "schedule" && <MessageSchedule
        schedules={props.schedules} compose={scheduleView === "new"} canCompose={canSchedule}
        onCompose={scheduleDraft} onClose={() => { setSecondaryPanel(null); setScheduleView(null); }} />}
      {secondaryPanel === "location" && <BottomSheet heading={t("chats.sharePlace")} detents
        closeDisabled={sharingPlace} onClose={() => setSecondaryPanel(null)}
        footer={<button type="button" className="button primary" disabled={!sharedPlace || sharingPlace}
          onClick={() => void sharePlace()}>{t("common.share")}</button>}>
        <PlacePicker purpose="chat" value={sharedPlace} onChange={setSharedPlace} startLocating inSheet />
      </BottomSheet>}
      {secondaryPanel === "project" && <BottomSheet heading={t("composer.yourProjects")} detents onClose={() => setSecondaryPanel(null)}>
        {ownProjects.length ? ownProjects.map((project) => {
          const cover = projectCover(project);
          return <button type="button" className="composer-project-row button outline" key={project.id} onClick={() => {
            const item = projectMention(project);
            setChosenMentions([...chosenMentions.current.filter(({ id }) => id !== item.id), item]);
            appendDraft(`@${item.name}`);
          }}>
            {cover ? <img src={cover} alt="" width={48} height={48} /> : <ComposerActionIcon icon="project" />}
            <strong>{project.title}</strong>
          </button>;
        }) : <p>{t("profile.projectsEmpty")}</p>}
      </BottomSheet>}
      {secondaryPanel === "poll" && <BottomSheet heading={t("posts.pollPoll")} detents onClose={() => setSecondaryPanel(null)}>
        <PostPollEditor poll={poll} onChange={setPoll} onRemove={() => { setPoll({ questions: [blankQuestion()] }); setSecondaryPanel(null); }} />
        <button type="button" className="button primary" disabled={!pollReady} onClick={() => {
          appendDraft(poll.questions.map(({ prompt, options }) => [prompt.trim(), ...options.map((option, index) =>
            `${index + 1}. ${option.trim()}`)].join("\n")).join("\n\n"));
          setPoll({ questions: [blankQuestion()] });
        }}>{t("common.add")}</button>
      </BottomSheet>}
      {panelMountedRef.current ? (
        <div
          className="panel-reveal"
          data-open={panelOpen || undefined}
          inert={!panelOpen || undefined}
          aria-hidden={!panelOpen || undefined}
          style={{ transitionTimingFunction: easeInOut }}
          data-component="MessageComposer"
        >
          <div className="panel-clip" data-component="MessageComposer">
            <Suspense fallback={<div className="panel-loading" data-component="MessageComposer" />}>
              <EmojiPanel
                id={panelId}
                open={panelOpen}
                keepFocus={!touchFirst()}
                onEmoji={insertEmoji}
                onSticker={(sticker) => {
                  if (!disabled) onSticker?.(sticker);
                }}
                onOwnSticker={
                  onSticker
                    ? (picked) => {
                        if (disabled) return;
                        if (attachLockedReason) openLockedAttachment();
                        else onSticker(ownMessageSticker(picked));
                      }
                    : undefined
                }
              />
            </Suspense>
          </div>
        </div>
      ) : null}
    </div>
  );
}
