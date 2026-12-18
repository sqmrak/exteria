#import "exteria_session_calendar.h"
#import "exteria_session_internal.h"
#import "exteria_rpc.h"
#include "exteria_tl_ids.h"

@implementation ExteriaSession (Calendar)

- (void)calendarOfDialog:(ExteriaDialog *)dialog from:(int32_t)start until:(int32_t)end completion:(void (^)(NSArray *, NSString *))completion {
    exteria_peer_ref peer = ExteriaPeerRefOfDialog(dialog);
    exteria_peer_ref saved = ExteriaPeerRefOfDialog(dialog.savedSource);
    void (^done)(NSArray *, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_calendar_request(arena, &peer, saved.kind ? &saved : NULL, start, end, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSMutableArray *messages = [NSMutableArray array];
        NSString *error = nil;
        const exteria_tl_value *list = NULL;
        if (result->status != EXTERIA_OK) error = ExteriaRpcErrorName(result);
        else if (!(peer.topic_id ? (exteria_tl_is(result->value, EXTERIA_TL_ID_messages_channelMessages) ||
                                    exteria_tl_is(result->value, EXTERIA_TL_ID_messages_messagesSlice) ||
                                    exteria_tl_is(result->value, EXTERIA_TL_ID_messages_messages)) :
                                  exteria_tl_is(result->value, EXTERIA_TL_ID_messages_searchResultsCalendar)) ||
                 exteria_tl_get_vec(result->value, "messages", &list) != EXTERIA_OK || list->u.vec.count > EXTERIA_MESSAGES_MAX) error = @"INVALID_CALENDAR";
        else {
            exteria_message_row *row = malloc(sizeof(*row));
            if (!row) error = @"INTERNAL";
            for (uint32_t i = 0; row && i < list->u.vec.count; ++i) {
                exteria_status status = exteria_message_read(list->u.vec.items[i], row);
                if (status == EXTERIA_E_NOTFOUND) continue;
                if (status != EXTERIA_OK) {
                    error = @"INVALID_CALENDAR";
                    break;
                }
                ExteriaMessage *message = [ExteriaMessage messageWithRow:row];
                if (message.date < start || message.date >= end || !message.media) continue;
                if (message.media.spoiler || message.media.viewOnce || message.media.ttlSeconds) continue;
                [messages addObject:message];
            }
            free(row);
        }
        [self noteRpcError:error];
        [self deliverMain:^{ done(messages, error); [done release]; }];
    }];
}

- (void)messageOfDialog:(ExteriaDialog *)dialog atDay:(int32_t)date completion:(void (^)(int32_t, NSString *))completion {
    exteria_peer_ref peer = ExteriaPeerRefOfDialog(dialog);
    exteria_peer_ref saved = ExteriaPeerRefOfDialog(dialog.savedSource);
    if (dialog.discussionViaChannel && dialog.discussionPost > 0) {
        peer = (exteria_peer_ref){3, dialog.discussionChannel, dialog.discussionChannelHash, 0, dialog.discussionPost};
    }
    void (^done)(int32_t, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_day_request(arena, &peer, saved.kind ? &saved : NULL, date, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSString *error = nil;
        int32_t target = 0;
        if (result->status != EXTERIA_OK) error = ExteriaRpcErrorName(result);
        else {
            exteria_status status = exteria_day_target(result->value, date, &target);
            if (status != EXTERIA_OK && status != EXTERIA_E_NOTFOUND) error = @"INVALID_HISTORY";
        }
        [self noteRpcError:error];
        [self deliverMain:^{ done(target, error); [done release]; }];
    }];
}

@end
