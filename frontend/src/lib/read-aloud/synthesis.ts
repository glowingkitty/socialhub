import { env, InferenceSession, Tensor } from "onnxruntime-web/wasm";
import wasmUrl from "onnxruntime-web/ort-wasm-simd-threaded.wasm?url";
import { readSpeechAsset } from "./model";

// Supertonic 3's single-speaker ONNX graph interface. See the bundled model notice.
interface Config {
  ae: { sample_rate: number; base_chunk_size: number };
  ttl: { chunk_compress_factor: number; latent_dim: number };
}
interface Style { dims: number[]; data: number[][][] }
const json = async <T>(path: string) => JSON.parse(await (await readSpeechAsset(path)).text()) as T;
const langs = new Set("en ko ja ar bg cs da de el es et fi fr hi hr hu id it lt lv nl pl pt ro ru sk sl sv tr uk vi".split(" "));

async function openModel() {
  env.wasm.numThreads = 1;
  env.wasm.wasmPaths = { wasm: wasmUrl };
  const config = await json<Config>("onnx/tts.json");
  const index = await json<number[]>("onnx/unicode_indexer.json");
  const style = await json<{ style_ttl: Style; style_dp: Style }>("voice_styles/F1.json");
  const tensor = ({ data, dims }: Style) => new Tensor("float32", Float32Array.from(data.flat(2)), dims);
  const sessions: InferenceSession[] = [];
  try {
    for (const file of ["duration_predictor", "text_encoder", "vector_estimator", "vocoder"]) {
      sessions.push(await InferenceSession.create(await (await readSpeechAsset(`onnx/${file}.onnx`)).arrayBuffer(),
        { executionProviders: ["wasm"] }));
    }
    return { sessions, config, index, ttl: tensor(style.style_ttl), dp: tensor(style.style_dp) };
  } catch (error) {
    await Promise.all(sessions.map((session) => session.release()));
    throw error;
  }
}

let engine: ReturnType<typeof openModel> | undefined;
export async function unloadSpeech() {
  const loaded = engine;
  engine = undefined;
  if (loaded) await Promise.all((await loaded).sessions.map((session) => session.release()));
}

export async function synthesize(text: string, language: string) {
  engine ??= openModel().catch((error) => { engine = undefined; throw error; });
  const { sessions: [duration, encoder, estimator, vocoder], config, index, ttl, dp } = await engine;
  const lang = langs.has(language) ? language : "na";
  let normalized = text.normalize("NFKD").replace(/[\p{Extended_Pictographic}\uFE0F\u200D]/gu, "")
    .replace(/[–‑—]/g, "-").replace(/[“”]/g, '"').replace(/[‘’]/g, "'")
    .replace(/[_\[\]|/#]/g, " ").replace(/\s+/g, " ").trim();
  if (!normalized) return { samples: new Float32Array(0), rate: config.ae.sample_rate };
  if (!/[.!?…:;"'。！？]$/.test(normalized)) normalized += ".";
  const codepoints = Array.from(`<${lang}>${normalized}</${lang}>`);
  const ids = BigInt64Array.from(codepoints, (char) => BigInt(index[char.codePointAt(0)!] ?? -1));
  const mask = new Tensor("float32", new Float32Array(ids.length).fill(1), [1, 1, ids.length]);
  const input = { text_ids: new Tensor("int64", ids, [1, ids.length]), text_mask: mask };
  const seconds = Number((await duration.run({ ...input, style_dp: dp })).duration.data[0]) / 1.05;
  if (!(seconds > 0 && seconds < 120)) throw new Error("invalid speech duration");
  const rate = config.ae.sample_rate;
  const latentLength = Math.ceil(seconds * rate / (config.ae.base_chunk_size * config.ttl.chunk_compress_factor));
  const channels = config.ttl.latent_dim * config.ttl.chunk_compress_factor;
  const embeddings = (await encoder.run({ ...input, style_ttl: ttl })).text_emb;
  const latentMask = new Tensor("float32", new Float32Array(latentLength).fill(1), [1, 1, latentLength]);
  const noise = Float32Array.from({ length: channels * latentLength }, () =>
    Math.sqrt(-2 * Math.log(1 - Math.random())) * Math.cos(2 * Math.PI * Math.random()));
  let latent: Tensor = new Tensor("float32", noise, [1, channels, latentLength]);
  const total = new Tensor("float32", [5], [1]);
  for (let step = 0; step < 5; step++) {
    latent = (await estimator.run({
      noisy_latent: latent, text_emb: embeddings, style_ttl: ttl, latent_mask: latentMask,
      text_mask: mask, current_step: new Tensor("float32", [step], [1]), total_step: total,
    })).denoised_latent;
  }
  const wav = (await vocoder.run({ latent })).wav_tts.data as Float32Array;
  return { samples: new Float32Array(wav.subarray(0, Math.round(seconds * rate))), rate };
}
