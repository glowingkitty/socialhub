/**
 * A one-page PDF with the recovery key (docs/specs/login.md, "Download PDF"). Built by hand
 * (standard Helvetica, no dependency, nothing leaves the browser). Apple renders the same text
 * with PDFKit (`RecoveryKeyPDF`).
 */
export const RECOVERY_PDF_LINES = (key: string, email: string, product: string, date: string) => [
  { size: 20, text: `${product} recovery key` },
  { size: 11, text: `Account: ${email}` },
  { size: 11, text: `Created: ${date}` },
  { size: 16, text: key },
  { size: 11, text: "With this key and your email address you can get back into your account if you" },
  { size: 11, text: "forget your password or lose your devices. Keep it somewhere safe and offline." },
  { size: 11, text: "Anyone who has it and can read your email can unlock your account." },
];

const escape = (text: string) => text.replace(/[\\()]/g, (c) => `\\${c}`).replace(/[^\x20-\x7e]/g, "?");

export function recoveryKeyPdf(key: string, email: string, product = "SocialHub", now = new Date()): Blob {
  const date = now.toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric" });
  let y = 780;
  const content = RECOVERY_PDF_LINES(key, email, product, date).map(({ size, text }) => {
    y -= size === 16 ? 44 : size === 20 ? 0 : 22;
    const line = `BT /F1 ${size} Tf 56 ${y} Td (${escape(text)}) Tj ET`;
    if (size === 16) y -= 18;
    return line;
  }).join("\n");
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    `<< /Length ${content.length} >>\nstream\n${content}\nendstream`,
  ];
  let pdf = "%PDF-1.4\n";
  const offsets: number[] = [];
  objects.forEach((body, i) => {
    offsets.push(pdf.length);
    pdf += `${i + 1} 0 obj\n${body}\nendobj\n`;
  });
  const xref = pdf.length;
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  pdf += offsets.map((o) => `${String(o).padStart(10, "0")} 00000 n \n`).join("");
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return new Blob([pdf], { type: "application/pdf" });
}

/** The last 4 characters of a recovery key, for the "type them to confirm" step. */
export function lastFour(key: string): string {
  return key.replace(/[^0-9A-Za-z]/g, "").slice(-4).toUpperCase();
}
