/**
 * The mini-player (Marco, 15 Dec 2026): a voice message (or the run after it) or a message being
 * read aloud keeps playing when you leave its chat, and this small bar above the tab bar shows it
 * on every other screen: the sender's picture and name, play/pause, stop and the progress. Tapping
 * it opens the chat at that message. The audio itself lives at app level (`voice-playback.ts`,
 * `chat-speech.ts`). Apple: `VoiceMiniPlayer.swift`.
 */
import { useEffect } from "react";
import { demo, personById } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { openPanel } from "#lib/panels";
import {
  pauseHeld, requestVoiceJump, resumeHeld, stopVoicePlayback, useVoicePlace, useVoicePlayback, useVoiceTime,
} from "#lib/voice-playback";
import { pauseChatSpeech, resumeChatSpeech, skipChatSpeech, stopChatSpeech, useAnyChatSpeech } from "#lib/chat-speech";
import { t } from "#lib/i18n";
import "./VoiceMiniPlayer.css";

export default function VoiceMiniPlayer() {
  const voice = useVoicePlayback();
  const speech = useAnyChatSpeech();
  const { shown } = useVoicePlace();
  const time = useVoiceTime(voice.held);

  const target = speech
    ? { chatId: speech.chatId, messageId: speech.message.id, kind: "speech" as const }
    : voice.held ? { chatId: voice.held.chatId, messageId: voice.held.messageId, kind: "voice" as const } : undefined;
  const chat = target && demo.conversations.find((c) => c.id === target.chatId);
  const message = speech?.message ?? chat?.messages.find((m) => m.id === target?.messageId);
  const visible = !!target && !!message && (target.kind === "speech" || !shown.includes(target.chatId));
  useEffect(() => {
    document.documentElement.toggleAttribute("data-voice-mini", visible);
    return () => document.documentElement.removeAttribute("data-voice-mini");
  }, [visible]);
  if (!visible || !target || !message) return null;

  const person = personById(message.authorId);
  const name = message.authorId === "me" ? person.name : person.id === message.authorId ? person.name : t("chats.someone");
  const picture = avatarSrc(person);
  const playing = target.kind === "voice" ? !!voice.current : !speech?.paused;
  const share = target.kind === "voice" || speech?.audio !== undefined
    ? (voice.duration ? Math.min(1, time / voice.duration) : 0)
    : (speech?.text.length ? Math.min(1, speech.offset / speech.text.length) : 0);

  function open() {
    requestVoiceJump(target!.chatId, target!.messageId);
    openPanel({ kind: "chat", id: target!.chatId });
  }
  function toggle() {
    if (target!.kind === "voice") (playing ? pauseHeld : resumeHeld)();
    else (playing ? pauseChatSpeech : resumeChatSpeech)();
  }
  function stop() {
    if (target!.kind === "voice") stopVoicePlayback();
    else stopChatSpeech();
  }

  return (
    <div className="voice-mini" role="group" aria-label={t("voice.miniPlayer", { name })} data-kind={target.kind}
      data-playing={playing || undefined} style={{ ["--mini-progress" as string]: `${share * 100}%` }} data-component="VoiceMiniPlayer">
      <button type="button" className="voice-mini-open" onClick={open} aria-label={t("voice.a11yMiniOpen", { name })} data-component="VoiceMiniPlayer">
        {picture ? <img src={picture} alt="" draggable={false} data-component="VoiceMiniPlayer" />
          : <span className="voice-mini-avatar" aria-hidden="true" data-component="VoiceMiniPlayer" />}
        <span className="voice-mini-text" data-component="VoiceMiniPlayer">
          <strong data-component="VoiceMiniPlayer">{name}</strong>
          <small data-component="VoiceMiniPlayer">{target.kind === "voice" ? t("voice.miniVoice") : t("voice.miniReadAloud")}</small>
        </span>
      </button>
      {speech && <button type="button" className="voice-mini-button" onClick={() => skipChatSpeech(false)}
        aria-label={t("voice.miniPrevious")} disabled={!speech.previous} data-component="VoiceMiniPlayer">
        <svg viewBox="0 0 24 24" width="17" height="17" aria-hidden="true"><path fill="currentColor" d="M5 6h2v12H5zm14 0v12L8 12z" /></svg>
      </button>}
      <button type="button" className="voice-mini-button" onClick={toggle}
        aria-label={playing ? t("voice.miniPause") : t("voice.miniPlay")} data-component="VoiceMiniPlayer">
        {playing
          ? <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path fill="currentColor" d="M7 5h4v14H7zm6 0h4v14h-4z" /></svg>
          : <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path fill="currentColor" d="M8 5.5v13l11-6.5z" /></svg>}
      </button>
      {speech && <button type="button" className="voice-mini-button" onClick={() => skipChatSpeech(true)}
        aria-label={t("voice.miniNext")} disabled={!speech.next} data-component="VoiceMiniPlayer">
        <svg viewBox="0 0 24 24" width="17" height="17" aria-hidden="true"><path fill="currentColor" d="M17 6h2v12h-2zM5 6l11 6-11 6z" /></svg>
      </button>}
      <button type="button" className="voice-mini-button" onClick={stop} aria-label={t("voice.miniStop")} data-component="VoiceMiniPlayer">
        <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" /></svg>
      </button>
      <span className="voice-mini-progress" role="progressbar" aria-label={t("voice.a11yMiniProgress")}
        aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(share * 100)} data-component="VoiceMiniPlayer" />
    </div>
  );
}
