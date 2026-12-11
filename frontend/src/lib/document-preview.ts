import { isPdf } from "./chat-files";

const MAX_PREVIEW_SOURCE = 20 * 1024 * 1024;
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

export async function makeDocumentPreview(file: Blob, name: string, mime: string): Promise<{ thumbnail: Blob; pages?: number } | undefined> {
  const extension = name.split(".").pop()?.toLowerCase();
  const pdf = isPdf(name, mime);
  if (!file.size || file.size > MAX_PREVIEW_SOURCE || (!pdf && !/^(docx|xlsx|csv|pptx)$/.test(extension ?? ""))) return;
  const canvas = document.createElement("canvas");
  let pages: number | undefined;
  if (pdf) {
    const { loadPdf, renderPdfPage } = await import("./pdf-render");
    const task = loadPdf(await file.arrayBuffer());
    try {
      const document = await task.promise;
      pages = document.numPages;
      await renderPdfPage(document, 1, canvas, 480);
    } finally {
      await task.destroy();
    }
  } else {
    let rows: string[][];
    if (extension === "csv") {
      rows = csvRows(await file.slice(0, OFFICE_PART_LIMIT).text());
    } else {
      const data = new Uint8Array(await file.arrayBuffer());
      if (extension === "xlsx") rows = await spreadsheet(data);
      else {
        const word = extension === "docx";
        rows = lines(await officePart(data, word ? "word/document.xml" : "ppt/slides/slide1.xml"), word ? WORD : DRAWING).map((line) => [line]);
      }
    }
    if (!rows.some((row) => row.some((value) => value.trim()))) return;
    snapshot(canvas, rows, extension === "csv" || extension === "xlsx");
  }
  const thumbnail = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.8));
  return thumbnail ? { thumbnail, pages } : undefined;
}
