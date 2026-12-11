import { strToU8, zipSync } from "fflate";
import { samplePdf } from "../../src/lib/components/ChatPdfViewer.preview.ts";

const office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
const packageRelationships = "http://schemas.openxmlformats.org/package/2006/relationships";
const officeXml = (main, kind, entries) => {
  const parts = {
    "[Content_Types].xml": `<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/${main}" ContentType="application/vnd.openxmlformats-officedocument.${kind}+xml"/></Types>`,
    "_rels/.rels": `<Relationships xmlns="${packageRelationships}"><Relationship Id="rId1" Type="${office}/officeDocument" Target="${main}"/></Relationships>`,
    ...entries,
  };
  return Buffer.from(zipSync(Object.fromEntries(Object.entries(parts).map(([name, data]) => [name, strToU8(data)]))));
};

export const documentFiles = [
  { name: "Workshop plan.pdf", mimeType: "application/pdf", buffer: Buffer.from(samplePdf()) },
  { name: "Workshop agenda.docx", mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    buffer: officeXml("word/document.xml", "wordprocessingml.document.main", {
      "word/document.xml": '<document xmlns="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><body><p><r><t>Workshop agenda</t></r></p><p><r><t>Starts at 10:00</t></r></p></body></document>',
    }) },
  { name: "Workshop supplies.xlsx", mimeType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    buffer: officeXml("xl/workbook.xml", "spreadsheetml.sheet.main", {
      "xl/workbook.xml": `<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="${office}"><sheets><sheet name="Supplies" sheetId="1" r:id="rId1"/></sheets></workbook>`,
      "xl/_rels/workbook.xml.rels": `<Relationships xmlns="${packageRelationships}"><Relationship Id="rId1" Type="${office}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>`,
      "xl/worksheets/sheet1.xml": '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Supplies</t></is></c><c r="B1"><v>24</v></c></row></sheetData></worksheet>',
    }) },
];

export const svgFile = { name: "Workshop sign.svg", mimeType: "image/svg+xml", buffer: Buffer.from(
  '<svg xmlns="http://www.w3.org/2000/svg" width="240" height="160" onload="unsupported">' +
  '<script>synthetic test marker</script><image href="https://invalid.example/svg-preview-marker.png" width="240" height="160"/>' +
  '<rect width="240" height="160" fill="#227abb"/><circle cx="120" cy="80" r="48" fill="#fff"/></svg>',
) };
