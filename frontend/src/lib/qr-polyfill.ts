/** Loaded on demand: zxing-cpp WASM QR decoding for browsers without BarcodeDetector (iOS Safari, desktop Firefox/Linux Chrome). */
import { BarcodeDetector, prepareZXingModule } from "barcode-detector/ponyfill";
import wasmUrl from "zxing-wasm/reader/zxing_reader.wasm?url";

// Serve the .wasm from this origin instead of the library's default CDN, and
// start compiling it as soon as the scanner opens.
export const ready = prepareZXingModule({
  overrides: {
    locateFile: (path: string, prefix: string) =>
      path.endsWith(".wasm") ? wasmUrl : prefix + path,
  },
  fireImmediately: true,
});

export { BarcodeDetector };
