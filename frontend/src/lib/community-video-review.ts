import { moderateCommunityPhoto } from "./private-photo/check";

export type LocalMediaVerdict = "clear" | "sensitive" | "unavailable";

function waiting(video: HTMLVideoElement, event: string, signal: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    const cleanup = () => {
      video.removeEventListener(event, ready);
      video.removeEventListener("error", failed);
      signal.removeEventListener("abort", failed);
    };
    const ready = () => { cleanup(); resolve(); };
    const failed = () => { cleanup(); reject(new Error("unavailable")); };
    video.addEventListener(event, ready, { once: true });
    video.addEventListener("error", failed, { once: true });
    if (signal.aborted) failed();
    else signal.addEventListener("abort", failed, { once: true });
  });
}

/** Only after opening a local blob. Bound seeks, classifier calls, pixels and wall time. */
export async function reviewCommunityVideo(source: string, signal: AbortSignal): Promise<LocalMediaVerdict> {
  if (!source.startsWith("blob:")) return "unavailable";
  const video = document.createElement("video");
  const stop = AbortSignal.any([signal, AbortSignal.timeout(2000)]);
  try {
    video.preload = "metadata";
    const loaded = waiting(video, "loadedmetadata", stop);
    video.src = source;
    await loaded;
    if (!Number.isFinite(video.duration) || video.duration <= 0 || video.duration > 30
      || video.videoWidth * video.videoHeight > 3840 * 2160) return "unavailable";
    const canvas = document.createElement("canvas");
    const scale = 384 / Math.max(video.videoWidth, video.videoHeight);
    canvas.width = Math.max(1, Math.round(video.videoWidth * scale));
    canvas.height = Math.max(1, Math.round(video.videoHeight * scale));
    const context = canvas.getContext("2d");
    if (!context) return "unavailable";
    const timestamps = [0.02, ...Array.from({ length: 6 }, (_, index) => (index + Math.random()) / 6), .98];
    for (const fraction of timestamps) {
      if (stop.aborted || document.hidden) return "unavailable";
      const seeked = waiting(video, "seeked", stop);
      video.currentTime = Math.max(.001, video.duration * fraction);
      await seeked;
      context.drawImage(video, 0, 0, canvas.width, canvas.height);
      const frame = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, "image/jpeg", .82));
      if (!frame || stop.aborted) return "unavailable";
      const result = await moderateCommunityPhoto(frame, true);
      if (result !== "clear") return result;
    }
    return "clear";
  } catch {
    return "unavailable";
  } finally {
    video.removeAttribute("src");
    video.load();
  }
}
