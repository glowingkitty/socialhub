// Original, synthetic two-page attachment for component previews and browser checks.
export function samplePdf(): string {
  const page = (stream: number) => `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 360 480]
    /Resources << /Font << /F1 7 0 R >> >> /Contents ${stream} 0 R >>`;
  const content = (heading: string, subtitle: string) => {
    const commands = `0.93 0.96 1 rg 0 320 360 160 re f
0.08 0.19 0.34 rg BT /F1 27 Tf 32 403 Td (${heading}) Tj /F1 12 Tf 0 -29 Td (${subtitle}) Tj ET
0.15 0.38 0.7 rg 32 280 296 5 re f
0.15 0.25 0.4 rg BT /F1 14 Tf 32 243 Td (10:00   Welcome to the workshop) Tj 0 -34 Td (10:30   Small group activities) Tj 0 -34 Td (12:00   Lunch on the terrace) Tj 0 -34 Td (13:00   Share what each group made) Tj 0 -34 Td (14:30   Clean up the workshop together) Tj ET
`;
    return `<< /Length ${commands.length} >>\nstream\n${commands}endstream`;
  };
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] >>",
    page(5), page(6), content("Workshop plan", "Saturday  |  Community centre"),
    content("Workshop notes", "Sunday  |  Community centre"),
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
  ];
  let pdf = "%PDF-1.4\n";
  const offsets = objects.map((object, index) => {
    const offset = pdf.length;
    pdf += `${index + 1} 0 obj\n${object}\nendobj\n`;
    return offset.toString().padStart(10, "0") + " 00000 n \n";
  });
  return pdf + `xref\n0 8\n0000000000 65535 f \n${offsets.join("")}trailer\n<< /Size 8 /Root 1 0 R >>\nstartxref\n${pdf.length}\n%%EOF\n`;
}

export default { name: "Workshop plan.pdf", url: `data:application/pdf;base64,${btoa(samplePdf())}` };
export const variants = { invalid: { name: "Damaged.pdf", url: "data:application/pdf,invalid" } };
