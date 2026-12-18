#include "exteria_dexnative_module.h"
#include "exteria_flac.h"
#include "exteria_pyhost.h"
#include "exteria_video_sticker_core.h"
#include "exteria_vp8.h"

exteria_status exteria_pyhost_init(const exteria_pyhost_config *cfg) {
    (void)cfg;
    return EXTERIA_E_UNSUPPORTED;
}

exteria_status exteria_pyhost_call(const char *module, const char *func, const char *json_args, uint32_t timeout_ms,
                                   char *out, size_t cap, size_t *out_len) {
    (void)module;
    (void)func;
    (void)json_args;
    (void)timeout_ms;
    if (out && cap) out[0] = '\0';
    if (out_len) *out_len = 0;
    return EXTERIA_E_UNSUPPORTED;
}

const char *exteria_pyhost_error(void) {
    return "Python plugins are unavailable in this build.";
}

void exteria_pyhost_shutdown(void) {
}

void *exteria_dexnative_module_init(void) {
    return NULL;
}

exteria_status exteria_flac_to_wav(const char *input, const char *output, int (*cancelled)(void *), void *context) {
    (void)input;
    (void)output;
    (void)cancelled;
    (void)context;
    return EXTERIA_E_UNSUPPORTED;
}

int exteria_video_sticker_decode(const void *data, size_t length, int max_side, double target_fps,
                                 exteria_video_sticker_frame callback, void *context, double *duration) {
    (void)data;
    (void)length;
    (void)max_side;
    (void)target_fps;
    (void)callback;
    (void)context;
    if (duration) *duration = 0;
    return 0;
}

exteria_status exteria_vp8_encoder_open(exteria_vp8_encoder **out, int width, int height, int fps, int bitrate_kbps) {
    (void)width;
    (void)height;
    (void)fps;
    (void)bitrate_kbps;
    if (out) *out = NULL;
    return EXTERIA_E_UNSUPPORTED;
}

exteria_status exteria_vp8_encoder_encode(exteria_vp8_encoder *enc, const exteria_i420 *image, int64_t pts, int force_key,
                                          uint8_t *out, size_t capacity, size_t *length, int *key_frame) {
    (void)enc;
    (void)image;
    (void)pts;
    (void)force_key;
    (void)out;
    (void)capacity;
    if (length) *length = 0;
    if (key_frame) *key_frame = 0;
    return EXTERIA_E_UNSUPPORTED;
}

exteria_status exteria_vp8_encoder_set_bitrate(exteria_vp8_encoder *enc, int bitrate_kbps) {
    (void)enc;
    (void)bitrate_kbps;
    return EXTERIA_E_UNSUPPORTED;
}

void exteria_vp8_encoder_close(exteria_vp8_encoder *enc) {
    (void)enc;
}

exteria_status exteria_vp8_decoder_open(exteria_vp8_decoder **out, size_t max_pixels) {
    (void)max_pixels;
    if (out) *out = NULL;
    return EXTERIA_E_UNSUPPORTED;
}

exteria_status exteria_vp8_decoder_decode(exteria_vp8_decoder *dec, const uint8_t *data, size_t length,
                                          exteria_i420 *image) {
    (void)dec;
    (void)data;
    (void)length;
    if (image) *image = (exteria_i420){0};
    return EXTERIA_E_UNSUPPORTED;
}

void exteria_vp8_decoder_close(exteria_vp8_decoder *dec) {
    (void)dec;
}
