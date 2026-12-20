import type { ComponentProps } from "react";
import type PhotoQuestionSheet from "./PhotoQuestionSheet";

type Props = ComponentProps<typeof PhotoQuestionSheet>;
// A generated stand-in for the person's photo (initials on a gradient; no real picture).
const photo = `data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7c5cff"/><stop offset="1" stop-color="#ff8a5c"/></linearGradient></defs><rect width="120" height="120" fill="url(#g)"/><text x="60" y="74" font-size="44" text-anchor="middle" fill="#fff" font-family="sans-serif">A</text></svg>')}`;
const props: Props = {
  name: "Alex",
  question: "Just a routine check, nothing's wrong. You met Alex at Café Linde last week. Does this photo look like them?",
  explainer: "This is a routine, random check. It doesn't mean anyone was reported or that anything is wrong with Alex. To keep SocialHub a place for real people, without sending anyone's photos to outside services, we ask people who've met each other in person instead.",
  photo,
  onAnswer: async () => {},
  onClose: () => {},
};
export default props;
export const variants: Record<string, Props> = {
  failing: { ...props, onAnswer: async () => { throw new Error("offline"); } },
};
