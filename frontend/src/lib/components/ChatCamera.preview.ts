import type { ComponentProps } from "react";
import type ChatCamera from "./ChatCamera";

export default {
  onClose: () => {},
  onCapture: () => {},
  message: { stream: null, maxSeconds: 60 },
} satisfies ComponentProps<typeof ChatCamera>;
