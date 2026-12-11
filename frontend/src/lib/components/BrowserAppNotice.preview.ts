import type { BrowserAppNoticeProps } from "./BrowserAppNotice";

const update: BrowserAppNoticeProps = { kind: "update", onAction() {}, onDismiss() {} };
export default update;
export const variants = { install: { ...update, kind: "install" } satisfies BrowserAppNoticeProps };
