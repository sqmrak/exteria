#ifndef EXTERIA_CONTROL_TRACK_H
#define EXTERIA_CONTROL_TRACK_H

#include <math.h>

/* the handle center travels between the two end caps */
static inline double exteria_track_fraction(double x, double width, double inset) {
    double travel = width - 2 * inset;
    if (travel <= 0 || !isfinite(x)) return 0;
    return fmax(0, fmin(1, (x - inset) / travel));
}

/* preserve the grab point on the thumb, but let a tap elsewhere seek directly */
static inline double exteria_track_grab(double x, double center, double radius) {
    double delta = x - center;
    return fabs(delta) <= radius ? delta : 0;
}

/* the hue endpoints have the same color but sit at opposite ends of the track */
static inline float exteria_track_hue(float hue) {
    if (hue >= 0 && hue <= 360) return hue;
    return fmodf(fmodf(hue, 360) + 360, 360);
}

/* media positions and brush widths span less than one whole unit */
static inline double exteria_track_step(double minimum, double maximum) {
    double span = maximum - minimum;
    if (!isfinite(span) || span <= 0) return 0;
    return span / 20;
}

/* the pressed thumb grows towards the middle, keeping both end insets */
static inline double exteria_switch_thumb_left(double track, double thumb, double inset, double progress) {
    double travel = fmax(0, track - thumb - 2 * inset);
    return inset + fmin(1, fmax(0, progress)) * travel;
}

/* a tap toggles either way, a drag commits only on the far half */
static inline int exteria_switch_target(int on, double delta, double travel) {
    if (fabs(delta) < 4) return !on;
    if (travel <= 0 || !isfinite(delta)) return on;
    return on ? delta > -travel / 2 : delta >= travel / 2;
}

#endif
