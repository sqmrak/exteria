#ifndef EXTERIA_CONTROL_TRACK_H
#define EXTERIA_CONTROL_TRACK_H

#include <math.h>

/* the handle center travels between the two end caps */
static inline double exteria_track_fraction(double x, double width, double inset) {
    double travel = width - 2 * inset;
    if (travel <= 0 || !isfinite(x)) return 0;
    return fmax(0, fmin(1, (x - inset) / travel));
}

/* media positions and brush widths span less than one whole unit */
static inline double exteria_track_step(double minimum, double maximum) {
    double span = maximum - minimum;
    if (!isfinite(span) || span <= 0) return 0;
    return span / 20;
}

/* a tap toggles either way, a drag commits only on the far half */
static inline int exteria_switch_target(int on, double delta, double travel) {
    if (fabs(delta) < 4) return !on;
    if (travel <= 0 || !isfinite(delta)) return on;
    return on ? delta > -travel / 2 : delta >= travel / 2;
}

#endif
