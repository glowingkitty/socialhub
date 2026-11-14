import { useEffect, useState, type ComponentType } from "react";
import { goto, usePage } from "#lib/router";
import { useStore } from "#lib/store";
import {
  componentModules,
  pageModules,
  fixtureModules,
  cloneProps,
} from "#lib/previews";
import "./Preview.css";

export default function Preview() {
  useStore();
  const page = usePage(),
    path = page.params.path || "",
    href = page.url.href;
  const bare = page.url.searchParams.get("chrome") === "0";
  const width = Math.min(
    2560,
    Math.max(162, Number(page.url.searchParams.get("width")) || 2560),
  );
  const [viewport, setViewport] = useState(0);
  const [loaded, setLoaded] = useState<{
    Component: ComponentType<any>;
  } | null>(null);
  const [props, setProps] = useState<Record<string, unknown>>({});
  const [variants, setVariants] = useState<string[]>([]),
    [error, setError] = useState(""),
    [fill, setFill] = useState(false);
  const variant = page.url.searchParams.get("variant"),
    raw = page.url.searchParams.get("props");
  useEffect(() => {
    const resize = () => setViewport(window.innerWidth);
    resize();
    window.addEventListener("resize", resize);
    return () => window.removeEventListener("resize", resize);
  }, []);
  useEffect(() => {
    document.title = `${path} · Component preview`;
  }, [path]);
  useEffect(() => {
    let cancelled = false;
    setLoaded(null);
    setError("");
    void (async () => {
      try {
        const folder = path.startsWith("pages/") ? "pages" : "components",
          name = path.replace(/^pages\//, "");
        const key = `/src/lib/${folder}/${name}`;
        const loader = (folder === "pages" ? pageModules : componentModules)[
            key + ".tsx"
          ],
          fixture = fixtureModules[key + ".preview.ts"];
        if (!loader || !fixture)
          throw new Error("This preview could not be found.");
        const [mod, data] = await Promise.all([loader(), fixture()]);
        if (data.hidden)
          throw new Error("Preview the application shell through a screen.");
        if (variant && !data.variants?.[variant])
          throw new Error(`Unknown variant: ${variant}`);
        let overrides: Record<string, unknown> = {};
        if (raw) {
          if (raw.length > 10000)
            throw new Error("Props exceed the preview limit.");
          const parsed: unknown = JSON.parse(raw);
          if (!parsed || Array.isArray(parsed) || typeof parsed !== "object")
            throw new Error("Props must be a JSON object.");
          overrides = parsed as Record<string, unknown>;
        }
        if (cancelled) return;
        setVariants(Object.keys(data.variants || {}));
        setProps(
          cloneProps({
            ...data.default,
            ...(variant ? data.variants?.[variant] : {}),
            ...overrides,
          }),
        );
        setFill(data.layout === "fill");
        setLoaded({ Component: mod.default });
      } catch (e) {
        if (!cancelled)
          setError(e instanceof Error ? e.message : "Preview failed.");
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [path, variant, raw]);
  const framed =
    page.url.searchParams.has("width") &&
    viewport > width + 1 &&
    !page.url.searchParams.has("embedded");
  const frameParams = new URLSearchParams(page.url.search);
  frameParams.set("chrome", "0");
  frameParams.set("embedded", "1");
  const frameUrl = page.url.pathname + "?" + frameParams.toString();
  const background = page.url.searchParams.get("background") || "var(--page)";
  function configure(key: string, value: string) {
    const url = new URL(href);
    if (value) url.searchParams.set(key, value);
    else url.searchParams.delete(key);
    void goto(url.pathname + url.search, { reset: false });
  }
  const Component = loaded?.Component;
  return (
    <>
      {!bare && (
        <header className="preview-toolbar">
          <a href="/dev/preview">← Library</a>
          <strong>{path}</strong>
          <label>
            Variant
            <select
              aria-label="Preview variant"
              value={variant || ""}
              onChange={(e) => configure("variant", e.currentTarget.value)}
            >
              <option value="">Default</option>
              {variants.map((name) => (
                <option key={name} value={name}>
                  {name}
                </option>
              ))}
            </select>
          </label>
          <label>
            Width
            <select
              aria-label="Preview width"
              value={page.url.searchParams.get("width") || ""}
              onChange={(e) => configure("width", e.currentTarget.value)}
            >
              <option value="">Responsive</option>
              <option value="162">Compact · 162</option>
              <option value="390">Phone · 390</option>
              <option value="768">Tablet · 768</option>
              <option value="1440">Laptop · 1440</option>
            </select>
          </label>
          <a
            href={
              page.url.pathname +
              page.url.search +
              (page.url.search ? "&" : "?") +
              "chrome=0"
            }
          >
            Bare preview ↗
          </a>
        </header>
      )}
      <div
        className={`preview-canvas${fill ? " fill" : ""}${bare ? " bare" : ""}`}
        style={{ background, maxWidth: `${width}px` }}
      >
        {framed ? (
          <iframe
            className="viewport-frame"
            title={`${path} at ${width} pixels`}
            src={frameUrl}
            style={{ width: `${width}px` }}
          />
        ) : error ? (
          <p role="alert">{error}</p>
        ) : Component ? (
          <div className="component-stage" data-preview-ready="true">
            <Component {...props} />
          </div>
        ) : (
          <span className="loading">Loading preview…</span>
        )}
      </div>
    </>
  );
}
