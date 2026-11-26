import "./DummyLabel.css";

export default function DummyLabel({ overlay = false }: { overlay?: boolean }) {
  return <span className={overlay ? "dummy-label dummy-label-overlay" : "dummy-label"}>Dummy</span>;
}
