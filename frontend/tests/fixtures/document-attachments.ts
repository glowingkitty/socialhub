import { strToU8, zipSync } from "fflate";
import { samplePdf } from "../../src/lib/components/ChatPdfViewer.preview";

const officeXml = (path: string, value: string) => Buffer.from(zipSync({ [path]: strToU8(value) }));

export const documentFiles = [
  { name: "Workshop plan.pdf", mimeType: "application/pdf", buffer: Buffer.from(samplePdf()) },
  { name: "Workshop agenda.docx", mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    buffer: officeXml("word/document.xml", '<document xmlns="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><body><p><r><t>Workshop agenda</t></r></p><p><r><t>Starts at 10:00</t></r></p></body></document>') },
  { name: "Workshop supplies.xlsx", mimeType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    buffer: officeXml("xl/worksheets/sheet1.xml", '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Supplies</t></is></c><c r="B1"><v>24</v></c></row></sheetData></worksheet>') },
];

export const svgFile = { name: "Workshop sign.svg", mimeType: "image/svg+xml", buffer: Buffer.from(
  '<svg xmlns="http://www.w3.org/2000/svg" width="240" height="160" onload="unsupported">' +
  '<script>synthetic test marker</script><image href="https://invalid.example/svg-preview-marker.png" width="240" height="160"/>' +
  '<rect width="240" height="160" fill="#227abb"/><circle cx="120" cy="80" r="48" fill="#fff"/></svg>',
) };
