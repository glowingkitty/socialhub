import { LogIn, Recover } from "../backend/AccountGate";

export default function AccountLoginPreview({ recover }: { recover: boolean }) {
  return (
    <dialog className="ag-card ag-guest-dialog" open>
      <h2>{recover ? "Recover your account" : "Log in"}</h2>
      {recover ? <Recover initialEmail="ari@example.org" onBack={() => {}} /> : <LogIn />}
    </dialog>
  );
}
