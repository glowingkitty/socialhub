// Usage: node generate.mjs [--check] source.json output-directory [output.swift]
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";

const check = process.argv.includes("--check");
const [source, web, swift] = process.argv.slice(2).filter((arg) => arg !== "--check");
const { defaultPalette, palettes, tokens, rules = [], refined } = JSON.parse(await readFile(source, "utf8"));
const all = Object.fromEntries(Object.values(tokens).flatMap(Object.entries));
const variable = (name) => `var(--${name})`;
const cssValue = ({ type, value }) => {
  switch (type) {
    case "font": return `${JSON.stringify(value)}, system-ui, sans-serif`;
    case "fontSize":
    case "relativeLength": return `${value / 16}rem`;
    case "length": return `${value}px`;
    case "duration": return `${value}ms`;
    case "bezier": return `cubic-bezier(${value.join(", ")})`;
    case "alias": return variable(value);
    case "shadow": {
      const { offsetX, offsetY, blur, color, opacity } = value;
      const ink = opacity === undefined ? variable(color) : `color-mix(in srgb, ${variable(color)} ${opacity}%, transparent)`;
      return `${offsetX}px ${offsetY}px ${blur}px ${ink}`;
    }
    default: return String(value);
  }
};
const declaration = (selector, values) => `${selector} {\n${Object.entries(values).map(([name, value]) => `  --${name}: ${value};`).join("\n")}\n}\n`;
const header = "Generated from the design token source. Run the design token generator to update.";
const groups = Object.entries(tokens).map(([name, entries]) => ({
  name,
  tokens: Object.entries(entries).map(([id, entry]) => ({
    id, css: cssValue(entry), type: entry.type, ...(entry.target ? { target: entry.target } : {}),
  })),
}));
const root = Object.fromEntries(Object.entries(all).map(([name, entry]) => [name, cssValue(entry)]));
let css = `/* ${header} */\n${declaration(":root, [data-token-scope]", root)}`;
for (const palette of palettes) {
  for (const mode of ["light", "dark"]) {
    const isDefault = palette.id === defaultPalette;
    const named = `[data-palette="${palette.id}"]`;
    const selector = mode === "dark"
      ? `[data-theme="dark"]${named}${isDefault ? ', [data-theme="dark"]:not([data-palette])' : ""}`
      : `${isDefault ? ":root, " : ""}${named}`;
    css += declaration(selector, palette[mode]);
  }
}

// The refined design (docs/ui/refined) behind its switch: web only, on top of the values above, so
// without `data-design` nothing changes. Every appearance names every role, or a dark page would
// keep a light value.
if (refined) {
  const on = '[data-design="refined"]';
  css += declaration(`:root${on}`, Object.fromEntries(Object.values(refined.tokens).flatMap(Object.entries).map(([name, entry]) => [name, cssValue(entry)])));
  const roles = Object.keys(refined.palettes[defaultPalette].light).sort().join();
  for (const { id } of palettes) {
    const named = `[data-palette="${id}"]`;
    for (const mode of ["light", "dark"]) {
      const colors = refined.palettes[id][mode];
      if (Object.keys(colors).sort().join() !== roles) throw new Error(`Refined ${id} ${mode}: roles differ`);
      const theme = mode === "dark" ? '[data-theme="dark"]' : "";
      css += declaration(`${on}${theme}${named}${id === defaultPalette ? `, ${on}${theme}:not([data-palette])` : ""}`, colors);
    }
  }
}

async function emit(path, content) {
  if (check) {
    if (await readFile(path, "utf8").catch(() => "") !== content) throw new Error(`Stale generated file: ${path}`);
    return;
  }
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, content);
}

await emit(join(web, "tokens.css"), css);
await emit(join(web, "catalog.json"), JSON.stringify({ defaultPalette, palettes, groups, rules }, null, 2) + "\n");

if (swift) {
  const camel = (id) => id.replace(/-(\w)/g, (_, c) => c.toUpperCase());
  const rgba = (hex) => {
    const digits = hex.slice(1);
    const expanded = digits.length <= 4 ? [...digits].map((c) => c + c).join("") : digits;
    if (!/^(?:[\da-f]{6}|[\da-f]{8})$/i.test(expanded)) throw new Error(`Invalid color ${hex}`);
    return `0x${expanded}${expanded.length === 6 ? "ff" : ""}`;
  };
  const names = Object.keys(palettes[0].light);
  const argumentsFor = (colors) => names.map((name) => `${camel(name)}: ${rgba(colors[name])}`).join(", ");
  const constants = Object.entries(all).flatMap(([name, entry]) => {
    const { type, value } = entry;
    const id = camel(name);
    if (type === "font") return [`    public static let fontFamily = ${JSON.stringify(value)}`, `    public static let fontPostScript = ${JSON.stringify(entry.postScript)}`];
    if (type === "shadow") {
      const { offsetX, offsetY, blur, color, opacity = 100 } = value;
      return `    public static let ${id} = Shadow(x: ${offsetX}, y: ${offsetY}, blur: ${blur}, color: "${color}", opacity: ${opacity / 100})`;
    }
    if (type === "alias") return `    public static let ${id} = ${camel(value)}`;
    if (type === "bezier") return `    public static let ${id} = Curve(x1: ${value[0]}, y1: ${value[1]}, x2: ${value[2]}, y2: ${value[3]})`;
    return `    public static let ${id}: Double = ${value}`;
  }).join("\n");
  const branches = palettes.flatMap(({ id, light, dark }) => [light, dark].map((colors, index) =>
    `        case ("${id}", ${index === 1}): return Colors(${argumentsFor(colors)})`)).join("\n");
  const info = palettes.map(({ id, name, description, swatch }) =>
    `        Palette(id: ${JSON.stringify(id)}, name: ${JSON.stringify(name)}, description: ${JSON.stringify(description)}, swatch: ${rgba(swatch)})`).join(",\n");
  const catalogGroups = groups.map(({ name, tokens }) =>
    `        TokenGroup(name: ${JSON.stringify(name)}, tokens: [
${tokens.map(({ id, css, type }) =>
      `            Sample(id: ${JSON.stringify(id)}, css: ${JSON.stringify(css)}, type: ${JSON.stringify(type)})`).join(",\n")}
        ])`).join(",\n");
  const catalogRules = rules.map(({ title, body }) =>
    `        Rule(title: ${JSON.stringify(title)}, body: ${JSON.stringify(body)})`).join(",\n");
  await emit(swift, `// ${header}
public enum DesignTokens {
    public struct Colors: Sendable {
${names.map((name) => `        public let ${camel(name)}: UInt32`).join("\n")}
    }
    public struct Palette: Sendable {
        public let id: String
        public let name: String
        public let description: String
        public let swatch: UInt32
    }
    public struct Curve: Sendable {
        public let x1, y1, x2, y2: Double
    }
    public struct Shadow: Sendable {
        public let x, y, blur: Double
        public let color: String
        public let opacity: Double
    }

    public struct Sample: Sendable, Identifiable {
        public let id, css, type: String
    }
    public struct TokenGroup: Sendable, Identifiable {
        public var id: String { name }
        public let name: String
        public let tokens: [Sample]
    }
    public struct Rule: Sendable, Identifiable {
        public var id: String { title }
        public let title, body: String
    }

    public static let catalogGroups = [
${catalogGroups}
    ]
    public static let catalogRules: [Rule] = [
${catalogRules}
    ]

    public static let defaultPalette = ${JSON.stringify(defaultPalette)}
    public static func colorSamples(palette: String, dark: Bool) -> [(String, UInt32)] {
        let values = colors(palette: palette, dark: dark)
        return [
${names.map((name) => `            ("${name}", values.${camel(name)})`).join(",\n")}
        ]
    }
    public static let palettes = [
${info}
    ]

    public static func colors(palette: String, dark: Bool) -> Colors {
        switch (palette, dark) {
${branches}
        default: return colors(palette: defaultPalette, dark: dark)
        }
    }

${constants}
}
`);
}
