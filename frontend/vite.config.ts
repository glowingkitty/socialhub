import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";
import { fileURLToPath } from "node:url";
export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: { "#lib": fileURLToPath(new URL("./src/lib", import.meta.url)) },
  },
  publicDir: "static",
  build: { outDir: "build" },
  server: { host: "127.0.0.1", port: 5187, strictPort: true },
});
