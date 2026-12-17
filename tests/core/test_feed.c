#include "test_util.h"
#include "exteria_feed.h"
#include "exteria_dialogs.h"
#include "exteria_tl_ids.h"

static exteria_arena arena;

static exteria_tl_value *obj(const char *name) {
    exteria_tl_value *v = exteria_tl_new_obj(&arena, name);
    CHECK(v != NULL);
    return v;
}

static void set_i32(exteria_tl_value *v, const char *f, int32_t x) { CHECK_EQ_INT(exteria_tl_set_i32(&arena, v, f, x), EXTERIA_OK); }
static void set_i64(exteria_tl_value *v, const char *f, int64_t x) { CHECK_EQ_INT(exteria_tl_set_i64(&arena, v, f, x), EXTERIA_OK); }
static void set(exteria_tl_value *v, const char *f, exteria_tl_value *x) { CHECK_EQ_INT(exteria_tl_set(v, f, x), EXTERIA_OK); }

static exteria_tl_value *vec_of(exteria_tl_value **items, uint32_t n) {
    exteria_tl_value *v = exteria_tl_new_vec(&arena, n);
    CHECK(v != NULL);
    for (uint32_t i = 0; i < n; ++i) CHECK_EQ_INT(exteria_tl_vec_set(v, i, items[i]), EXTERIA_OK);
    return v;
}

static void test_thumbnails(void) {
    uint8_t jpeg[EXTERIA_FEED_JPEG_MAX];
    uint8_t scan[] = {1, 8, 12, 0x28, 0xa2, 0x8a, 0};
    exteria_tl_value *chat = obj("channel"), *avatar = obj("chatPhoto"), *size = obj("photoStrippedSize");
    exteria_tl_value *media = obj("messageMediaPhoto"), *photo = obj("photo");
    exteria_tl_value *chats = vec_of(&chat, 1);
    set_i64(chat, "id", 123);
    set(chat, "photo", avatar);
    CHECK(exteria_dialog_chat_photo(chats, 123) == avatar);
    CHECK(!exteria_dialog_chat_photo(chats, 124));
    CHECK(!exteria_feed_thumbnail(avatar, jpeg, sizeof(jpeg)));
    CHECK(exteria_tl_set_bytes(&arena, avatar, "stripped_thumb", scan, sizeof(scan)) == EXTERIA_OK);
    size_t n = exteria_feed_thumbnail(avatar, jpeg, sizeof(jpeg));
    CHECK(n == 629);
    CHECK(jpeg[0] == 0xff && jpeg[1] == 0xd8 && jpeg[164] == 8 && jpeg[166] == 12);
    CHECK(jpeg[n - 2] == 0xff && jpeg[n - 1] == 0xd9);
    CHECK(!exteria_feed_thumbnail(avatar, jpeg, n - 1));
    set(media, "photo", photo);
    set(photo, "sizes", vec_of(&size, 1));
    CHECK(exteria_tl_set_bytes(&arena, size, "bytes", scan, sizeof(scan)) == EXTERIA_OK);
    CHECK(exteria_feed_thumbnail(media, jpeg, n) == n);
    media = obj("messageMediaDocument");
    exteria_tl_value *document = obj("document");
    set(media, "document", document);
    set(document, "thumbs", vec_of(&size, 1));
    CHECK(exteria_feed_thumbnail(media, jpeg, n) == n);
    for (size_t i = 0; i < 4; ++i) {
        CHECK(exteria_tl_set_bytes(&arena, size, "bytes", scan, i) == EXTERIA_OK);
        CHECK(!exteria_feed_thumbnail(media, jpeg, sizeof(jpeg)));
    }
    scan[0] = 2;
    CHECK(exteria_tl_set_bytes(&arena, size, "bytes", scan, sizeof(scan)) == EXTERIA_OK);
    CHECK(!exteria_feed_thumbnail(media, jpeg, sizeof(jpeg)));
    scan[0] = 1;
    scan[3] = 0xff;
    CHECK(exteria_tl_set_bytes(&arena, size, "bytes", scan, sizeof(scan)) == EXTERIA_OK);
    CHECK(!exteria_feed_thumbnail(media, jpeg, sizeof(jpeg)));
}

int main(void) {
    exteria_arena_init(&arena, 1u << 20);
    exteria_tl_value *req, *feed = obj("feed.forYouFeed"), *group = obj("feedItemMessageGroup");
    exteria_tl_value *msg = obj("message"), *peer = obj("peerChannel"), *empty = vec_of(NULL, 0);
    exteria_feed_position offset = {123, 456, 7};
    exteria_feed_page page;
    test_thumbnails();
    CHECK(exteria_feed_can_continue(1, 1, offset, offset));
    CHECK(!exteria_feed_can_continue(1, 0, offset, offset));
    CHECK(!exteria_feed_can_continue(0, 1, offset, offset));
    CHECK(!exteria_feed_can_continue(0, 1, offset, (exteria_feed_position){0}));
    CHECK(exteria_feed_can_continue(0, 1, offset, (exteria_feed_position){123, 456, 6}));
    CHECK(exteria_feed_request(&arena, 0, 0, offset, &req) == EXTERIA_OK);
    CHECK(exteria_tl_is(exteria_tl_get(req, "offset_position"), EXTERIA_TL_ID_feedPosition));
    offset.date = 0;
    CHECK(exteria_feed_request(&arena, 0, 0, offset, &req) == EXTERIA_E_ARG);
    CHECK(exteria_feed_request(&arena, 1, 1, (exteria_feed_position){0}, &req) == EXTERIA_OK);
    CHECK(exteria_tl_get(req, "refresh") != NULL);
    set(feed, "users", empty);
    set(feed, "chats", empty);
    set(feed, "items", vec_of(&group, 1));
    set(group, "messages", empty);
    CHECK(exteria_feed_read(feed, 1, &page) == EXTERIA_E_MALFORMED);
    set_i64(peer, "channel_id", 123);
    set(msg, "peer_id", peer);
    set_i32(msg, "date", 456);
    set_i32(msg, "id", 7);
    set(group, "messages", vec_of(&msg, 1));
    CHECK(exteria_feed_read(feed, 1, &page) == EXTERIA_OK);
    CHECK(page.count == 1 && page.posts[0].message == msg);
    feed = obj("feed.feedMessages");
    set(feed, "users", empty);
    set(feed, "chats", empty);
    set(feed, "messages", vec_of((exteria_tl_value *[]){msg, msg}, 2));
    CHECK(exteria_feed_read(feed, 0, &page) == EXTERIA_OK);
    CHECK(page.count == 1 && page.next.id == 7 && page.next.channel == 123);
    exteria_tl_value *last = obj("message");
    set(last, "peer_id", peer);
    set_i32(last, "date", 455);
    set_i32(last, "id", 6);
    set_i64(last, "grouped_id", 9);
    set_i64(msg, "grouped_id", 9);
    set(feed, "messages", vec_of((exteria_tl_value *[]){msg, last}, 2));
    CHECK(exteria_feed_read(feed, 0, &page) == EXTERIA_OK);
    CHECK(page.count == 1 && page.next.id == 6);
    set(feed, "messages", exteria_tl_new_vec(&arena, 101));
    CHECK(exteria_feed_read(feed, 0, &page) == EXTERIA_E_LIMIT);
    exteria_arena_free(&arena);
    return g_failures != 0;
}
