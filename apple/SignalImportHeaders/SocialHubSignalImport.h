#ifndef SOCIALHUB_SIGNAL_IMPORT_H
#define SOCIALHUB_SIGNAL_IMPORT_H
#include <stddef.h>
#include <stdint.h>

typedef struct SignalSession SignalSession;
SignalSession *signal_new(void);
SignalSession *telegram_new(void);
SignalSession *contact_import_new(uint8_t telegram, uint16_t country_code);
size_t signal_chunk_size(void);
uint8_t *signal_chunk(SignalSession *);
int32_t signal_push(SignalSession *, size_t);
int32_t signal_finish(SignalSession *);
const uint8_t *signal_result(const SignalSession *);
size_t signal_result_size(const SignalSession *);
void signal_free(SignalSession *);
#endif
