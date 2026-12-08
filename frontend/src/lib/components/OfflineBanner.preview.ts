import type { OfflineBannerProps } from "./OfflineBanner";

const props: OfflineBannerProps = { text: "You’re offline · showing messages as of 02:31" };
export default props;
export const variants = {
  feed: { text: "You’re offline · this may be out of date" },
};
