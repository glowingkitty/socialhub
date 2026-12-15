// Bare previews of the removal request form: empty, and the confirmation after sending.
const act = (detail: string) => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
const submit = async (request: { reason: string }) => {
  act(`submit:${request.reason}`);
  await new Promise((resolve) => setTimeout(resolve, 300));
  return { id: '6f1c2d3e-0000-4000-8000-000000000001', status: 'received' };
};
export default { submit };
export const variants = {
  space: { submit, target: { kind: "space", id: "6f1c2d3e-0000-4000-8000-000000000001" } },
  received: { submit, receipt: { id: '6f1c2d3e-0000-4000-8000-000000000001', status: 'received' } },
  failing: { submit: async () => { throw new Error('429: notice_rate_limited'); } },
};
