import type { ComponentProps } from "react";

type Props = Omit<ComponentProps<"button">, "onClick"> & {
  onOpen: () => void;
  pinchEnabled?: boolean;
};

export default function MediaThumbnail({ onOpen, pinchEnabled = true, ...props }: Props) {
  return <button type="button" {...props} data-pinch-open={pinchEnabled || undefined} onClick={onOpen} />;
}
