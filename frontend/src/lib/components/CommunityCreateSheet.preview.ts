import type { ComponentProps } from "react";
import type CommunityCreateSheet from "./CommunityCreateSheet";

const props: ComponentProps<typeof CommunityCreateSheet> = {
  spaces: [{ id: "workshop", title: "Neighbourhood Workshop" }, { id: "studio", title: "Riverside Studio" }],
  onCreate: async () => ({ id: "makers", channelId: "general" }),
  onCreated: () => {},
  onClose: () => {},
};

export const variants = { fromSpace: { ...props, initialSpace: "workshop" } };
export default props;
