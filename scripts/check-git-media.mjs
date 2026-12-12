#!/usr/bin/env node
// Reject proof captures, video and large binary blobs added to Git.
import { execFileSync, spawn } from "node:child_process";
import { once } from "node:events";
import { posix } from "node:path";

const video = new Set("mp4 m4v mov webm mkv avi wmv flv mpeg mpg ogv 3gp vob m2ts mxf 3g2 asf f4v".split(" "));
const proof = new Set(["proof", "proof-frames", "recordings", "screenshots", "playwright-report", "test-results"]);
const maxBinaryBytes = 5 * 1024 * 1024;
const filter = "--diff-filter=AMT";

function git(...args) {
  return execFileSync("git", args, { maxBuffer: 8 * 1024 * 1024 });
}

function addedPaths(revision) {
  const names = revision
    ? git("diff-tree", "--root", "-m", "-r", "--no-renames", filter, "--no-commit-id", "--name-only", "-z", revision)
    : git("diff", "--cached", "--no-renames", filter, "--name-only", "-z");
  return new Set(new TextDecoder("utf-8", { fatal: true }).decode(names).split("\0").filter(Boolean));
}

async function prefix(spec) {
  const child = spawn("git", ["cat-file", "blob", spec], { stdio: ["ignore", "pipe", "inherit"] });
  const close = once(child, "close");
  const chunks = [];
  let length = 0;
  for await (const chunk of child.stdout) {
    chunks.push(chunk.subarray(0, 8192 - length));
    length += chunks.at(-1).length;
    if (length === 8192) {
      child.kill();
      break;
    }
  }
  const [code] = await close;
  if (code && length < 8192) throw new Error(`Git could not read ${spec}`);
  return Buffer.concat(chunks, length);
}

async function rejection(path, spec) {
  const parts = path.toLowerCase().split("/");
  const extension = posix.extname(parts.pop()).slice(1);
  if (parts.some((part) => proof.has(part)) || video.has(extension)) return "proof capture or video";

  const large = Number(git("cat-file", "-s", spec)) > maxBinaryBytes;
  const transportExtension = extension === "ts" || extension === "mts";
  if (!large && !transportExtension) return undefined;
  const start = await prefix(spec);
  if (transportExtension && [[0, 188], [4, 192]].some(([offset, stride]) =>
    [0, 1, 2].every((packet) => start[offset + packet * stride] === 0x47))) {
    return "MPEG transport stream";
  }
  if (!large) return undefined;
  if (start.some((byte) => byte <= 8 || (byte >= 14 && byte <= 31))) return "binary over 5 MiB";
  try {
    new TextDecoder("utf-8", { fatal: true }).decode(start, { stream: true });
  } catch {
    return "binary over 5 MiB";
  }
  return undefined;
}

const args = process.argv.slice(2);
if (args.length && (args.length !== 3 || args[0] !== "--range")) {
  throw new Error("Usage: node scripts/check-git-media.mjs [--range BASE HEAD]");
}
const [, base, head] = args;
const revisions = head
  ? git("rev-list", !base || /^0+$/.test(base) ? head : `${base}..${head}`).toString().trim().split("\n").filter(Boolean)
  : [null];
const seen = new Set();
for (const revision of revisions) {
  for (const path of addedPaths(revision)) {
    const spec = `${revision ?? ""}:${path}`;
    const key = `${path}\0${git("rev-parse", "--verify", spec).toString().trim()}`;
    if (seen.has(key)) continue;
    seen.add(key);
    const reason = await rejection(path, spec);
    if (!reason) continue;
    process.exitCode = 1;
    console.error(`${JSON.stringify(path)}: ${reason}`);
  }
}
if (process.exitCode) console.error("Store proof screenshots and recordings outside Git and link them in Discord.");
