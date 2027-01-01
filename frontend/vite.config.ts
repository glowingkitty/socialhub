import react from "@vitejs/plugin-react";
import pwaBuild from "./pwa-build";
import { defineConfig, loadEnv, type Plugin } from "vite";

/**
 * Video transcoding loads `mediabunny` on demand. Until the package is installed, its import
 * resolves to a module that throws, so the composer falls back to sending small MP4/MOV originals.
 */
function optionalMediabunny(): Plugin {
  const missing = "\0mediabunny-missing";
  return {
    name: "socialhub-optional-mediabunny",
    enforce: "pre",
    async resolveId(id, importer, options) {
      if (id !== "mediabunny") return null;
      const found = await this.resolve(id, importer, { ...options, skipSelf: true });
      // The type-only fallback in tsconfig `paths` is not the package.
      return found && !found.id.includes("mediabunny-shim") ? found : missing;
    },
    load(id) {
      return id === missing ? 'throw new Error("mediabunny_not_installed");' : null;
    },
  };
}
/**
 * Dev servers stop by themselves after SOCIALHUB_VITE_IDLE_MINUTES (default 60) without a request
 * (owner rule, 6 Dec 2026: forgotten dev servers, days old and up to 1 GB each, filled the shared
 * dev host until the kernel OOM killer stopped every chat). Set it to 0 to keep a server running.
 */
function idleShutdown(): Plugin {
  const minutes = Number(process.env.SOCIALHUB_VITE_IDLE_MINUTES ?? 60);
  return {
    name: "socialhub-idle-shutdown",
    apply: "serve",
    configureServer(server) {
      if (!(minutes > 0)) return;
      let last = Date.now();
      server.middlewares.use((_req, _res, next) => {
        last = Date.now();
        next();
      });
      server.ws.on("connection", () => {
        last = Date.now();
      });
      const timer = setInterval(() => {
        if (Date.now() - last < minutes * 60_000) return;
        clearInterval(timer);
        server.config.logger.info(`socialhub: no request for ${minutes} min, stopping the dev server`);
        void server.close().finally(() => process.exit(0));
      }, 60_000);
      timer.unref();
    },
  };
}
/** The scanned code's claim (src/lib/connect-claim.ts) is its own small file and the first the page loads. */
function connectClaimFirst(): Plugin {
  const file = fileURLToPath(new URL("./src/lib/connect-claim.ts", import.meta.url));
  return {
    name: "socialhub-connect-claim-first",
    apply: "build",
    buildStart() {
      this.emitFile({ type: "chunk", id: file, name: "connect-claim" });
    },
    transformIndexHtml: {
      order: "post",
      handler(_html, { bundle }) {
        const chunk = Object.values(bundle ?? {}).find((entry) => entry.type === "chunk" && entry.facadeModuleId === file);
        if (!chunk) throw new Error("connect-claim is missing from the build");
        return [{ tag: "script", attrs: { type: "module", async: true, crossorigin: true, fetchpriority: "high", src: `/${chunk.fileName}` }, injectTo: "head-prepend" }];
      },
    },
  };
}
import { fileURLToPath } from "node:url";
import { existsSync } from "node:fs";
export default defineConfig(({ mode }) => {
  // The WASM client core exists only in the hidden real-backend test build
  // (VITE_BACKEND_MODE=real, after scripts/build-web-core.sh). Every other build, the public
  // demo included, maps it to a stub so it never needs or ships the WASM files.
  const real = loadEnv(mode, process.cwd(), "VITE_").VITE_BACKEND_MODE === "real";
  const generated = (file: string) => fileURLToPath(new URL(`./src/lib/backend/generated/${file}`, import.meta.url));
  const stub = fileURLToPath(new URL("./src/lib/backend/web-core-stub.ts", import.meta.url));
  // Profile verification face engine (scripts/build-face.sh): YuNet for the liveness check (the
  // demo runs it too) and the SFace match. Builds without it get a stub that fails clearly.
  const faceDir = fileURLToPath(new URL("./src/lib/verification/generated/", import.meta.url));
  const face = existsSync(`${faceDir}socialhub_face.js`);
  const faceStub = fileURLToPath(new URL("./src/lib/verification/face-stub.ts", import.meta.url));
  // Rough browser transcripts (scripts/build-whistle.sh): loaded only when a reader asks for one.
  // Builds without it get a stub that fails clearly ("not available in this build").
  const whistleDir = fileURLToPath(new URL("./src/lib/whistle/generated/", import.meta.url));
  const whistle = existsSync(`${whistleDir}socialhub_whistle.js`);
  const whistleStub = fileURLToPath(new URL("./src/lib/whistle/whistle-stub.ts", import.meta.url));
  // Voice pauses before sending (scripts/build-vad.sh): builds without it send the original.
  const vadDir = fileURLToPath(new URL("./src/lib/voice-pauses-wasm/generated/", import.meta.url));
  const vad = existsSync(`${vadDir}socialhub_vad.js`);
  const vadStub = fileURLToPath(new URL("./src/lib/voice-pauses-wasm/stub.ts", import.meta.url));
  // Home's picking logic (scripts/build-home.sh): builds without it show Home's start only.
  const homeDir = fileURLToPath(new URL("./src/lib/home/generated/", import.meta.url));
  const home = existsSync(`${homeDir}socialhub_home.js`);
  const homeStub = fileURLToPath(new URL("./src/lib/home/stub.ts", import.meta.url));
  return {
  plugins: [optionalMediabunny(), idleShutdown(), react(), ...(real ? [connectClaimFirst(), pwaBuild()] : [])],
  resolve: {
    alias: [
      { find: "#lib", replacement: fileURLToPath(new URL("./src/lib", import.meta.url)) },
      { find: /^socialhub-web-core-wasm\?url$/, replacement: real ? `${generated("socialhub_web_core_bg.wasm")}?url` : stub },
      {
        find: /^socialhub-real-entry$/,
        replacement: fileURLToPath(new URL(`./src/lib/backend/${real ? "real-entry" : "real-entry-stub"}.ts`, import.meta.url)),
      },
      { find: /^socialhub-web-core$/, replacement: real ? generated("socialhub_web_core.js") : stub },
      { find: /^socialhub-face-wasm$/, replacement: face ? `${faceDir}socialhub_face.js` : faceStub },
      { find: /^socialhub-whistle-wasm$/, replacement: whistle ? `${whistleDir}socialhub_whistle.js` : whistleStub },
      { find: /^socialhub-whistle-wasm-binary\?url$/, replacement: whistle ? `${whistleDir}socialhub_whistle_bg.wasm?url` : `${whistleStub}?url` },
      { find: /^socialhub-home-wasm$/, replacement: home ? `${homeDir}socialhub_home.js` : homeStub },
      { find: /^socialhub-home-wasm-binary\?url$/, replacement: home ? `${homeDir}socialhub_home_bg.wasm?url` : `${homeStub}?url` },
      { find: /^socialhub-vad-wasm$/, replacement: vad ? `${vadDir}socialhub_vad.js` : vadStub },
      { find: /^socialhub-vad-wasm-binary\?url$/, replacement: vad ? `${vadDir}socialhub_vad_bg.wasm?url` : `${vadStub}?url` },
      { find: /^socialhub-face-wasm-binary\?url$/, replacement: face ? `${faceDir}socialhub_face_bg.wasm?url` : `${faceStub}?url` },
    ],
  },
  publicDir: "static",
  worker: {
    format: "es",
    rollupOptions: {
      output: {
        entryFileNames: chunk => chunk.name === "check.worker"
          ? "assets/private-photo-check-[hash].js" : "assets/[name]-[hash].js",
      },
    },
  },
  build: {
    outDir: "build",
    // The local OCR worker resolves its language file by its fixed Tesseract name.
    rollupOptions: { output: { assetFileNames: (asset) => asset.names.includes("eng.traineddata.gz")
      ? "assets/ocr/[name][extname]" : "assets/[name]-[hash][extname]" } },
  },
  server: { host: "127.0.0.1", port: 5187, strictPort: true },
};
});
