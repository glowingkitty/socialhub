const onChange = (value: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `name:${value}` }));

export default { value: "Christopher", onChange };
export const variants = {
  empty: { value: "" },
  error: { value: "", error: "Add the name you introduce yourself with." },
};
