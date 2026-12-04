const record = (text: string) => {
  (window as unknown as { __sentRequest?: string }).__sentRequest = text;
  return Promise.resolve();
};
export default { name: 'Jonas', onSend: record, onClose: () => undefined };
export const variants = {
  failing: { name: 'Jonas', onSend: () => Promise.reject(new Error('403: message_requests_off')), onClose: () => undefined },
};
