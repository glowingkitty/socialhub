import react from "@vitejs/plugin-react";
import { defineConfig, loadEnv } from "vite";
import { fileURLToPath } from "node:url";
export default defineConfig(({ mode }) => {
  // The WASM client core exists only in the hidden real-backend test build
  // (VITE_BACKEND_MODE=real, after scripts/build-web-core.sh). Every other build, the public
  // demo included, maps it to a stub so it never needs or ships the WASM files.
  const real = loadEnv(mode, process.cwd(), "VITE_").VITE_BACKEND_MODE === "real";
  const generated = (file: string) => fileURLToPath(new URL(`./src/lib/backend/generated/${file}`, import.meta.url));
  const stub = fileURLToPath(new URL("./src/lib/backend/web-core-stub.ts", import.meta.url));
  return {
  plugins: [react()],
  resolve: {
    alias: [
      { find: "#lib", replacement: fileURLToPath(new URL("./src/lib", import.meta.url)) },
      { find: /^socialhub-web-core-wasm\?url$/, replacement: real ? `${generated("socialhub_web_core_bg.wasm")}?url` : stub },
      {
        find: /^socialhub-real-entry$/,
        replacement: fileURLToPath(new URL(`./src/lib/backend/${real ? "real-entry" : "real-entry-stub"}.ts`, import.meta.url)),
      },
      { find: /^socialhub-web-core$/, replacement: real ? generated("socialhub_web_core.js") : stub },
    ],
  },
  publicDir: "static",
  build: { outDir: "build" },
  server: { host: "127.0.0.1", port: 5187, strictPort: true },
};
});
