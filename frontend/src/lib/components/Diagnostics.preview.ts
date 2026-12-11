import type { ComponentProps } from "react";
import type ReportProblem from "./Diagnostics";

export default {
  send: async (report) => report.id,
} satisfies ComponentProps<typeof ReportProblem>;
