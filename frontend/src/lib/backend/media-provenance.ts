import { REAL_BACKEND } from "./mode";

export type AiProvenance = "c2pa" | "iptc";

/** Read the original on this device before conversion or cropping strips its metadata. */
export async function mediaProvenance(file: Blob, signal?: AbortSignal): Promise<AiProvenance | undefined> {
  if (!REAL_BACKEND) return;
  const { core } = await import("./real");
  return core<AiProvenance | undefined>("media_provenance", { file }, undefined, { signal }).catch(() => undefined);
}
