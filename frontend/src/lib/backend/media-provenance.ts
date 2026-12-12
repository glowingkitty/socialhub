import { backend } from "./index";

export type AiProvenance = "c2pa" | "iptc";

/** Read the original on this device before conversion or cropping strips its metadata. */
export async function mediaProvenance(file: Blob, signal?: AbortSignal): Promise<AiProvenance | undefined> {
  return backend().readAiProvenance?.(file, signal).catch(() => undefined);
}
