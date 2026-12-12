#!/usr/bin/env node
import { createReadStream } from "node:fs";
import { readdir, stat } from "node:fs/promises";
import { join } from "node:path";

const root = process.argv[2];
if (!root || !(await stat(root)).isDirectory()) throw new Error("Provide the release bundle directory.");

const phrase = "browser demo";
const patterns = [Buffer.from(phrase), Buffer.from(phrase, "utf16le"), Buffer.from(phrase, "utf16le").swap16()];
const overlap = Math.max(...patterns.map((pattern) => pattern.length)) - 1;

async function scan(dir) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) await scan(path);
    else if (entry.isFile()) {
      let tail = Buffer.alloc(0);
      for await (const chunk of createReadStream(path)) {
        const bytes = Buffer.concat([tail, chunk]);
        for (let index = 0; index < bytes.length; index += 1) {
          if (bytes[index] >= 65 && bytes[index] <= 90) bytes[index] += 32;
        }
        if (patterns.some((pattern) => bytes.includes(pattern))) throw new Error(`Fixture copy in release bundle: ${path}`);
        tail = bytes.subarray(-overlap);
      }
    }
  }
}

await scan(root);
console.log("Gathering release copy check passed.");
