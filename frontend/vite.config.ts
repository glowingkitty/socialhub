import react from "@vitejs/plugin-react";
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
import { fileURLToPath } from "node:url";
import { existsSync } from "node:fs";
export default defineConfig(({ mode }) => {
  // The WASM client core exists only in the hidden real-backend test build
  // (VITE_BACKEND_MODE=real, after scripts/build-web-core.sh). Every other build, the public
  // demo included, maps it to a stub so it never needs or ships the WASM files.
  const real = loadEnv(mode, process.cwd(), "VITE_").VITE_BACKEND_MODE === "real";
  const generated = (file: string) => fileURLToPath(new URL(`./src/lib/backend/generated/${file}`, import.meta.url));
  const stub = fileURLToPath(new URL("./src/lib/backend/web-core-stub.ts", import.meta.url));
  // Profile verification face match (scripts/build-face.sh): only in the real build, when built.
  const faceDir = fileURLToPath(new URL("./src/lib/verification/generated/", import.meta.url));
  const face = real && existsSync(`${faceDir}socialhub_face.js`);
  const faceStub = fileURLToPath(new URL("./src/lib/verification/face-stub.ts", import.meta.url));
  // MediaPipe's package exports don't list its WASM files: point at them directly (served from this origin).
  const mediapipeWasm = fileURLToPath(new URL("./node_modules/@mediapipe/tasks-vision/wasm/", import.meta.url));
  return {
  plugins: [optionalMediabunny(), react()],
  resolve: {
    alias: [
      { find: "#lib", replacement: fileURLToPath(new URL("./src/lib", import.meta.url)) },
      { find: /^socialhub-web-core-wasm\?url$/, replacement: real ? `${generated("socialhub_web_core_bg.wasm")}?url` : stub },
      {
        find: /^socialhub-real-entry$/,
        replacement: fileURLToPath(new URL(`./src/lib/backend/${real ? "real-entry" : "real-entry-stub"}.ts`, import.meta.url)),
      },
      { find: /^socialhub-web-core$/, replacement: real ? generated("socialhub_web_core.js") : stub },
      { find: /^mediapipe-vision-loader\?url$/, replacement: `${mediapipeWasm}vision_wasm_internal.js?url` },
      { find: /^mediapipe-vision-binary\?url$/, replacement: `${mediapipeWasm}vision_wasm_internal.wasm?url` },
      { find: /^socialhub-face-wasm$/, replacement: face ? `${faceDir}socialhub_face.js` : faceStub },
      { find: /^socialhub-face-wasm-binary\?url$/, replacement: face ? `${faceDir}socialhub_face_bg.wasm?url` : `${faceStub}?url` },
    ],
  },
  publicDir: "static",
  build: { outDir: "build" },
  server: { host: "127.0.0.1", port: 5187, strictPort: true },
};
});
