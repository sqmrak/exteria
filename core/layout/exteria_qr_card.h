#ifndef EXTERIA_QR_CARD_H
#define EXTERIA_QR_CARD_H

#include <math.h>

typedef struct {
    double width, height, code, inset;
} exteria_qr_card;

/* keep the code at least 120 points wide and let short windows scroll */
static inline exteria_qr_card exteria_qr_card_fit(double width, double height) {
    double scale = fmin(1, fmin((width - 32) / 300, (height - 20) / 319));
    double inset = floor(50 * fmax(0.6, scale));
    exteria_qr_card card = {6 * inset, floor(319 * inset / 50), 4 * inset, inset};
    return card;
}

#endif
