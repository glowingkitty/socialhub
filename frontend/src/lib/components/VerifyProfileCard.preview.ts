import type { VerifyProfileCardProps } from "./VerifyProfileCard";

const props: VerifyProfileCardProps = { onVerify: () => {}, onHide: () => {} };
export default props;
export const variants: Record<string, VerifyProfileCardProps> = {
  expired: { ...props, expired: true },
  replaced: { ...props, replaced: true, canRestore: true, onRestore: () => {} },
  "replaced-no-previous": { ...props, replaced: true, canRestore: false },
};
