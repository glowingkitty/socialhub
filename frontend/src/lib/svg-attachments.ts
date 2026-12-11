const SVG = "http://www.w3.org/2000/svg";
const tags = new Set("svg g defs symbol use rect circle ellipse line polyline polygon path text tspan linearGradient radialGradient stop clipPath mask pattern".split(" "));
const attributes = new Set(("id x y x1 y1 x2 y2 width height viewBox preserveAspectRatio cx cy r rx ry fx fy fr d points transform " +
  "fill fill-rule fill-opacity stroke stroke-width stroke-linecap stroke-linejoin stroke-dasharray stroke-dashoffset stroke-miterlimit stroke-opacity " +
  "opacity color font-size font-weight font-style text-anchor dominant-baseline dx dy offset stop-color stop-opacity gradientUnits gradientTransform " +
  "spreadMethod clip-path clip-rule clipPathUnits mask maskUnits maskContentUnits patternUnits patternContentUnits patternTransform href").split(" "));

export const isSvgFile = (file: File) => file.type.toLowerCase() === "image/svg+xml" || /\.svg$/i.test(file.name);

const fragment = /^#[\w.-]+$/;
const resource = /^url\(#[\w.-]+\)$/;

/** Build a detached, static SVG image source. The UI only receives canvas-encoded raster bytes. */
export async function svgImageSource(file: Blob): Promise<Blob> {
  const unreadable = new Error("This SVG couldn’t be opened.");
  if (file.size > 2 * 1024 * 1024) throw unreadable;
  const source = await file.text();
  if (/<!DOCTYPE/i.test(source)) throw unreadable;
  const original = new DOMParser().parseFromString(source, "image/svg+xml").documentElement;
  if (original.localName !== "svg" || original.namespaceURI !== SVG) throw unreadable;

  const output = document.implementation.createDocument(SVG, "svg");
  let elements = 0;
  function copy(input: Element, target: Element, depth: number) {
    if (++elements > 10_000 || depth > 64) throw unreadable;
    for (const attr of Array.from(input.attributes)) {
      const href = attr.localName === "href" &&
        (attr.namespaceURI === null || attr.namespaceURI === "http://www.w3.org/1999/xlink");
      if (href && fragment.test(attr.value) && input.localName !== "use") target.setAttribute("href", attr.value);
      else if (!attr.namespaceURI && attributes.has(attr.name) && attr.name !== "href" &&
          (!attr.value.includes("(") || resource.test(attr.value) || /^(transform|gradientTransform|patternTransform)$/.test(attr.name))) {
        target.setAttribute(attr.name, attr.value);
      }
    }
    for (const node of Array.from(input.childNodes)) {
      if (node instanceof Element && node.namespaceURI === SVG && tags.has(node.localName) && node.localName !== "use") {
        const child = output.createElementNS(SVG, node.localName);
        target.append(child);
        copy(node, child, depth + 1);
      } else if (node.nodeType === Node.TEXT_NODE && (input.localName === "text" || input.localName === "tspan")) {
        target.append(output.createTextNode(node.textContent ?? ""));
      }
    }
  }

  const root = output.documentElement;
  copy(original, root, 0);
  const box = (root.getAttribute("viewBox") ?? "").trim().split(/[\s,]+/).map(Number);
  const width = Number.parseFloat(root.getAttribute("width") ?? "") || box[2] || 300;
  const height = Number.parseFloat(root.getAttribute("height") ?? "") || box[3] || 150;
  if (!(width > 0 && height > 0 && Number.isFinite(width + height))) throw unreadable;
  if (box.length !== 4 || !box.every(Number.isFinite) || !(box[2] > 0 && box[3] > 0)) {
    root.setAttribute("viewBox", `0 0 ${width} ${height}`);
  }
  const scale = Math.min(2560 / Math.max(width, height), 3);
  root.setAttribute("width", String(Math.max(1, Math.round(width * scale))));
  root.setAttribute("height", String(Math.max(1, Math.round(height * scale))));
  return new Blob([new XMLSerializer().serializeToString(output)], { type: "image/svg+xml" });
}

const rasters = new WeakMap<File, Promise<File>>();

/** Decode the sanitized source in image mode and return a metadata-free PNG for the composer. */
export function rasterAttachment(file: File): Promise<File> {
  if (!isSvgFile(file)) return Promise.resolve(file);
  const known = rasters.get(file);
  if (known) return known;
  const result = (async () => {
    const source = await svgImageSource(file);
    const url = URL.createObjectURL(source);
    try {
      const image = new Image();
      image.src = url;
      await image.decode();
      const canvas = document.createElement("canvas");
      canvas.width = image.naturalWidth;
      canvas.height = image.naturalHeight;
      canvas.getContext("2d")?.drawImage(image, 0, 0);
      const png = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/png"));
      if (!png) throw new Error("This SVG couldn’t be opened.");
      return new File([png], file.name.replace(/\.svg$/i, "").replace(/\.png$/i, "") + ".png", { type: "image/png" });
    } finally {
      URL.revokeObjectURL(url);
    }
  })();
  rasters.set(file, result);
  return result;
}
