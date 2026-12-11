let worker: Worker | undefined;
let nextID = 0;
const pending = new Map<number, (result: string) => void>();

function resetWorker() {
  worker?.terminate();
  worker = undefined;
  for (const resolve of pending.values()) resolve("image_check_unavailable");
  pending.clear();
}

/** Reuse the loaded models between photos and keep the input on this device. */
export async function checkPrivatePhoto(photo: Blob) {
  const id = ++nextID;
  const result = await new Promise<string>(resolve => {
    if (!worker) {
      worker = new Worker(new URL("./check.worker.ts", import.meta.url), { type: "module" });
      worker.onmessage = ({ data }: MessageEvent<{ id: number; result: string }>) => {
        pending.get(data.id)?.(data.result);
        pending.delete(data.id);
        if (data.result === "image_check_unavailable") resetWorker();
      };
      worker.onerror = resetWorker;
      worker.onmessageerror = resetWorker;
    }
    pending.set(id, resolve);
    worker.postMessage({ id, photo });
  });
  if (result !== "passed") throw new Error(result);
}
