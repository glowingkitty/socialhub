const onRetry = () => window.dispatchEvent(new CustomEvent('preview-retry'));
export default { state: 'sending' as const };
export const variants = {
  sent: { state: 'sent' as const },
  failed: { state: 'failed' as const, reason: 'No connection.', onRetry },
  delivered: { state: 'sent' as const, label: 'Delivered' },
  readBy: { state: 'sent' as const, label: 'Read by 2 of 4' },
  read: { state: 'sent' as const, label: 'Read' },
};
