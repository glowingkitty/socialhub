// C interface of the shared SocialHub client core (crates/socialhub-apple-core).
// Every char* result is a JSON envelope {"ok":true,"result":...} or {"ok":false,"error":"..."}
// and must be released with sh_string_free. Use one SHCore from one thread at a time.
#ifndef SOCIALHUB_CORE_H
#define SOCIALHUB_CORE_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

typedef struct SHCore SHCore;

SHCore *sh_core_new(const char *api_url);
void sh_core_diagnostic_requests(void (*callback)(uint16_t endpoint, uint16_t status, uint64_t milliseconds));
// watchOS HTTPS adapter. Complete once before returning, while all buffers are valid.
typedef void (*SHNetworkComplete)(void *context, uint16_t status, bool json, const uint8_t *bytes, size_t count);
typedef void (*SHNetworkRequest)(const char *method, const char *url, const char *headers_json,
                                 const uint8_t *bytes, size_t count, void *context, SHNetworkComplete complete);
SHCore *sh_core_new_watch(const char *api_url, SHNetworkRequest request);
void sh_core_free(SHCore *core);
char *sh_core_restore(SHCore *core, const char *record_json, const char *master_b64);
char *sh_core_call(SHCore *core, const char *op, const char *args_json, const uint8_t *bytes, size_t len);
// QR codes from `qr_material`, without a core handle (any thread; envelope like sh_core_call).
char *sh_qr_codes(const char *material_json, double now_ms, size_t count);
// Original local media provenance, 0 unknown, 1 trusted C2PA, 2 IPTC self-declaration.
uint8_t sh_core_image_provenance(const uint8_t *bytes, size_t len);
uint8_t sh_core_video_provenance(const char *path);
char *sh_core_link_preview(const char *address);
char *sh_share_stage_file(const char *args_json);
char *sh_core_take_journal(SHCore *core);
char *sh_core_master(SHCore *core);
uint8_t *sh_core_contact_photo(SHCore *core, const char *id, size_t *len, char **error);
uint8_t *sh_core_chat_file(SHCore *core, const char *chat, const char *message, size_t *len, char **error);
/* An encrypted backup file of this device's chat history (docs/specs/chat-history.md). */
uint8_t *sh_core_chat_backup_file(SHCore *core, size_t *len, char **error);
uint8_t *sh_core_group_photo(SHCore *core, const char *chat, const char *size, size_t *len, char **error);
uint8_t *sh_core_chat_media(SHCore *core, const char *chat, const char *message, size_t index, const char *part, size_t *len, char **error);
uint8_t *sh_core_post_media(SHCore *core, const char *post, size_t index, const char *part, size_t *len, char **error);
uint8_t *sh_core_profile_image(SHCore *core, const char *person, const char *kind, const char *size, size_t *len, char **error);
uint8_t *sh_core_profile_background(SHCore *core, const char *person, const char *kind, const char *size, size_t *len, char **error);
// Profile verification: compare aligned faces (3x112x112 planar RGB floats each) with the pinned
// SFace model file; returns {"outcome":"match"|"no_match"|"inconsistent"} or {"error":"..."}.
uint8_t *sh_core_sticker_bytes(SHCore *core, const char *id, const char *part, size_t *len, char **error);
uint8_t *sh_core_draft_media(SHCore *core, const char *handle, const char *part, size_t *len, char **error);
uint8_t *sh_core_chat_sticker(SHCore *core, const char *chat, const char *message, const char *part, size_t *len, char **error);
uint8_t *sh_core_telegram_sticker_file(SHCore *core, const char *file_id, const char *ticket, size_t *len, char **error);
char *sh_face_compare(const char *model_path, const float *profile, size_t profile_len, const float *live, size_t live_len);
// Picture change: {"outcome":"same"|"different"|"unsure"} for two RGBA pictures (YuNet + SFace).
char *sh_face_compare_photos(const char *detector_path, const char *model_path, const uint8_t *old_rgba, size_t old_width, size_t old_height, const uint8_t *new_rgba, size_t new_width, size_t new_height);
// Voice pauses before sending: 16 kHz mono samples -> {"ok":true,"result":{"duration","shortened",
// "speech":[[s,e]...],"cuts":[[s,e]...]}} (seconds) or {"ok":false,"error":"..."}.
char *sh_voice_pause_cuts(const float *samples, size_t len);
// What Home shows (crates/socialhub-home): "plan", "visitor", "catch_up" or "hide", JSON in, envelope out.
char *sh_home(const char *op, const char *input_json);
void sh_string_free(char *value);
void sh_bytes_free(uint8_t *bytes, size_t len);

#endif
