/** To the payment page for Plus by the month, for somebody who has an account. */
import { backend } from "./backend";
import { leaveForPayment } from "./plus-signup";

export async function payForPlus() {
  const { url } = await backend().billing!.checkout("plus", "month");
  leaveForPayment();
  window.location.assign(url);
}
