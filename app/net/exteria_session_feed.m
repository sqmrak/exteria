#import "exteria_session_feed.h"
#import "exteria_session_internal.h"
#import "exteria_rpc.h"
#import "exteria_dialog.h"
#import "exteria_image_decoder.h"

static UIImage *ExteriaNewsThumbnail(const exteria_tl_value *source) {
    uint8_t jpeg[EXTERIA_FEED_JPEG_MAX];
    size_t length = exteria_feed_thumbnail(source, jpeg, sizeof(jpeg));
    if (!length) return nil;
    return ExteriaDecodeImage([NSData dataWithBytes:jpeg length:length], 40);
}

@implementation ExteriaNewsPost
@synthesize dialog = _dialog, message = _message, album = _album;

- (void)dealloc {
    [_avatarThumbnail release];
    [_mediaThumbnail release];
    [_dialog release];
    [_message release];
    [super dealloc];
}
@end

@implementation ExteriaSession (Feed)
- (void)loadNewsRecommended:(BOOL)recommended refresh:(BOOL)refresh offset:(exteria_feed_position)offset
                 completion:(void (^)(NSArray *, exteria_feed_position, NSString *))completion {
    void (^done)(NSArray *, exteria_feed_position, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_feed_request(arena, recommended, refresh, offset, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        exteria_feed_page page = {0};
        NSMutableArray *posts = [NSMutableArray array];
        NSString *error = nil;
        if (result->status != EXTERIA_OK) {
            error = ExteriaRpcErrorName(result);
            [self noteRpcError:error];
        } else if (exteria_feed_read(result->value, recommended, &page) != EXTERIA_OK) {
            error = @"FEED_INVALID";
        } else if (page.count) {
            exteria_dialog_row *peer = malloc(sizeof(*peer));
            exteria_message_row *row = malloc(sizeof(*row));
            if (!peer || !row) error = @"OUT_OF_MEMORY";
            for (unsigned i = 0; !error && i < page.count; i++) {
                const exteria_feed_post *item = &page.posts[i];
                memset(peer, 0, sizeof(*peer));
                peer->peer_kind = 3;
                peer->peer_id = item->position.channel;
                exteria_dialog_peer_read(peer, page.users, page.chats, 0);
                if (!peer->peer_hash || exteria_message_read(item->message, row) != EXTERIA_OK) continue;
                ExteriaNewsPost *post = [[[ExteriaNewsPost alloc] init] autorelease];
                post.dialog = [[[ExteriaDialog alloc] initWithRow:peer] autorelease];
                post.message = [ExteriaMessage messageWithRow:row];
                post.album = item->album;
                post.avatarThumbnail = ExteriaNewsThumbnail(exteria_dialog_chat_photo(page.chats, peer->peer_id));
                post.mediaThumbnail = ExteriaNewsThumbnail(exteria_tl_get(item->message, "media"));
                if (post.dialog && post.message) [posts addObject:post];
            }
            free(peer);
            free(row);
            if (!error && !posts.count) error = @"FEED_INVALID";
        }
        exteria_feed_position next = page.next;
        [self deliverMain:^{
            done(error ? nil : posts, next, error);
            [done release];
        }];
    }];
}
@end
