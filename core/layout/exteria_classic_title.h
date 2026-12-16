#ifndef EXTERIA_CLASSIC_TITLE_H
#define EXTERIA_CLASSIC_TITLE_H

#include <math.h>

/* the avatar and menu take 96 points on the right, the back plate takes 52 on the left */
static inline double exteria_classic_title_width(double bar, int back, double badge) {
    double left = back ? 52 : 0;
    if (back && badge > 0) left += 8 + badge;
    return fmax(0, fmin(420, floor(bar - left - 96 - 12)));
}

static inline double exteria_classic_title_font(double normal, double measured, double width) {
    if (measured <= width || measured <= 0) return normal;
    return fmax(13, floor(normal * width / measured * 2) / 2);
}

#endif
