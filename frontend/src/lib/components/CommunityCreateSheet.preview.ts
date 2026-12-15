import type { ComponentProps } from "react";
import type CommunityCreateSheet from "./CommunityCreateSheet";

const props: ComponentProps<typeof CommunityCreateSheet> = {
  spaces: [{ id: "workshop", title: "Neighbourhood Workshop" }, { id: "studio", title: "Riverside Studio" }],
  onCreate: async () => ({ id: "makers", channelId: "general" }),
  onCreated: () => {},
  onClose: () => document.querySelector<HTMLDialogElement>("dialog.community-create-sheet")?.close(),
};

export const variants = {
  fromSpace: { ...props, initialSpace: "workshop" },
  long: { ...props, initialSpace: "workshop", spaces: [...props.spaces,
    ...Array.from({ length: 30 }, (_, index) => ({ id: `space-${index}`, title: `Repair Studio ${index + 1}` })),
  ] },
};
export default props;
