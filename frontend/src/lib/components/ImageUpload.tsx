import { forwardRef, type ReactNode } from "react";
import "./ImageUpload.css";
import { PROFILE_PHOTO_ACCEPT } from "#lib/demo-post-media";

export function UploadIcon() {
  return <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor"
    strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    <path d="M12 16V3m-5 5 5-5 5 5M4 16v5h16v-5" />
  </svg>;
}

export const ImageFileInput = forwardRef<HTMLInputElement, {
  label: string;
  disabled?: boolean;
  hidden?: boolean;
  onChoose: (file: File) => void;
}>(function ImageFileInput({ label, disabled, hidden, onChoose }, ref) {
  return <input ref={ref} type="file" accept={PROFILE_PHOTO_ACCEPT} className="sr-only" aria-label={label}
    hidden={hidden} disabled={disabled} onChange={(event) => {
      const file = event.currentTarget.files?.[0];
      event.currentTarget.value = "";
      if (file) onChoose(file);
    }} />;
});

export default function ImageUpload({ label, children, className = "button outline", disabled, onChoose, component }: {
  label: string;
  children?: ReactNode;
  component?: string;
  className?: string;
  disabled?: boolean;
  onChoose: (file: File) => void;
}) {
  return <label className={`image-upload ${className}`} data-component={component}>
    <UploadIcon />
    {children ? <span aria-hidden="true">{children}</span> : null}
    <ImageFileInput label={label} disabled={disabled} onChoose={onChoose} />
  </label>;
}
