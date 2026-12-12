import { expect, test } from "@playwright/test";

test("the read-aloud transport advances through text and original voice while hidden", async ({ page }) => {
  await page.addInitScript(() => {
    const handlers = new Map<string, () => void>();
    const clips: HTMLAudioElement[] = [];
    const syntheses: string[] = [];
    Object.assign(window, { readAloudTest: { handlers, clips, syntheses } });
    Object.defineProperty(navigator, "mediaSession", {
      value: {
        metadata: null, playbackState: "none",
        setActionHandler(action: string, handler: (() => void) | null) {
          if (handler) handlers.set(action, handler);
          else handlers.delete(action);
        },
      },
    });
    const BrowserWorker = window.Worker;
    window.Worker = new Proxy(BrowserWorker, {
      construct(target, args) {
        if (!String(args[0]).includes("read-aloud.worker")) return Reflect.construct(target, args);
        const worker = {
          onmessage: (_event: { data: unknown }) => {},
          postMessage(message: { type: string; id: number; text: string }) {
            if (message.type === "synthesize") syntheses.push(message.text);
            const data = message.type === "status" ? { type: "status", installed: true }
              : { type: "audio", id: message.id, rate: 8000, samples: new Float32Array(16_000).fill(0.01) };
            queueMicrotask(() => worker.onmessage({ data }));
          },
        };
        return worker;
      },
    });
    const NativeAudio = window.Audio;
    window.Audio = new Proxy(NativeAudio, {
      construct(target, args) {
        const element = Reflect.construct(target, args) as HTMLAudioElement;
        clips.push(element);
        return element;
      },
    });
  });
  await page.goto("/dev/preview/ReadAloudButton?chrome=0");
  const button = page.getByRole("button", { name: "Speak message" });
  await expect(button).toBeVisible();
  await page.evaluate(async () => {
    const playerPath = "/src/lib/read-aloud/player.ts";
    const { requestSpeech, checkSpeechModel } = await import(/* @vite-ignore */ playerPath);
    checkSpeechModel();
    const voice = "data:audio/wav;base64,UklGRigAAABXQVZFZm10IBAAAAABAAEAQB8AAIA+AAACABAAZGF0YQQAAAD/fwCA";
    const chat = { id: "fixture", messages: [
      { id: "first", authorId: "a", text: "First private text" },
      { id: "voice", authorId: "b", text: "Private transcript", media: [{ kind: "audio", local: { full: voice } }] },
      { id: "last", authorId: "c", text: "Last private text" },
    ] };
    document.querySelector(".read-aloud-play")!.addEventListener("click", () => requestSpeech({
      chatId: chat.id, messageId: "first", chat: () => chat,
      sender: ({ authorId }: { authorId: string }) => ({ a: "First sender", b: "Voice sender", c: "Last sender" })[authorId],
    }), { once: true });
  });
  await button.click();

  const action = (name: string) => page.evaluate((name) => {
    (window as unknown as { readAloudTest: { handlers: Map<string, () => void> } }).readAloudTest.handlers.get(name)?.();
  }, name);
  const title = () => page.evaluate(() => navigator.mediaSession.metadata?.title);
  const playing = () => page.evaluate(() => navigator.mediaSession.playbackState);
  await expect.poll(title).toBe("First sender");
  await expect.poll(() => page.evaluate(() => {
    const { clips } = (window as unknown as { readAloudTest: { clips: HTMLAudioElement[] } }).readAloudTest;
    return clips.length === 1 && !clips[0].paused;
  })).toBe(true);
  await page.evaluate(() => {
    Object.defineProperty(document, "visibilityState", { value: "hidden" });
    Object.defineProperty(document, "hidden", { value: true });
    document.dispatchEvent(new Event("visibilitychange"));
  });
  const offset = () => page.evaluate(async () => {
    const path = "/src/lib/read-aloud/player.ts";
    const { speechProgress } = await import(/* @vite-ignore */ path);
    return speechProgress().spoken?.get("first")?.offset;
  });
  await expect.poll(offset).toBeGreaterThan(0);
  await action("pause");
  await expect.poll(playing).toBe("paused");
  await action("nexttrack");
  await expect.poll(title).toBe("Voice sender");
  await expect.poll(() => page.evaluate(() => {
    const { clips } = (window as unknown as { readAloudTest: { clips: HTMLAudioElement[] } }).readAloudTest;
    return clips.length === 1 && clips[0].paused && clips[0].src.startsWith("data:audio/wav");
  })).toBe(true);
  await action("play");
  await expect.poll(title).toBe("Last sender");
  await action("previoustrack");
  await expect.poll(title).toBe("Last sender"); // The original voice clip finishes again.
  await expect.poll(playing).toBe("none");
  expect(await page.evaluate(() => {
    const { syntheses } = (window as unknown as { readAloudTest: { syntheses: string[] } }).readAloudTest;
    return syntheses;
  })).toEqual(["First private text", "Last private text", "Last private text"]);
  expect(await title()).toBeUndefined();
});
