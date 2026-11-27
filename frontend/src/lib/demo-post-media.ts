export interface PreparedPostMedia {
  id: string;
  kind: "image" | "video";
  file: Blob;
  thumbnail: Blob;
  width: number;
  height: number;
  duration?: number;
  /** Videos: still frames (JPEG) so a public video can be checked without decoding video. */
  keyframes?: Blob[];
}

export const MAX_POST_FILE_BYTES = 40 * 1024 * 1024;
export const MAX_POST_IMAGES = 8;
export const POST_MEDIA_ACCEPT = "image/jpeg,image/png,image/webp,image/gif,image/heic,image/heif,video/mp4,video/webm,video/quicktime,.jpg,.jpeg,.png,.webp,.gif,.heic,.heif,.mp4,.webm,.mov";

function dimensions(width: number, height: number, maxEdge: number) {
  const scale = Math.min(1, maxEdge / Math.max(width, height));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

async function renderFrame(source: CanvasImageSource, width: number, height: number, maxEdge: number, type: string) {
  const canvas = document.createElement("canvas");
  Object.assign(canvas, dimensions(width, height, maxEdge));
  const context = canvas.getContext("2d");
  if (!context) throw new Error("Photos and video previews aren’t available here.");
  context.drawImage(source, 0, 0, canvas.width, canvas.height);
  return new Promise<Blob>((resolve, reject) => {
    canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error("Couldn’t create a media preview.")), type, 0.88);
  });
}

async function prepareImage(file: File) {
  let source: CanvasImageSource;
  let width: number;
  let height: number;
  let dispose: (() => void) | undefined;
  try {
    const bitmap = await createImageBitmap(file, { imageOrientation: "from-image" });
    ({ width, height } = bitmap);
    source = bitmap;
    dispose = () => bitmap.close();
  } catch {
    const image = new Image();
    const url = URL.createObjectURL(file);
    try {
      image.src = url;
      await image.decode();
    } catch {
      URL.revokeObjectURL(url);
      throw new Error("This image couldn’t be opened on this device.");
    }
    source = image;
    width = image.naturalWidth;
    height = image.naturalHeight;
    dispose = () => URL.revokeObjectURL(url);
  }
  try {
    const imageType = file.type === "image/jpeg" || /\.jpe?g$/i.test(file.name) ? "image/jpeg" : "image/png";
    const [clean, thumbnail] = await Promise.all([
      renderFrame(source, width, height, 2048, imageType),
      renderFrame(source, width, height, 480, "image/webp"),
    ]);
    return { kind: "image" as const, file: clean, thumbnail, ...dimensions(width, height, 2048) };
  } finally {
    dispose();
  }
}

function ready(video: HTMLVideoElement, event: "loadeddata" | "seeked") {
  return new Promise<void>((resolve, reject) => {
    const fail = () => finish(new Error("This video couldn’t be played on this device."));
    const done = () => finish();
    const timeout = window.setTimeout(fail, 12000);
    function finish(error?: Error) {
      clearTimeout(timeout);
      video.removeEventListener(event, done);
      video.removeEventListener("error", fail);
      if (error) reject(error);
      else resolve();
    }
    video.addEventListener(event, done);
    video.addEventListener("error", fail);
  });
}

async function prepareVideo(file: Blob) {
  const video = document.createElement("video");
  const url = URL.createObjectURL(file);
  video.preload = "auto";
  video.muted = true;
  video.playsInline = true;
  try {
    const loaded = ready(video, "loadeddata");
    video.src = url;
    await loaded;
    // Some browser-recorded WebM files reveal their length only after a seek.
    if (video.duration === Infinity) {
      let seek = ready(video, "seeked");
      video.currentTime = 1e10;
      await seek;
      seek = ready(video, "seeked");
      video.currentTime = 0;
      await seek;
    }
    const { duration, videoWidth: width, videoHeight: height } = video;
    if (!width || !height || !Number.isFinite(duration) || duration <= 0)
      throw new Error("This video doesn’t have a playable picture and duration.");
    const thumbnail = await renderFrame(video, width, height, 480, "image/webp");
    const keyframes: Blob[] = [];
    for (const share of [0.15, 0.4, 0.65, 0.9]) {
      const seek = ready(video, "seeked");
      video.currentTime = duration * share;
      await seek;
      keyframes.push(await renderFrame(video, width, height, 1024, "image/jpeg"));
    }
    return { kind: "video" as const, file, thumbnail, width, height, duration, keyframes };
  } finally {
    video.removeAttribute("src");
    video.load();
    URL.revokeObjectURL(url);
  }
}

export async function preparePostMedia(file: File): Promise<PreparedPostMedia> {
  if (file.size > MAX_POST_FILE_BYTES) throw new Error("Each file can be up to 40 MB.");
  const mime = file.type.toLowerCase();
  const isImage = /^image\/(jpeg|png|webp|gif|hei[cf])$/.test(mime) || /\.(jpe?g|png|webp|gif|hei[cf])$/i.test(file.name);
  const isVideo = /^video\/(mp4|webm|quicktime)$/.test(mime) || /\.(mp4|webm|mov)$/i.test(file.name);
  if (!isVideo && !isImage) throw new Error("Choose a JPEG, PNG, WebP, GIF, HEIC, MP4, WebM or MOV file.");
  const id = crypto.randomUUID();
  return { id, ...(isVideo ? await prepareVideo(file) : await prepareImage(file)) };
}

export function mediaDuration(seconds: number) {
  const total = Math.max(1, Math.round(seconds));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}
