import type { DiagnosticReport } from "#lib/components/Diagnostics";
import { REAL_BACKEND } from "#lib/backend/mode";

export async function sendDiagnosticReport(report: DiagnosticReport): Promise<string> {
  if (!REAL_BACKEND) throw new Error("diagnostics_unavailable");
  const { core } = await import("#lib/backend/real");
  const receipt = await core<{ id: string }>("diagnostic_report", report);
  if (receipt.id !== report.id) throw new Error("diagnostics_receipt_invalid");
  return receipt.id;
}
