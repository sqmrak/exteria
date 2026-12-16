#ifndef EXTERIA_TAB_WIDTH_H
#define EXTERIA_TAB_WIDTH_H

#include <math.h>
#include <stddef.h>

/* reserve the natural width of long names before sharing the rest between shorter tabs */
static inline double exteria_tab_common_width(const double *widths, size_t count, double available) {
    if (!widths || !count || !isfinite(available) || available <= 0) return 0;
    double share = available / (double)count;
    size_t reserved = 0;
    while (reserved < count) {
        size_t wide = 0;
        double room = available;
        for (size_t i = 0; i < count; ++i) {
            if (!isfinite(widths[i]) || widths[i] <= 0) return 0;
            if (widths[i] > share) {
                room -= widths[i];
                ++wide;
            }
        }
        if (room <= 0 || wide == count) return 0;
        if (wide == reserved) return share;
        reserved = wide;
        share = room / (double)(count - wide);
    }
    return 0;
}

#endif
