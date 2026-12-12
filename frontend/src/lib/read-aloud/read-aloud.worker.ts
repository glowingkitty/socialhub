/// <reference lib="webworker" />
import { downloadSpeechModel, removeSpeechModel, speechInstalled, type WorkerRequest, type WorkerResponse } from "./model";

const worker = self as DedicatedWorkerGlobalScope;
const send = (message: WorkerResponse, transfer: Transferable[] = []) => worker.postMessage(message, transfer);
let controller: AbortController | undefined;
let work = Promise.resolve();
let runtime: typeof import("./synthesis") | undefined;
worker.onmessage = ({ data }: MessageEvent<WorkerRequest>) => {
  if (data.type === "cancel") { controller?.abort(); return; }
  const operation = data.type;
  // Serialize access to the install and ONNX sessions.
  work = work.then(async () => {
    try {
      switch (data.type) {
        case "status":
          send({ type: "status", installed: await speechInstalled() });
          break;
        case "download":
          await navigator.locks.request("socialhub-speech-model", { signal: controller!.signal }, async () => {
            if (!(await speechInstalled())) {
              await downloadSpeechModel(controller!.signal, (progress) => send({ type: "progress", progress }));
            }
          });
          send({ type: "downloaded" });
          break;
        case "remove":
          await runtime?.unloadSpeech();
          await navigator.locks.request("socialhub-speech-model", removeSpeechModel);
          send({ type: "removed", installed: false });
          break;
        case "synthesize": {
          runtime ??= await import("./synthesis");
          const { samples, rate } = await runtime.synthesize(data.text, data.language);
          send({ type: "audio", id: data.id, samples, rate }, [samples.buffer]);
          break;
        }
      }
    } catch {
      if (operation === "download" && controller?.signal.aborted) send({ type: "cancelled" });
      else send({ type: "error", operation, id: data.type === "synthesize" ? data.id : undefined });
    } finally {
      if (operation === "download") controller = undefined;
    }
  });
  if (operation === "download") controller = new AbortController();
};
