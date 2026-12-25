import type { Page } from "@playwright/test";

/**
 * An own microphone for tests: a generated tone instead of a device, and every track handed out is
 * remembered, so a test can check that none stays on. Playwright's WebKit has no MediaRecorder and
 * no fake microphone: there a small recorder that hands out a real WAV stands in for it.
 */
export interface MicPlan {
  /** What the browser answers when asked for the microphone. */
  mic?: "granted" | "asking" | "refused" | "missing";
  /** The recorder can't be created, or never reports that it stopped, or its sound can't be read. */
  recorder?: "works" | "broken" | "never-stops" | "unreadable";
  /** Transcription on the device. */
  words?: "ready" | "waits" | "fails" | "none";
}
interface MicStub { plan: MicPlan; tracks: MediaStreamTrack[]; asked: number; grant: (() => void)[]; finish: (() => void)[] }
declare global { interface Window { __mic: MicStub } }

export async function stubMicrophone(page: Page) {
  await page.addInitScript(() => {
    const stub: MicStub = window.__mic = { plan: {}, tracks: [], asked: 0, grant: [], finish: [] };
    const refuse = (name: string) => Promise.reject(new DOMException("test microphone", name));
    if (!navigator.mediaDevices) return; // about:blank
    // On the prototype: WebKit may drop a property set on `navigator.mediaDevices` itself.
    MediaDevices.prototype.getUserMedia = async (options) => {
      stub.asked += 1;
      const { mic = "granted" } = stub.plan;
      if (mic === "refused") return refuse("NotAllowedError");
      if (mic === "missing") return refuse("NotFoundError");
      if (mic === "asking") await new Promise<void>((resolve) => stub.grant.push(resolve));
      const tracks: MediaStreamTrack[] = [];
      if (options?.audio) {
        const context = new AudioContext();
        const tone = context.createOscillator();
        const target = context.createMediaStreamDestination();
        tone.connect(target);
        tone.start();
        tracks.push(...target.stream.getAudioTracks());
      }
      if (options?.video) {
        const canvas = Object.assign(document.createElement("canvas"), { width: 320, height: 240 });
        const paint = () => { canvas.getContext("2d")!.fillRect(0, 0, Math.random() * 320, 240); };
        paint();
        setInterval(paint, 100);
        tracks.push(...canvas.captureStream(10).getVideoTracks());
      }
      stub.tracks.push(...tracks);
      return new MediaStream(tracks);
    };

    /** One second of a quiet tone, 16 kHz mono WAV. */
    function wav() {
      const view = new DataView(new ArrayBuffer(44 + 32_000));
      const tag = (at: number, text: string) => [...text].forEach((c, i) => view.setUint8(at + i, c.charCodeAt(0)));
      tag(0, "RIFF"); view.setUint32(4, 32_036, true); tag(8, "WAVEfmt "); view.setUint32(16, 16, true);
      view.setUint16(20, 1, true); view.setUint16(22, 1, true); view.setUint32(24, 16_000, true);
      view.setUint32(28, 32_000, true); view.setUint16(32, 2, true); view.setUint16(34, 16, true);
      tag(36, "data"); view.setUint32(40, 32_000, true);
      for (let i = 0; i < 16_000; i++) view.setInt16(44 + i * 2, Math.sin(i / 6) * 9_000, true);
      return new Blob([view.buffer], { type: "audio/wav" });
    }
    class StandInRecorder extends EventTarget {
      static isTypeSupported() { return false; }
      state = "inactive";
      mimeType = "audio/wav";
      ondataavailable: ((event: Event) => void) | null = null;
      onstop: ((event: Event) => void) | null = null;
      sent = false;
      emit() {
        const event = Object.assign(new Event("dataavailable"), { data: this.sent ? new Blob() : wav() });
        this.sent = true;
        this.ondataavailable?.(event);
        this.dispatchEvent(event);
      }
      start() { this.state = "recording"; setTimeout(() => this.emit(), 250); }
      pause() { this.state = "paused"; }
      resume() { this.state = "recording"; }
      requestData() { setTimeout(() => this.emit()); }
      stop() {
        if (this.state === "inactive") return;
        this.state = "inactive";
        setTimeout(() => { this.emit(); this.onstop?.(new Event("stop")); });
      }
    }
    const Recorder = (window.MediaRecorder ?? StandInRecorder) as typeof MediaRecorder;
    window.MediaRecorder = new Proxy(Recorder, {
      construct(target, args) {
        const { recorder: plan } = stub.plan;
        if (plan === "broken") throw new DOMException("test recorder", "NotSupportedError");
        const recorder = Reflect.construct(target, args) as MediaRecorder;
        if (plan === "never-stops") recorder.stop = () => {};
        return recorder;
      },
    });
    const decode = BaseAudioContext.prototype.decodeAudioData;
    BaseAudioContext.prototype.decodeAudioData = function (...args) {
      return stub.plan.recorder === "unreadable" ? refuse("EncodingError") : decode.apply(this, args);
    };
    window.__socialhubRoughTranscript = async () => {
      const { words = "ready" } = stub.plan;
      if (words === "waits") await new Promise<void>((resolve) => stub.finish.push(resolve));
      if (words === "fails") throw new Error("transcriber_failed");
      return { text: words === "none" ? "" : "A garden update.", language: "en" };
    };
  });
}

export const plan = (page: Page, next: MicPlan) => page.evaluate((value) => { window.__mic.plan = value; }, next);
/** Everything that was still outstanding arrives late: the permission, then the words. */
export const answerLate = (page: Page) => page.evaluate(() => {
  for (const go of [...window.__mic.grant.splice(0), ...window.__mic.finish.splice(0)]) go();
});
export const liveTracks = (page: Page) => page.evaluate(() => window.__mic.tracks.filter((track) => track.readyState === "live").length);
