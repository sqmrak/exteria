#ifndef EXTERIA_PROFILE_LAYOUT_H
#define EXTERIA_PROFILE_LAYOUT_H

#include <math.h>
#include <stddef.h>

#define EXTERIA_PROFILE_AVATAR 120.0
#define EXTERIA_PROFILE_CIRCLE 54.0
#define EXTERIA_PROFILE_ACTION_HEIGHT 73.0

typedef struct exteria_profile_buttons {
    double left;
    double pitch;
    double column;
} exteria_profile_buttons;

/* the labels may extend beyond the circles but adjacent tap targets must never overlap */
static inline exteria_profile_buttons exteria_profile_button_row(double width, size_t count) {
    exteria_profile_buttons row = {0, 0, 0};
    double n = (double)count;
    if (!isfinite(width) || !count || width < EXTERIA_PROFILE_CIRCLE * n) return row;
    double gap = count <= 3 ? 42 : (count == 4 ? 30 : 21);
    if (count > 1) gap = fmin(gap, (width - n * EXTERIA_PROFILE_CIRCLE) / (n - 1));
    row.pitch = EXTERIA_PROFILE_CIRCLE + gap;
    row.column = fmin(width, fmin(74, row.pitch));
    row.left = (width - (n - 1) * row.pitch - row.column) / 2;
    return row;
}

#endif
