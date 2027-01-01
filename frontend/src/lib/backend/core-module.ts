/** Fetches and compiles the core. A dropped connection only means asking again: without it nothing works. */
export async function loadCoreModule(url: string): Promise<WebAssembly.Module> {
  for (let tries = 0; ; tries++) {
    try {
      const response = await fetch(url);
      if (response.ok) {
        return response.headers.get("Content-Type")?.split(";")[0] === "application/wasm"
          ? await WebAssembly.compileStreaming(response)
          : await WebAssembly.compile(await response.arrayBuffer());
      }
      if (response.status < 500 || tries >= 8) throw new Error("core_wasm_unavailable");
    } catch (error) {
      // Bytes that will not become a core are damaged or not one: asked for twice more, then given up.
      if ((error as Error).message === "core_wasm_unavailable" || tries >= (error instanceof WebAssembly.CompileError ? 2 : 40)) throw error;
    }
    await new Promise((resolve) => setTimeout(resolve, Math.min(8_000, 500 * 2 ** Math.min(tries, 4))));
  }
}
