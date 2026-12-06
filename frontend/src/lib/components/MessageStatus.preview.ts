const onRetry = () => window.dispatchEvent(new CustomEvent('preview-retry'));
export default { state: 'sending' as const };
export const variants = {
  sent: { state: 'sent' as const },
  failed: { state: 'failed' as const, reason: 'No connection.', onRetry },
};
