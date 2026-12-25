import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { type PostAudioView } from "#lib/demo-post-store";
import { mediaDuration } from "#lib/demo-post-media";
import { t } from "#lib/i18n";
import { pauseHeld, voiceIsPlaying } from "#lib/voice-playback";
import { stopChatSpeech } from "#lib/chat-speech";
import { Transcript, VoiceBars } from "./ChatFiles";
import { analyseVoice, fitBars } from "#lib/chat-files";
import "./ChatFiles.css";
import "./PostAudioPlayer.css";

let loud = false;
let current: HTMLAudioElement | undefined;
const listeners = new Set<() => void>();
const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => listeners.delete(listener);
};
const getLoud = () => loud;

export const usePostsLoud = () => useSyncExternalStore(subscribe, getLoud);
export function setPostsLoud(value: boolean) {
  loud = value;
  listeners.forEach((listener) => listener());
}

export function PostsLoudMode() {
  const enabled = usePostsLoud();
  return <button type="button" className="button outline posts-loud-mode" aria-label={t("composer.loudMode")}
    title={t("composer.loudMode")} aria-pressed={enabled} onClick={() => setPostsLoud(!loud)}><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor"
      strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M3 9h4l5-4v14l-5-4H3z" />
      {enabled ? <path d="M15 8a6 6 0 0 1 0 8m3-11a10 10 0 0 1 0 14" /> : <path d="m16 10 5 5m0-5-5 5" />}
    </svg></button>;
}

/** A confirmed default headphone device which can be pinned without a permission prompt. */
async function defaultHeadphoneSink(): Promise<string | undefined> {
  if (!("setSinkId" in HTMLMediaElement.prototype)) return;
  const devices = await navigator.mediaDevices?.enumerateDevices().catch(() => undefined);
  const outputs = devices?.filter(({ kind }) => kind === "audiooutput") ?? [];
  const name = outputs.find(({ deviceId }) => deviceId === "default")?.label.replace(/^Default - /i, "");
  if (!name || !/headphone|headset|airpods|earbuds/i.test(name)) return;
  return outputs.find(({ deviceId, label }) => deviceId !== "default" && deviceId !== "communications" && label === name)?.deviceId;
}

interface Props {
  clip: PostAudioView;
  allowAutoplay?: boolean;
  covered?: boolean;
  draftFile?: Blob;
  onPlaying?: (playing: boolean) => void;
}

export default function PostAudioPlayer({ clip, allowAutoplay, covered, draftFile, onPlaying }: Props) {
  const root = useRef<HTMLDivElement>(null);
  const player = useRef<HTMLAudioElement>(null);
  const waveform = useRef<HTMLDivElement>(null);
  const [bars, setBars] = useState<number[]>([]);
  const [fit, setFit] = useState(0);
  const [source, setSource] = useState("");
  useEffect(() => {
    const element = waveform.current;
    if (!element || typeof ResizeObserver === "undefined") return;
    const measure = () => setFit(Math.max(8, Math.floor((element.clientWidth + 2) / 5)));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  useEffect(() => {
    if (!draftFile && !source) return;
    let active = true;
    const load = draftFile ? Promise.resolve(draftFile) : fetch(source).then((response) => response.blob());
    void load.then(analyseVoice).then(({ waveform }) => { if (active) setBars(waveform); }).catch(() => {});
    return () => { active = false; };
  }, [draftFile, source]);
  const attempt = useRef(0);
  const automatic = useRef(false);
  const [visible, setVisible] = useState(false);
  const [headphones, setHeadphones] = useState<string>();
  const [playing, setPlaying] = useState(false);
  const [waiting, setWaiting] = useState(false);
  const [time, setTime] = useState(0);
  const [error, setError] = useState(false);
  const enabled = useSyncExternalStore(subscribe, getLoud);

  function stop() {
    attempt.current++;
    player.current?.pause();
    setWaiting(false);
  }

  async function play(auto: boolean, output?: string) {
    const audio = player.current;
    if (!audio || (auto && current && !current.paused)) return;
    const run = ++attempt.current;
    automatic.current = auto;
    setError(false);
    setWaiting(true);
    try {
      const url = audio.src || await clip.source();
      if (attempt.current !== run || player.current !== audio) return;
      if (!audio.src) audio.src = url;
      setSource(url);
      if (typeof audio.setSinkId === "function" && audio.sinkId !== (output ?? "")) await audio.setSinkId(output ?? "");
      if (attempt.current !== run) return;
      if (auto && output && output !== await defaultHeadphoneSink()) return;
      if (attempt.current !== run) return;
      if (auto && current && !current.paused) return;
      // Starting by itself never interrupts a voice message playing in the background; a tap does.
      if (auto && voiceIsPlaying()) return;
      if (!auto) { pauseHeld(); stopChatSpeech(); }
      if (current !== audio) current?.pause();
      current = audio;
      await audio.play();
      if (attempt.current !== run) audio.pause();
    } catch (error) {
      if (attempt.current === run && (!auto || !(error instanceof DOMException && error.name === "NotAllowedError"))) setError(true);
    } finally {
      if (attempt.current === run) setWaiting(false);
    }
  }

  useEffect(() => {
    const node = root.current;
    if (!node) return;
    let inView = false;
    const update = () => setVisible(inView && document.visibilityState === "visible");
    const observer = new IntersectionObserver(([entry]) => {
      inView = !!entry?.isIntersecting;
      update();
    }, { rootMargin: "-15% 0px -15% 0px", threshold: 0 });
    observer.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => {
      observer.disconnect();
      document.removeEventListener("visibilitychange", update);
    };
  }, []);

  useEffect(() => {
    if (!visible || !allowAutoplay) return;
    let active = true;
    const update = () => {
      void defaultHeadphoneSink().then((sink) => { if (active) setHeadphones(sink); });
    };
    update();
    window.addEventListener("focus", update);
    navigator.mediaDevices?.addEventListener("devicechange", update);
    return () => {
      active = false;
      window.removeEventListener("focus", update);
      navigator.mediaDevices?.removeEventListener("devicechange", update);
    };
  }, [visible, allowAutoplay]);

  useEffect(() => {
    const audio = player.current;
    return () => {
      attempt.current++;
      audio?.pause();
      if (current === audio) current = undefined;
    };
  }, [clip]);

  useEffect(() => {
    if (covered || !visible) stop();
    else if (allowAutoplay && (enabled || headphones)) {
      if (automatic.current && player.current?.sinkId && player.current.sinkId !== headphones) stop();
      void play(true, enabled ? undefined : headphones);
    } else if (automatic.current) stop();
  }, [allowAutoplay, enabled, headphones, visible, clip, covered]);

  return <div ref={root} className="post-audio" data-component="PostAudioPlayer">
    <div className="cf-voice">
      <button type="button" className="cf-play" disabled={waiting}
        aria-label={t(playing ? "composer.pauseAudio" : "composer.playAudio")}
        onClick={() => { if (playing) stop(); else void play(false); }}>
        {playing ? "❚❚" : "▶"}
      </button>
      <div ref={waveform} className="cf-wave" data-component="ChatFiles"
        style={{ "--played": `${clip.duration ? Math.min(1, time / clip.duration) * 100 : 0}%` } as React.CSSProperties}>
        <VoiceBars bars={fitBars(bars.length ? bars : Array.from({ length: 64 }, () => 40), fit || 64)} />
        <input type="range" min={0} max={clip.duration || 1} step={0.05} value={time}
          aria-label={t("chats.a11yVoicePosition")} disabled={!source} onChange={(event) => {
            const position = Number(event.currentTarget.value);
            if (player.current) player.current.currentTime = position;
            setTime(position);
          }} />
      </div>
      <span className="cf-time" data-component="ChatFiles">{mediaDuration(time || clip.duration)}</span>
    </div>
    <audio ref={player} preload="none" onPlaying={() => { setPlaying(true); onPlaying?.(true); }}
      onPause={() => { setPlaying(false); onPlaying?.(false); }}
      onTimeUpdate={(event) => setTime(event.currentTarget.currentTime)}
      onEnded={() => { setPlaying(false); onPlaying?.(false); if (current === player.current) current = undefined; }} />
    {!draftFile && clip.transcript.text && <Transcript text={clip.transcript.text} lang={clip.transcript.lang}
      timings={clip.transcript.words} time={playing ? time : undefined} />}
    {error && <p role="status">{t("composer.audioPlaybackError")}</p>}
  </div>;
}
