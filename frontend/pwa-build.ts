import { createHash } from "node:crypto";
import { createReadStream } from "node:fs";
import { readFile, readdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import type { Plugin } from "vite";

/** Fingerprint the finished artifact, including public files and the notification worker. */
async function fingerprint(directory: string) {
  const hash = createHash("sha256");
  async function visit(relative: string) {
    const entries = await readdir(join(directory, relative), { withFileTypes: true });
    for (const entry of entries.sort((a, b) => a.name < b.name ? -1 : a.name === b.name ? 0 : 1)) {
      const file = join(relative, entry.name);
      if (entry.isDirectory()) {
        await visit(file);
      } else {
        const path = join(directory, file);
        const digest = createHash("sha256");
        for await (const chunk of createReadStream(path)) digest.update(chunk);
        hash.update(file + "\0" + digest.digest("hex"));
      }
    }
  }
  await visit("");
  return hash.digest("hex");
}

export default function pwaBuild(): Plugin {
  return {
    name: "socialhub-pwa",
    apply: "build",
    transformIndexHtml: {
      order: "post",
      handler: (html) => ({
        html: html.replace(/<title>[^<]*<\/title>/, "<title>SocialHub</title>"),
        tags: [
          { tag: "link", attrs: { rel: "manifest", href: "/pwa/manifest.webmanifest" } },
          { tag: "meta", attrs: { name: "theme-color", content: "#fff8ef" } },
        ],
      }),
    },
    async writeBundle({ dir }) {
      if (!dir) throw new Error("Missing PWA output directory");
      const version = await fingerprint(dir);
      const index = join(dir, "index.html");
      const html = await readFile(index, "utf8");
      await writeFile(index, html.replace("</head>", `  <meta name="socialhub-build" content="${version}" />\n  </head>`));
      await writeFile(join(dir, "pwa", "version.json"), JSON.stringify({ version }) + "\n");
    },
  };
}
