import { useRef, useState, type CSSProperties, type FormEvent, type ReactNode } from "react";
import "./catalog.css";

type Mode = "light" | "dark";
interface Token {
  id: string;
  type: string;
  css: string;
  target?: string;
}
interface Palette {
  id: string;
  name: string;
  light: Record<string, string>;
  dark: Record<string, string>;
}
interface Specimen {
  title: string;
  states?: string;
  wide?: boolean;
  children: ReactNode;
}
interface Props {
  title: string;
  defaultPalette: string;
  initialTheme?: Mode;
  palettes: Palette[];
  groups: { name: string; tokens: Token[] }[];
  sections: { title: string; specimens: Specimen[] }[];
  rules: { title: string; body: string }[];
  typography: ReactNode;
}
interface Edit extends Token {
  value: string;
  scope: string;
}

const properties: Record<string, string> = {
  color: "color",
  font: "font-family",
  fontSize: "font-size",
  length: "padding",
  relativeLength: "padding",
  alias: "padding",
  weight: "font-weight",
  number: "scale",
  duration: "animation-duration",
  bezier: "animation-timing-function",
  shadow: "box-shadow",
};

export default function Catalog({ title, defaultPalette, initialTheme = "light", palettes, groups, sections, rules, typography }: Props) {
  const [paletteId, setPaletteId] = useState(defaultPalette);
  const [mode, setMode] = useState<Mode>(initialTheme);
  const [editing, setEditing] = useState(false);
  const [edits, setEdits] = useState<Record<string, Edit>>({});
  const [group, setGroup] = useState("colours");
  const [selected, setSelected] = useState("");
  const [draft, setDraft] = useState("");
  const [error, setError] = useState("");
  const [status, setStatus] = useState("");
  const exportField = useRef<HTMLTextAreaElement>(null);
  const palette = palettes.find((entry) => entry.id === paletteId)!;
  const scope = `${palette.name}, ${mode}`;
  const colors: Token[] = Object.entries(palette[mode]).map(([id, css]) => ({ id, css, type: "color" }));
  const tokens = group === "colours" ? colors : groups.find((entry) => entry.name === group)!.tokens;
  const token = tokens.find(({ id }) => id === selected) ?? tokens[0];
  const editScope = group === "colours" ? scope : "all palettes and themes";
  const editId = `${editScope}/${token.id}`;
  const matchingEdits = Object.values(edits).filter((edit) => edit.scope === scope || edit.scope === "all palettes and themes");
  const overrides = Object.fromEntries(matchingEdits.map(({ id, value }) => [`--${id}`, value])) as CSSProperties;
  const changeList = Object.values(edits).map(({ id, css, value, target, scope }) =>
    `- For ${scope}, change ${target ? `${target} using ` : ""} ` + `--${id} from "${css}" to "${value}".`);
  const instructions = changeList.length
    ? ["Apply these design changes to the shared tokens, regenerate CSS and Swift, and verify web, iOS, iPadOS and macOS.", ...changeList].join("\n")
    : "";

  function selectToken(id: string) {
    setSelected(id);
    setDraft("");
    setError("");
  }

  function apply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const value = draft.trim();
    if (!value || /[{};"'\\\r\n]/.test(value.replace(/^"[^"\\]+"(?=,)/, "")) || /url\s*\(|\/\*/i.test(value) || !CSS.supports(properties[token.type], value)) {
      setError("Enter a valid CSS value for this token.");
      return;
    }
    setEdits((current) => {
      const next = { ...current };
      if (value === token.css) delete next[editId];
      else next[editId] = { ...token, value, scope: editScope };
      return next;
    });
    setError("");
    setStatus(`Preview updated for --${token.id}.`);
  }

  async function copy() {
    try {
      await navigator.clipboard.writeText(instructions);
      setStatus("Changes copied.");
    } catch {
      exportField.current?.focus();
      exportField.current?.select();
      setStatus("Changes selected. Copy them with your device’s copy command.");
    }
  }

  return (
    <main className="design-catalog" data-token-scope="" data-palette={paletteId} data-theme={mode} style={overrides}>
      <div className="design-shell">
        <header className="design-header">
          <div>
            <h1>{title}</h1>
            <p>Design system</p>
          </div>
          <div className="design-controls">
            <label>Palette
              <select value={paletteId} onChange={(e) => { setPaletteId(e.target.value); selectToken(""); }}>
                {palettes.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
              </select>
            </label>
            <label>Appearance
              <select value={mode} onChange={(e) => { setMode(e.target.value as Mode); selectToken(""); }}>
                <option value="light">Light</option>
                <option value="dark">Dark</option>
              </select>
            </label>
            <button type="button" className="button primary" aria-expanded={editing} aria-controls="design-editor"
              onClick={() => { setEditing(!editing); setStatus(""); }}>
              {editing ? "Close editor" : "Edit locally"}
            </button>
          </div>
        </header>
        <nav className="design-index" aria-label="Design sections">
          {["Foundations", ...sections.map((section) => section.title), "Layout & behaviour"].map((item, index) =>
            <a key={item} href={`#design-section-${index}`}>{item}</a>)}
        </nav>

        {editing && <section id="design-editor" className="design-editor" aria-labelledby="design-editor-title">
          <header>
            <h2 id="design-editor-title">Local edits</h2>
            <p>Edits apply to this preview and clear on reload. Copy the change list to request updates for web and Apple.</p>
          </header>
          <form onSubmit={apply}>
            <label>Group
              <select value={group} onChange={(e) => { setGroup(e.target.value); selectToken(""); }}>
                {["colours", ...groups.map(({ name }) => name)].map((name) =>
                  <option key={name} value={name}>{name[0].toUpperCase() + name.slice(1)}</option>)}
              </select>
            </label>
            <label>Token
              <select aria-label="Token" value={token.id} onChange={(e) => selectToken(e.target.value)}>
                {tokens.map(({ id }) => <option key={id} value={id}>--{id}</option>)}
              </select>
            </label>
            <label>New CSS value
              <input value={draft} placeholder={edits[editId]?.value ?? token.css} onChange={(e) => { setDraft(e.target.value); setError(""); }}
                autoComplete="off" maxLength={240} aria-invalid={!!error} aria-describedby={error ? "design-error" : undefined} />
            </label>
            <button type="submit" className="button primary">Apply preview</button>
          </form>
          {error && <p className="error" id="design-error" role="alert">{error}</p>}
          <p>Original <code>{token.css}</code> · {editScope}{token.target && ` · ${token.target}`}</p>
          <label>Change list
            <textarea readOnly value={instructions} placeholder="Your changes will appear here." ref={exportField} />
          </label>
          <div className="design-controls">
            <button type="button" className="button primary" disabled={!instructions} onClick={() => void copy()}>Copy changes</button>
            <button type="button" className="button outline" disabled={!instructions} onClick={() => {
              setEdits({}); setDraft(""); setError(""); setStatus("Preview reset.");
            }}>Reset edits</button>
            <span role="status">{status}</span>
          </div>
        </section>}

        <section className="design-section" id="design-section-0" aria-labelledby="design-foundations">
          <h2 id="design-foundations">Foundations</h2>
          <div className="design-grid">
            <article className="design-specimen">
              <h3>Typography</h3>
              <div className="design-type">{typography}</div>
            </article>
            <article className="design-specimen">
              <h3>Colours</h3>
              <ul className="design-swatches">
                {colors.map(({ id, css }) => <li key={id}>
                  <span className="design-swatch" style={{ backgroundColor: `var(--${id})` }} />
                  <code>--{id}</code><small>{edits[`${scope}/${id}`]?.value ?? css}</small>
                </li>)}
              </ul>
            </article>
            <article className="design-specimen design-specimen-wide">
              <h3>Spacing, radii, elevation and motion</h3>
              <div className="design-token-groups">
                {groups.filter(({ name }) => name !== "typography" && name !== "components").map(({ name, tokens }) =>
                  <dl key={name}>
                    <dt>{name}</dt>
                    {tokens.map(({ id, css }) => <dd key={id}><code>--{id}</code><small>{edits[`all palettes and themes/${id}`]?.value ?? css}</small></dd>)}
                  </dl>)}
              </div>
            </article>
          </div>
        </section>
        {sections.map(({ title, specimens }, index) => (
          <section className="design-section" key={title} id={`design-section-${index + 1}`} aria-labelledby={`design-title-${index}`}>
            <h2 id={`design-title-${index}`}>{title}</h2>
            <div className="design-grid">
              {specimens.map(({ title, states, children, wide }) => (
                <article className={`design-specimen${wide ? " design-specimen-wide" : ""}`} key={title}>
                  <header><h3>{title}</h3>{states && <p>{states}</p>}</header>
                  {children}
                </article>
              ))}
            </div>
          </section>
        ))}
        <section className="design-section" id={`design-section-${sections.length + 1}`} aria-labelledby="design-rules">
          <h2 id="design-rules">Layout &amp; behaviour</h2>
          <div className="design-grid">
            {rules.map(({ title, body }) => <article className="design-specimen" key={title}><h3>{title}</h3><p>{body}</p></article>)}
          </div>
        </section>
      </div>
    </main>
  );
}
