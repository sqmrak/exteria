#ifndef EXTERIA_SCROLL_H
#define EXTERIA_SCROLL_H

#include "exteria_status.h"
#include <stdint.h>

/* keep the header stable through small reversals and the bounce at the top */
static inline int exteria_scroll_compact_web_header(int compact, double distance) {
    return distance >= (compact ? 12 : 56);
}

#define EXTERIA_REPLY_DEPTH 32
typedef struct {
    int32_t ids[EXTERIA_REPLY_DEPTH];
    unsigned count;
} exteria_reply_path;

void exteria_reply_push(exteria_reply_path *path, int32_t id);
int32_t exteria_reply_pop(exteria_reply_path *path);

/* how fast a list moves, from the offsets its scroll events report */
typedef struct exteria_scroll_state {
    /* points per second, positive while the offset grows */
    double velocity;
    double last_offset;
    double last_time;
    int sampled;
} exteria_scroll_state;

/* the span of a list that is worth preparing: rows that reach into it get their pictures ready */
typedef struct exteria_scroll_window {
    double min_y;
    double max_y;
} exteria_scroll_window;

static inline int exteria_scroll_show_to_end(unsigned replies, int has_newer, double distance, double height) {
    return replies || has_newer || (height > 0 && distance > height * 1.2);
}

/* the bottom inset includes the same message gap in both layouts */
static inline double exteria_scroll_readable_height(double height, double inset, double gap) {
    double cover = inset > gap ? inset - gap : 0;
    return height > cover ? height - cover : 0;
}

typedef enum {
    EXTERIA_PULL_NONE,
    EXTERIA_PULL_SEARCH,
    EXTERIA_PULL_ARCHIVE,
    EXTERIA_PULL_UPDATE_ARCHIVE
} exteria_chat_pull;

#define EXTERIA_ARCHIVE_DISTANCE 48

static inline double exteria_archive_progress(double pull) {
    if (!(pull > 8)) return 0;
    if (pull >= EXTERIA_ARCHIVE_DISTANCE) return 1;
    double t = (pull - 8) / (EXTERIA_ARCHIVE_DISTANCE - 8);
    return t * t * (3 - 2 * t);
}

/* a full pull must reach the archive even before the first search of the session */
static inline exteria_chat_pull exteria_chat_pull_action(double start, double end, int cancelled, int allow_archive) {
    if (cancelled) return EXTERIA_PULL_NONE;
    if (allow_archive && start <= 1 && end <= -EXTERIA_ARCHIVE_DISTANCE) return EXTERIA_PULL_ARCHIVE;
    return end <= -24 ? EXTERIA_PULL_SEARCH : EXTERIA_PULL_NONE;
}

typedef enum {
    EXTERIA_ARCHIVE_HIDDEN,
    EXTERIA_ARCHIVE_ARMED,
    EXTERIA_ARCHIVE_REVEALED
} exteria_archive_state;

/* only a second release reveals the row, no matter how far the first drag went */
static inline exteria_archive_state exteria_archive_after_drag(exteria_archive_state state, exteria_chat_pull action, double finger_y) {
    if (finger_y <= -16) return EXTERIA_ARCHIVE_HIDDEN;
    if (action != EXTERIA_PULL_ARCHIVE) return state;
    return state == EXTERIA_ARCHIVE_HIDDEN ? EXTERIA_ARCHIVE_ARMED : EXTERIA_ARCHIVE_REVEALED;
}

/* only user movement changes whether new messages follow the end; moving up stops following at once */
int exteria_scroll_tracks_bottom(int following, int user_scrolling, double previous_offset, double offset, double end);

/* keeps the same content beside the input after a height change, using the offset from before UIKit resized the list */
exteria_status exteria_scroll_resize(double offset, double old_height, double new_height,
                                     double min_offset, double max_offset, double *next);

/* a touch went down: the speed starts again from rest at this offset */
exteria_status exteria_scroll_begin(exteria_scroll_state *state, double offset, double now);

/* one scroll event; a gap longer than a quarter second or a jump of two screens is no movement the finger made */
exteria_status exteria_scroll_sample(exteria_scroll_state *state, double offset, double now, double viewport);

/* where the list will be in a moment: the end point the system promised when the finger lifted (has_target), else
   the speed carried for 0.18 s and held to three screens */
exteria_status exteria_scroll_predict(const exteria_scroll_state *state, double offset, double viewport, int has_target,
                                      double target, double min_offset, double max_offset, double *predicted);

/* whether the next page of older history should be asked for. distance is the room left between the top of the
   loaded rows and the highest point the view is about to show */
int exteria_scroll_wants_older(double distance, double velocity, double viewport);

/* the span to prepare around the view: more ahead of the direction of travel than behind it, and an even span when the
   list rests */
exteria_status exteria_scroll_prepare_window(double offset, double predicted, double velocity, double viewport,
                                             exteria_scroll_window *window);

/* one frame toward the current end, so new messages can move the target without restarting a scroll animation */
exteria_status exteria_scroll_follow(double offset, double target, double elapsed, double *next);

#endif
