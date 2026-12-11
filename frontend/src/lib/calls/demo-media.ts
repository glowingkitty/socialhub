// i18n-ignore-file: the demo's drawn screen-share content stands for what the other person shares
/**
 * Generated video for the demo's calls (docs/reports/media-inventory.md: drawn by this code, no
 * files): a person's "camera" (their initials on a slowly moving gradient), your own preview, and
 * a shared "screen" (a simple document with headings and lines, for the zoomable viewer).
 * Each is a canvas captured as a MediaStream, so the call view shows them like real video.
 */
const palettes = [
  ["#ae5136", "#e6a57e"],
  ["#167b80", "#9fd3cf"],
  ["#6b5ca5", "#d9cdf2"],
  ["#3f7d4e", "#b9dcbf"],
];

function initials(name: string) {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0]?.toUpperCase() ?? "").join("") || "?";
}

function animate(canvas: HTMLCanvasElement, draw: (c: CanvasRenderingContext2D, t: number) => void) {
  const c = canvas.getContext("2d");
  if (!c) return () => {};
  let frame = 0;
  let running = true;
  const tick = (now: number) => {
    if (!running) return;
    draw(c, now / 1000);
    frame = requestAnimationFrame(tick);
  };
  frame = requestAnimationFrame(tick);
  return () => {
    running = false;
    cancelAnimationFrame(frame);
  };
}

/** A canvas stream with a stop that also ends its animation. */
function capture(canvas: HTMLCanvasElement, stopDrawing: () => void, fps: number): MediaStream {
  const stream = canvas.captureStream(fps);
  const track = stream.getVideoTracks()[0];
  const stop = track.stop.bind(track);
  track.stop = () => {
    stopDrawing();
    stop();
  };
  return stream;
}

/** A person's camera: their initials on a gradient that drifts slowly. */
export function demoCamera(name: string, seed = 0): MediaStream {
  const canvas = Object.assign(document.createElement("canvas"), { width: 640, height: 480 });
  const [a, b] = palettes[seed % palettes.length];
  const label = initials(name);
  const stop = animate(canvas, (c, t) => {
    const x = 320 + Math.cos(t * 0.4) * 160;
    const y = 240 + Math.sin(t * 0.3) * 120;
    const g = c.createRadialGradient(x, y, 40, 320, 240, 520);
    g.addColorStop(0, b);
    g.addColorStop(1, a);
    c.fillStyle = g;
    c.fillRect(0, 0, 640, 480);
    c.fillStyle = "rgba(255,255,255,0.92)";
    c.font = "600 150px system-ui, sans-serif";
    c.textAlign = "center";
    c.textBaseline = "middle";
    c.fillText(label, 320, 250 + Math.sin(t * 1.3) * 6);
  });
  return capture(canvas, stop, 24);
}

/** A shared screen: a document with a title, paragraphs and a small chart, readable when zoomed. */
export function demoScreen(title: string): MediaStream {
  const canvas = Object.assign(document.createElement("canvas"), { width: 1600, height: 1000 });
  const stop = animate(canvas, (c, t) => {
    c.fillStyle = "#f6f2ec";
    c.fillRect(0, 0, 1600, 1000);
    c.fillStyle = "#fff";
    c.fillRect(160, 60, 1280, 880);
    c.fillStyle = "#2b2b2b";
    c.font = "700 54px system-ui, sans-serif";
    c.fillText(title, 220, 160);
    c.font = "400 26px system-ui, sans-serif";
    const lines = [
      "Plan for Saturday: meet at the bakery at 10,",
      "walk along the river to the market (about 40 minutes),",
      "lunch at the long table near the fountain,",
      "and the photo walk in the old town afterwards.",
    ];
    lines.forEach((line, i) => c.fillText(line, 220, 240 + i * 46));
    const bars = [0.5, 0.8, 0.35, 0.65, 0.9];
    bars.forEach((h, i) => {
      c.fillStyle = i === Math.floor(t) % bars.length ? "#ae5136" : "#d9b8a6";
      c.fillRect(260 + i * 160, 820 - h * 300, 100, h * 300);
    });
    c.fillStyle = "#7a7a7a";
    c.font = "400 20px system-ui, sans-serif";
    c.fillText("Small print stays readable: zoom in with two fingers or the + button.", 220, 880);
  });
  return capture(canvas, stop, 5);
}
