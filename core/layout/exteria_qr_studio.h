#ifndef EXTERIA_QR_STUDIO_H
#define EXTERIA_QR_STUDIO_H

#include <math.h>
#include <stddef.h>
#include <string.h>

static inline double exteria_qr_sheet_height(double screen, double room) {
    return fmin(fmax(0, room - 80), fmax(112, round(screen * 342 / 874)));
}

/* the profile scanner never forwards a login token or an arbitrary url to the link router */
static inline int exteria_qr_profile_link(const char *text, size_t length) {
    const char prefix[] = "https://t.me/";
    size_t start = sizeof(prefix) - 1;
    if (!text || length <= start || length > start + 32 || memcmp(text, prefix, start)) return 0;
    for (size_t i = start; i < length; ++i) {
        char c = text[i];
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) continue;
        if (i == start || (c != '_' && (c < '0' || c > '9'))) return 0;
    }
    return 1;
}

#endif
