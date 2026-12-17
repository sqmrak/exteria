#ifndef EXTERIA_FEED_H
#define EXTERIA_FEED_H

#include "exteria_tl.h"

typedef struct {
    int64_t channel;
    int32_t date, id;
} exteria_feed_position;

typedef struct {
    const exteria_tl_value *message;
    exteria_feed_position position;
    int64_t album;
} exteria_feed_post;

typedef struct {
    const exteria_tl_value *users, *chats;
    exteria_feed_post posts[100];
    unsigned count;
    exteria_feed_position next;
} exteria_feed_page;

#define EXTERIA_FEED_JPEG_MAX 4720

size_t exteria_feed_thumbnail(const exteria_tl_value *source, uint8_t *jpeg, size_t capacity);
int exteria_feed_can_continue(int recommended, size_t added, exteria_feed_position previous, exteria_feed_position next);
exteria_status exteria_feed_request(exteria_arena *a, int recommended, int refresh, exteria_feed_position offset, exteria_tl_value **out);
exteria_status exteria_feed_read(const exteria_tl_value *answer, int recommended, exteria_feed_page *page);

#endif
