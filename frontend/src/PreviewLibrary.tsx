import { useState } from "react";
import { sectionHref } from "#lib/navigation";
import { previewEntries } from "#lib/previews";
import { ui } from "#lib/demo";
import { useStore } from "#lib/store";
import "./PreviewLibrary.css";
export default function PreviewLibrary() {
  useStore();
  const [search, setSearch] = useState("");
  const entries = previewEntries().filter((p) =>
    p.name.toLowerCase().includes(search.toLowerCase()),
  );
  return (
    <div className="library">
      <header>
        <a
          href={sectionHref("people", { palette: ui.palette })}
          className="back"
        >
          ← Back to the demo
        </a>
        <p className="eyebrow">SOCIALHUB · DESIGN PLAYGROUND</p>
        <h1>
          Small pieces.
          <br />A connected experience.
        </h1>
        <p className="intro">
          Explore the components and responsive screens behind MySocialHub.
          Every preview uses the same example data as the app.
        </p>
        <label className="search">
          Find a component or screen
          <input
            value={search}
            onChange={(e) => setSearch(e.currentTarget.value)}
            placeholder="Try ProfileCard or ChatsPage"
          />
        </label>
      </header>
      {["Component", "Screen"].map((kind) => (
        <section key={kind}>
          <h2>
            {kind === "Component" ? "UI components" : "Responsive screens"}
          </h2>
          <div className="entry-grid">
            {entries
              .filter((e) => e.kind === kind)
              .map((entry) => (
                <a
                  key={entry.path}
                  href={`/dev/preview/${entry.path}?palette=${ui.palette}`}
                >
                  <span className="entry-type">{entry.kind}</span>
                  <h3>{entry.name}</h3>
                  <span className="arrow">↗</span>
                </a>
              ))}
          </div>
        </section>
      ))}
      <footer>
        For bare captures, append <code>?chrome=0</code>. Configure{" "}
        <code>variant</code>, <code>props</code>, <code>width</code>,{" "}
        <code>theme</code>, and <code>palette</code> in the URL.
      </footer>
    </div>
  );
}
