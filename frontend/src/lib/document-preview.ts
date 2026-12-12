import { t } from "#lib/i18n";
import { isPdf, MAX_DOCUMENT_BYTES } from "./chat-files";

const MAX_PREVIEW_SOURCE = MAX_DOCUMENT_BYTES;
const OFFICE_PART_LIMIT = 1024 * 1024;
const WORD = "http://schemas.openxmlformats.org/wordprocessingml/2006/main";
const SHEET = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
const DRAWING = "http://schemas.openxmlformats.org/drawingml/2006/main";

function xml(source: string) {
  if (/<!DOCTYPE/i.test(source)) throw new Error("Unsupported XML");
  const document = new DOMParser().parseFromString(source, "application/xml");
  if (document.getElementsByTagName("parsererror").length) throw new Error("Invalid XML");
  return document;
}

async function officePart(data: Uint8Array<ArrayBuffer>, path: string) {
  const { unzipSync, strFromU8 } = await import("fflate");
  const entry = unzipSync(data, { filter: (entry) => entry.name === path && entry.originalSize <= OFFICE_PART_LIMIT })[path];
  return entry ? xml(strFromU8(entry)) : undefined;
}

function lines(document: Document | undefined, namespace: string) {
  return Array.from(document?.getElementsByTagNameNS(namespace, "p") ?? []).slice(0, 20).map(
    (paragraph) => Array.from(paragraph.getElementsByTagNameNS(namespace, "t")).map((text) => text.textContent ?? "").join(""),
  );
}

function csvRows(source: string) {
  const rows: string[][] = [[]];
  const fields = /"((?:[^"]|"")*)"|([^",\r\n]+)|,|\r?\n|\r/g;
  let cell = "";
  for (const token of source.matchAll(fields)) {
    const row = rows[rows.length - 1];
    if (token[0] === ",") { row.push(cell); cell = ""; }
    else if (/^[\r\n]/.test(token[0])) {
      row.push(cell); cell = "";
      if (rows.length === 14) return rows;
      rows.push([]);
    } else cell += token[1]?.replaceAll('""', '"') ?? token[2];
  }
  rows[rows.length - 1].push(cell);
  return rows;
}

async function spreadsheet(data: Uint8Array<ArrayBuffer>) {
  const [sheet, strings] = await Promise.all([
    officePart(data, "xl/worksheets/sheet1.xml"), officePart(data, "xl/sharedStrings.xml"),
  ]);
  if (!sheet) return [];
  const shared = strings?.getElementsByTagNameNS(SHEET, "si");
  return Array.from(sheet.getElementsByTagNameNS(SHEET, "row")).slice(0, 14).map((row) => {
    const values: string[] = [];
    for (const cell of Array.from(row.getElementsByTagNameNS(SHEET, "c"))) {
      const col = cell.getAttribute("r")?.match(/^[A-F](?=\d)/)?.[0];
      if (!col) continue;
      const value = cell.getElementsByTagNameNS(SHEET, "v")[0]?.textContent ?? "";
      const type = cell.getAttribute("t");
      values[col.charCodeAt(0) - 65] = type === "s" ? shared?.[Number(value)]?.textContent ?? "" :
        type === "inlineStr" ? cell.getElementsByTagNameNS(SHEET, "is")[0]?.textContent ?? "" : value;
    }
    return values;
  });
}

/** Paint plain document text or cached cell values. Office XML never becomes HTML. */
function snapshot(canvas: HTMLCanvasElement, rows: string[][], grid: boolean) {
  canvas.width = 480;
  canvas.height = grid ? 324 : 600;
  const context = canvas.getContext("2d");
  if (!context) throw new Error("Preview unavailable");
  context.fillStyle = "white";
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.font = "15px sans-serif";
  context.textBaseline = "middle";
  rows.slice(0, grid ? 14 : 20).forEach((row, y) => {
    row.slice(0, grid ? 6 : 1).forEach((value, x) => {
      const left = grid ? 12 + x * 76 : 28;
      const top = grid ? 12 + y * 21 : 28 + y * 26;
      const width = grid ? 76 : 424;
      context.save();
      context.beginPath();
      context.rect(left, top, width, grid ? 21 : 26);
      context.clip();
      if (grid) {
        context.strokeStyle = "#b8c5d4";
        context.strokeRect(left, top, width, 21);
      }
      context.fillStyle = "#172131";
      context.fillText(value.slice(0, 180).replace(/[\r\n]/g, " "), left + 4, top + 11);
      context.restore();
    });
  });
}

export async function makeDocumentPreview(file: Blob, name: string, mime: string, chat = false): Promise<{ thumbnail: Blob; pages?: number; summary?: string[] } | undefined> {
  const extension = name.split(".").pop()?.toLowerCase();
  const pdf = isPdf(name, mime);
  if (!file.size || file.size > MAX_PREVIEW_SOURCE || (!pdf && !/^(docx|xlsx|csv|tsv|txt|md|markdown|pptx)$/.test(extension ?? ""))) return;
  const canvas = document.createElement("canvas");
  let pages: number | undefined;
  let summary: string[] | undefined;
  if (pdf) {
    const { loadPdf, renderPdfPage } = await import("./pdf-render");
    const task = loadPdf(await file.arrayBuffer());
    try {
      const document = await task.promise;
      pages = document.numPages;
      await renderPdfPage(document, 1, canvas, chat ? 960 : 480);
      if (chat && "Summarizer" in globalThis && pages <= 40) {
        try {
          const signal = AbortSignal.timeout(3500);
          const parts: string[] = [];
          let length = 0;
          for (let position = 1; position <= pages && length <= 12_000 && !signal.aborted; position++) {
            const page = await document.getPage(position);
            const content = await page.getTextContent();
            const text = content.items.map((item) => "str" in item ? item.str + (item.hasEOL ? "\n" : " ") : "").join("");
            parts.push(text);
            length += text.length;
          }
          const text = parts.join("\n").trim();
          if (length <= 12_000 && text.length >= 300 && !signal.aborted) {
            const { summarizeMessage } = await import("./message-summary");
            summary = (await summarizeMessage(text, undefined, signal))
              .map((bullet) => Array.from(bullet).slice(0, 500).join("").trim()).filter(Boolean);
          }
        } catch {
          // A PDF preview still works when local text extraction or summarization fails.
        }
      }
    } finally {
      await task.destroy();
    }
  } else {
    let rows: string[][];
    if (extension === "csv") {
      rows = csvRows(await file.slice(0, OFFICE_PART_LIMIT).text());
    } else if (extension === "tsv") {
      rows = (await file.slice(0, OFFICE_PART_LIMIT).text()).split(/\r?\n/, 14).map((line) => line.split("\t", 6));
    } else if (/^(txt|md|markdown)$/.test(extension ?? "")) {
      rows = (await file.slice(0, OFFICE_PART_LIMIT).text()).split(/\r?\n/, 20).map((line) => [line]);
    } else {
      const data = new Uint8Array(await file.arrayBuffer());
      if (extension === "xlsx") rows = await spreadsheet(data);
      else {
        const word = extension === "docx";
        rows = lines(await officePart(data, word ? "word/document.xml" : "ppt/slides/slide1.xml"), word ? WORD : DRAWING).map((line) => [line]);
      }
    }
    if (!rows.some((row) => row.some((value) => value.trim()))) return;
    snapshot(canvas, rows, extension === "csv" || extension === "tsv" || extension === "xlsx");
  }
  const thumbnail = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.8));
  return thumbnail ? { thumbnail, pages, summary: summary?.length ? summary : undefined } : undefined;
}


export const isPublicDocumentName = (name: string) => /\.(pdf|docx|xlsx|csv|tsv|txt|md|markdown|pptx)$/i.test(name);
export const publicDocumentError = () => t("composer.publicDocumentTypes");

export async function preparePostDocument(file: File, id: string): Promise<import("./demo-post-media").PreparedPostMedia> {
  if (!file.size) throw new Error("Choose a document that isn’t empty.");
  if (file.size > MAX_DOCUMENT_BYTES) throw new Error("Documents can be up to 10 MB.");
  const clean = file.name.replace(/[\\/:*?"<>|\u0000-\u001f]/g, "").trim().replace(/^\.+/, "");
  const suffix = clean.match(/\.[^.]+$/)?.[0] ?? "";
  const filename = clean.slice(0, clean.length - suffix.length).slice(0, 105) + suffix.slice(0, 15);
  const preview = await makeDocumentPreview(file, filename, file.type).catch(() => undefined);
  const thumbnail = preview?.thumbnail ?? await documentCard(filename);
  const image = await createImageBitmap(thumbnail);
  try {
    return { id, kind: "image", file: thumbnail, thumbnail, width: image.width, height: image.height, document: { filename, file, pages: preview?.pages } };
  } finally { image.close(); }
}

async function documentCard(filename: string): Promise<Blob> {
  const canvas = document.createElement("canvas");
  canvas.width = 480;
  canvas.height = 360;
  const context = canvas.getContext("2d");
  if (!context) throw new Error("Couldn’t create a document preview.");
  context.fillStyle = "#f4f3ef";
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.fillStyle = "#fff";
  context.fillRect(40, 35, 400, 290);
  context.fillStyle = "#253b32";
  context.font = "600 21px sans-serif";
  context.fillText(filename, 64, 190, 352);
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error("Couldn’t create a document preview.")), "image/jpeg", 0.8);
  });
}
