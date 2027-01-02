const fire = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

/** A drawn stand-in for a chosen picture: no photo of anyone. */
async function drawn() {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 240;
  const g = canvas.getContext("2d")!;
  g.fillStyle = "#3f7f86"; g.fillRect(0, 0, 240, 240);
  g.fillStyle = "#f2c9a5"; g.beginPath(); g.arc(120, 105, 52, 0, 7); g.fill();
  g.fillStyle = "#e8825c"; g.beginPath(); g.arc(120, 250, 86, 0, 7); g.fill();
  return { picture: await new Promise<Blob>((resolve) => canvas.toBlob((blob) => resolve(blob!), "image/jpeg")) };
}

export default {
  action: "Send to Lena", actionIcon: "send", prepare: drawn,
  onSubmit: ({ name, picture }: { name: string; picture: Blob | null }) => fire(`submit:${name}:${picture ? "picture" : "none"}`),
  onLockdown: () => fire("lockdown"), onClose: () => fire("close"),
};
export const variants = {
  lockdown: { lockdown: true },
  busy: { busy: true, initialName: "Robin" },
  failed: { initialName: "Robin", error: "That didn’t work. Try again." },
  refused: { prepare: async () => ({ reason: "no_face" }) },
  event: { action: "Join event", actionIcon: "calendar-check" },
};
