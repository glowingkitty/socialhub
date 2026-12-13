import type { ComponentProps } from "react";
import type CommunityReviewSettings from "./CommunityReviewSettings";

const props: ComponentProps<typeof CommunityReviewSettings> = {
  policy: { tier: "on_device_only", scope: null, rules: "", version: 0, acknowledged: false, cloud_available: true },
  onSave: () => {},
};

export const variants = {
  off: { ...props, policy: { ...props.policy, tier: "off" } },
  cloud: { ...props, policy: { ...props.policy, tier: "cloud_review", scope: "images", rules: "Keep images related to the workshop.", version: 1 } },
};
export default props;
