#import "exteria_session_internal.h"

#include "exteria_avatars.h"
#include "exteria_profile.h"
#include "exteria_app_config.h"
#include "exteria_tl_ids.h"

#import "exteria_rpc.h"
#import "exteria_session_profile.h"
#import "exteria_message.h"

/* strings arrive as UTF-8 cut by the core, but a server can still send invalid bytes */
static NSString *ExteriaProfileUtf8(const char *bytes) {
    NSString *text = [NSString stringWithUTF8String:bytes];
    return text ? text : @"";
}

@implementation ExteriaPersonalChannel
@synthesize dialog = _dialog;
@synthesize subscribers = _subscribers;
@synthesize lastText = _lastText;
@synthesize lastDate = _lastDate;
- (id)initWithDialog:(ExteriaDialog *)dialog subscribers:(NSInteger)subscribers lastText:(NSString *)text lastDate:(int32_t)date {
    self = [super init];
    if (!self) return nil;
    _dialog = [dialog retain];
    _subscribers = subscribers;
    _lastText = [(text ? text : @"") copy];
    _lastDate = date;
    return self;
}
- (void)dealloc {
    [_dialog release];
    [_lastText release];
    [super dealloc];
}
@end

@implementation ExteriaFullUser
@synthesize hours = _hours, wallet = _wallet;
@synthesize about = _about;
@synthesize note = _note, hasPersonalPhoto = _hasPersonalPhoto, publicPhoto = _publicPhoto;
@synthesize person = _person;
@synthesize requiresPremium = _requiresPremium;
@synthesize sharingRestricted = _sharingRestricted;
@synthesize blocked = _blocked;
@synthesize hasBirthday = _hasBirthday;
@synthesize birthdayDay = _birthdayDay;
@synthesize birthdayMonth = _birthdayMonth;
@synthesize birthdayYear = _birthdayYear;
@synthesize channel = _channel;
@synthesize music = _music;
@synthesize hasIntro = _hasIntro, introTitle = _introTitle, introText = _introText, introSticker = _introSticker;
@synthesize commonChats = _commonChats;
@synthesize hasRating = _hasRating, hasPendingRating = _hasPendingRating, pendingRatingDate = _pendingRatingDate;
@synthesize rating = _rating, pendingRating = _pendingRating;
- (id)initWithRow:(const exteria_full_user *)row channel:(ExteriaPersonalChannel *)channel {
    self = [super init];
    if (!self) return nil;
    _hours = row->hours;
    _wallet = row->wallet;
    _about = [ExteriaProfileUtf8(row->about) copy];
    _note = [ExteriaProfileUtf8(row->note) copy];
    _hasPersonalPhoto = row->has_personal_photo != 0;
    if (row->has_public_photo) _publicPhoto = [[ExteriaMedia mediaWithInfo:&row->public_photo] retain];
    if (row->has_person) _person = [[ExteriaPerson alloc] initWithRow:&row->person];
    _requiresPremium = row->require_premium != 0;
    _sharingRestricted = row->sharing_restricted != 0;
    _blocked = row->blocked != 0;
    _hasBirthday = row->has_birthday;
    _birthdayDay = row->birthday_day;
    _birthdayMonth = row->birthday_month;
    _birthdayYear = row->birthday_year;
    _channel = [channel retain];
    if (row->has_music) _music = [[ExteriaMedia mediaWithInfo:&row->music] retain];
    _hasIntro = row->has_intro != 0;
    _introTitle = [ExteriaProfileUtf8(row->intro_title) copy];
    _introText = [ExteriaProfileUtf8(row->intro_text) copy];
    if (row->has_intro_sticker) _introSticker = [[ExteriaSticker stickerWithRow:&row->intro_sticker] retain];
    _hasRating = row->has_rating;
    _hasPendingRating = row->has_pending_rating;
    _pendingRatingDate = row->pending_rating_date;
    _rating = row->rating;
    _pendingRating = row->pending_rating;
    _commonChats = row->common_chats;
    return self;
}
- (void)dealloc {
    [_about release];
    [_note release];
    [_publicPhoto release];
    [_person release];
    [_channel release];
    [_music release];
    [_introTitle release];
    [_introText release];
    [_introSticker release];
    [super dealloc];
}
@end

/* the words that stand for a message that is not text, as the chat list says them */
NSString *ExteriaPreviewWord(exteria_preview_kind kind) {
    switch (kind) {
    case EXTERIA_PREVIEW_PHOTO: return NSLocalizedString(@"preview.photo", nil);
    case EXTERIA_PREVIEW_VIDEO: return NSLocalizedString(@"preview.video", nil);
    case EXTERIA_PREVIEW_VIDEO_MESSAGE: return NSLocalizedString(@"preview.videomessage", nil);
    case EXTERIA_PREVIEW_VOICE: return NSLocalizedString(@"preview.voice", nil);
    case EXTERIA_PREVIEW_AUDIO: return NSLocalizedString(@"preview.audio", nil);
    case EXTERIA_PREVIEW_STICKER: return NSLocalizedString(@"preview.sticker", nil);
    case EXTERIA_PREVIEW_GIF: return NSLocalizedString(@"preview.gif", nil);
    case EXTERIA_PREVIEW_FILE: return NSLocalizedString(@"preview.file", nil);
    case EXTERIA_PREVIEW_LOCATION: return NSLocalizedString(@"preview.location", nil);
    case EXTERIA_PREVIEW_CONTACT: return NSLocalizedString(@"preview.contact", nil);
    case EXTERIA_PREVIEW_POLL: return NSLocalizedString(@"preview.poll", nil);
    default: return @"";
    }
}

@implementation ExteriaSession (Profile)

- (void)updateHours:(exteria_work_hours)hours enabled:(BOOL)enabled completion:(void (^)(NSString *))completion {
    void (^done)(NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_hours_request(arena, enabled ? &hours : NULL, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSString *error = result->status == EXTERIA_OK ? (exteria_tl_is(result->value, EXTERIA_TL_ID_boolTrue) ? nil : @"REFUSED") : ExteriaRpcErrorName(result);
        [self noteRpcError:error];
        NSString *delivered = [[error copy] autorelease];
        [self deliverMain:^{ done(delivered); [done release]; }];
    }];
}

- (void)loadGramUsdRate:(void (^)(double rate, NSString *error))completion {
    void (^done)(double, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        *request = exteria_tl_new_obj(arena, "help.getAppConfig");
        return *request ? exteria_tl_set_i32(arena, *request, "hash", 0) : EXTERIA_E_NOMEM;
    } handler:^(const exteria_mt_rpc_result *result) {
        double rate = 0;
        NSString *error = nil;
        if (result->status != EXTERIA_OK) {
            error = ExteriaRpcErrorName(result);
            [self noteRpcError:error];
        } else if (exteria_app_config_number(result->value, "ton_usd_rate", &rate) != EXTERIA_OK || rate <= 0) {
            error = @"GRAM_RATE_UNAVAILABLE";
        }
        [self deliverMain:^{ done(rate, error); [done release]; }];
    }];
}

- (void)loadGramWallet:(void (^)(exteria_wallet, NSString *))completion {
    void (^done)(exteria_wallet, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        *request = exteria_tl_new_obj(arena, "wallet.getState");
        return *request ? EXTERIA_OK : EXTERIA_E_NOMEM;
    } handler:^(const exteria_mt_rpc_result *result) {
        exteria_wallet wallet = {0};
        NSString *error = nil;
        if (result->status != EXTERIA_OK) error = ExteriaRpcErrorName(result);
        else if (exteria_tl_is(result->value, EXTERIA_TL_ID_walletStateEmpty)) {
            error = NSLocalizedString(exteria_tl_has(result->value, "creating") ? @"profile.loading" : @"gram.empty", nil);
        } else if (exteria_wallet_parse(result->value, &wallet) != EXTERIA_OK) error = @"INVALID_WALLET";
        if (result->status != EXTERIA_OK) [self noteRpcError:error];
        NSString *delivered = [[error copy] autorelease];
        [self deliverMain:^{ done(wallet, delivered); [done release]; }];
    }];
}

- (void)loadGramPurchaseForAddress:(NSString *)address completion:(void (^)(NSURL *url, NSString *error))completion {
    void (^done)(NSURL *, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        *request = exteria_tl_new_obj(arena, "payments.getOnrampProviders");
        return *request ? EXTERIA_OK : EXTERIA_E_NOMEM;
    } handler:^(const exteria_mt_rpc_result *result) {
        char identifier[128];
        NSString *error = nil, *provider = nil;
        if (result->status != EXTERIA_OK) {
            [self noteRpcError:ExteriaRpcErrorName(result)];
            error = ExteriaRpcErrorName(result);
        } else if (exteria_gram_provider(result->value, identifier, sizeof(identifier)) == EXTERIA_OK && identifier[0]) {
            provider = [NSString stringWithUTF8String:identifier];
        }
        if (!provider.length) {
            [self deliverMain:^{ done(nil, error ?: NSLocalizedString(@"gram.unavailable", nil)); [done release]; }];
            return;
        }
        [self deliverMain:^{
            [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
                *request = exteria_tl_new_obj(arena, "payments.createOnrampSession");
                if (!*request) return EXTERIA_E_NOMEM;
                exteria_status status = exteria_tl_set_str(arena, *request, "provider", provider.UTF8String);
                if (status == EXTERIA_OK) status = exteria_tl_set_str(arena, *request, "crypto_currency", "gram");
                if (status == EXTERIA_OK) status = exteria_tl_set_str(arena, *request, "address", address.UTF8String);
                return status;
            } handler:^(const exteria_mt_rpc_result *answer) {
                const uint8_t *bytes;
                size_t length;
                NSURL *url = nil;
                NSString *failure = nil;
                if (answer->status != EXTERIA_OK) {
                    failure = ExteriaRpcErrorName(answer);
                    [self noteRpcError:failure];
                } else if (exteria_tl_is(answer->value, EXTERIA_TL_ID_onrampSession) &&
                           exteria_tl_get_bytes(answer->value, "url", &bytes, &length) == EXTERIA_OK && length && length <= 8192) {
                    NSString *text = [[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] autorelease];
                    NSURL *candidate = text ? [NSURL URLWithString:text] : nil;
                    if ([candidate.scheme.lowercaseString isEqualToString:@"https"] && candidate.host.length && !candidate.user && !candidate.password)
                        url = candidate;
                }
                if (!url && !failure) failure = NSLocalizedString(@"gram.unavailable", nil);
                [self deliverMain:^{ done(url, failure); [done release]; }];
            }];
        }];
    }];
}

- (void)loadGramHistory:(void (^)(NSArray *, NSString *))completion {
    void (^done)(NSArray *, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        *request = exteria_tl_new_obj(arena, "wallet.getTransactions");
        if (!*request) return EXTERIA_E_NOMEM;
        exteria_status status = exteria_tl_set_str(arena, *request, "offset", "");
        return status == EXTERIA_OK ? exteria_tl_set_i32(arena, *request, "limit", 20) : status;
    } handler:^(const exteria_mt_rpc_result *result) {
        NSMutableArray *rows = [NSMutableArray array];
        NSString *error = nil;
        if (result->status != EXTERIA_OK) {
            error = ExteriaRpcErrorName(result);
            [self noteRpcError:error];
        } else {
            const exteria_tl_value *items = exteria_tl_get(result->value, "transactions");
            if (!exteria_tl_is(result->value, EXTERIA_TL_ID_wallet_transactions) || !items ||
                items->kind != EXTERIA_TL_V_VEC || items->u.vec.count > 20) error = @"INVALID_HISTORY";
            for (size_t i = 0; !error && i < items->u.vec.count; ++i) {
                const exteria_tl_value *item = items->u.vec.items[i];
                int32_t date;
                int64_t amount;
                if (!exteria_tl_is(item, EXTERIA_TL_ID_walletTransaction) ||
                    exteria_tl_get_i32(item, "date", &date) != EXTERIA_OK || date <= 0 ||
                    exteria_tl_get_i64(item, "amount", &amount) != EXTERIA_OK || amount < 0) {
                    error = @"INVALID_TRANSACTION";
                    break;
                }
                [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                    [NSDate dateWithTimeIntervalSince1970:date], @"date", [NSNumber numberWithLongLong:amount], @"amount",
                    [NSNumber numberWithBool:exteria_tl_has(item, "incoming")], @"incoming",
                    [NSNumber numberWithBool:exteria_tl_has(item, "failed")], @"failed", nil]];
            }
        }
        NSString *delivered = [[error copy] autorelease];
        [self deliverMain:^{ done(delivered ? nil : rows, delivered); [done release]; }];
    }];
}


- (void)loadFullUserOfDialog:(ExteriaDialog *)dialog completion:(void (^)(ExteriaFullUser *, NSString *))completion {
    void (^done)(ExteriaFullUser *, NSString *) = [completion copy];
    exteria_peer_ref peer = ExteriaPeerRefOfDialog(dialog);
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_full_user_peer_request(arena, &peer, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        if (result->status != EXTERIA_OK) {
            NSString *error = ExteriaRpcErrorName(result);
            [self noteRpcError:error];
            NSString *delivered = [[error copy] autorelease];
            [self deliverMain:^{ done(nil, delivered); [done release]; }];
            return;
        }
        exteria_full_user *full = calloc(1, sizeof(*full));
        exteria_status status = full ? exteria_full_user_parse(result->value, full) : EXTERIA_E_NOMEM;
        if (status != EXTERIA_OK) {
            NSLog(@"exteria: users.getFullUser answer rejected: %s", exteria_status_name(status));
            free(full);
            [self deliverMain:^{ done(nil, @"INTERNAL"); [done release]; }];
            return;
        }
        ExteriaDialog *channelDialog = nil;
        if (full->has_channel) {
            exteria_dialog_row row = full->channel;
            channelDialog = [[[ExteriaDialog alloc] initWithRow:&row] autorelease];
        }
        NSInteger subscribers = full->channel_participants;
        int32_t messageId = full->channel_message;
        void (^finish)(NSString *, int32_t) = ^(NSString *text, int32_t date) {
            ExteriaPersonalChannel *channel = channelDialog ? [[[ExteriaPersonalChannel alloc] initWithDialog:channelDialog subscribers:subscribers
                                                                                                    lastText:text lastDate:date] autorelease] : nil;
            ExteriaFullUser *user = [[[ExteriaFullUser alloc] initWithRow:full channel:channel] autorelease];
            free(full);
            [self deliverMain:^{ done(user, nil); [done release]; }];
        };
        if (!channelDialog || messageId <= 0) {
            finish(nil, 0);
            return;
        }
        exteria_peer_ref channelPeer = ExteriaPeerRefOfDialog(channelDialog);
        [self submitBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
            return exteria_channel_message_request(arena, &channelPeer, messageId, request);
        } handler:^(const exteria_mt_rpc_result *messageResult) {
            NSString *text = nil;
            int32_t date = 0;
            if (messageResult->status == EXTERIA_OK) {
                exteria_message_row *rows = calloc(2, sizeof(*rows));
                size_t count = 0;
                if (rows && exteria_messages_parse(messageResult->value, rows, 2, &count) == EXTERIA_OK && count > 0) {
                    text = rows[0].text[0] ? ExteriaProfileUtf8(rows[0].text) : ExteriaPreviewWord(rows[0].media.kind);
                    date = rows[0].date;
                }
                free(rows);
            } else {
                /* the profile is still worth showing without the line of text */
                NSLog(@"exteria: personal channel message not loaded: %@", ExteriaRpcErrorName(messageResult));
            }
            finish(text, date);
        }];
    }];
}

/* the Premium state of the signed in person is the same for every chat, so it is asked once */
static NSNumber *ExteriaSelfPremium;

- (void)loadPremiumGateOfDialog:(ExteriaDialog *)dialog completion:(void (^)(BOOL blocked))completion {
    void (^done)(BOOL) = [completion copy];
    if (dialog.kind != EXTERIA_DIALOG_USER || dialog.saved) { done(NO); [done release]; return; }
    [self loadFullUserOfDialog:dialog completion:^(ExteriaFullUser *user, NSString *errorName) {
        if (errorName || !user.requiresPremium) {
            if (errorName) NSLog(@"exteria: premium gate not known, full profile failed: %@", errorName);
            done(NO);
            [done release];
            return;
        }
        if (ExteriaSelfPremium) { done(!ExteriaSelfPremium.boolValue); [done release]; return; }
        [self loadSelf:^(NSArray *items, NSString *selfError) {
            ExteriaPerson *me = items.count ? [items objectAtIndex:0] : nil;
            if (!me) {
                NSLog(@"exteria: premium gate not known, own profile failed: %@", selfError);
                done(NO);
            } else {
                [ExteriaSelfPremium release];
                ExteriaSelfPremium = [[NSNumber numberWithBool:me.premium] retain];
                done(!me.premium);
            }
            [done release];
        }];
    }];
}

- (void)loadSavedMusicOfDialog:(ExteriaDialog *)dialog offset:(NSInteger)offset completion:(void (^)(NSArray *, NSInteger, NSString *))completion {
    void (^done)(NSArray *, NSInteger, NSString *) = [completion copy];
    exteria_peer_ref peer = ExteriaPeerRefOfDialog(dialog);
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_saved_music_request(arena, &peer, (int32_t)offset, EXTERIA_MUSIC_PAGE, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        if (result->status != EXTERIA_OK) {
            NSString *error = ExteriaRpcErrorName(result);
            [self noteRpcError:error];
            NSString *delivered = [[error copy] autorelease];
            [self deliverMain:^{ done(nil, 0, delivered); [done release]; }];
            return;
        }
        exteria_media_info *rows = calloc(EXTERIA_MUSIC_PAGE, sizeof(*rows));
        size_t count = 0;
        int32_t total = 0;
        exteria_status status = rows ? exteria_saved_music_parse(result->value, rows, EXTERIA_MUSIC_PAGE, &count, &total) : EXTERIA_E_NOMEM;
        if (status != EXTERIA_OK) {
            NSLog(@"exteria: users.getSavedMusic answer rejected: %s", exteria_status_name(status));
            free(rows);
            [self deliverMain:^{ done(nil, 0, @"INTERNAL"); [done release]; }];
            return;
        }
        NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:count];
        for (size_t i = 0; i < count; ++i) [tracks addObject:[ExteriaMedia mediaWithInfo:&rows[i]]];
        free(rows);
        [self deliverMain:^{ done(tracks, total, nil); [done release]; }];
    }];
}

- (void)loadAvatarsOfDialog:(ExteriaDialog *)dialog completion:(void (^)(NSArray *, NSString *))completion {
    void (^done)(NSArray *, NSString *) = [completion copy];
    exteria_peer_ref peer = ExteriaPeerRefOfDialog(dialog);
    BOOL user = peer.kind == 1 || peer.self;
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return user ? exteria_user_photos_request(arena, &peer, EXTERIA_AVATARS_MAX, request)
                    : exteria_chat_photos_request(arena, &peer, EXTERIA_AVATARS_MAX, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        if (result->status != EXTERIA_OK) {
            NSString *error = ExteriaRpcErrorName(result);
            [self noteRpcError:error];
            NSString *delivered = [[error copy] autorelease];
            [self deliverMain:^{ done(nil, delivered); [done release]; }];
            return;
        }
        exteria_media_info *rows = calloc(EXTERIA_AVATARS_MAX, sizeof(*rows));
        size_t count = 0;
        int32_t total = 0;
        exteria_status status = EXTERIA_E_NOMEM;
        if (rows) status = user ? exteria_user_avatars_parse(result->value, rows, EXTERIA_AVATARS_MAX, &count, &total)
                                : exteria_chat_avatars_parse(result->value, rows, EXTERIA_AVATARS_MAX, &count);
        if (status != EXTERIA_OK) {
            NSLog(@"exteria: profile photos answer rejected: %s", exteria_status_name(status));
            free(rows);
            [self deliverMain:^{ done(nil, @"INTERNAL"); [done release]; }];
            return;
        }
        NSMutableArray *photos = [NSMutableArray arrayWithCapacity:count];
        for (size_t i = 0; i < count; ++i) [photos addObject:[ExteriaMedia mediaWithInfo:&rows[i]]];
        free(rows);
        [self deliverMain:^{ done(photos, nil); [done release]; }];
    }];
}

- (void)deleteProfilePhoto:(ExteriaMedia *)photo completion:(void (^)(NSString *))completion {
    exteria_media_ref ref = photo.ref;
    [self runBoolRequest:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_profile_photo_delete_request(arena, &ref, request);
    } completion:[self announcingOwnProfile:completion]];
}

- (void)saveMusic:(ExteriaMedia *)song unsave:(BOOL)unsave completion:(void (^)(NSString *))completion {
    exteria_media_ref ref = song.ref;
    [self runBoolRequest:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_save_music_request(arena, &ref, unsave ? 1 : 0, request);
    } completion:completion];
}

- (void)moveMusic:(ExteriaMedia *)song after:(ExteriaMedia *)after completion:(void (^)(NSString *))completion {
    exteria_media_ref ref = song.ref;
    exteria_media_ref previous = after ? after.ref : (exteria_media_ref){0};
    BOOL hasPrevious = after != nil;
    void (^done)(NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_move_music_request(arena, &ref, hasPrevious ? &previous : NULL, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSString *error = result->status == EXTERIA_OK ? (exteria_tl_is(result->value, EXTERIA_TL_ID_boolTrue) ? nil : @"REFUSED") : ExteriaRpcErrorName(result);
        [self noteRpcError:error];
        NSString *delivered = [[error copy] autorelease];
        [self deliverMain:^{ done(delivered); [done release]; }];
    }];
}

- (void)runBoolRequest:(exteria_status (^)(exteria_arena *arena, exteria_tl_value **request))build completion:(void (^)(NSString *))completion {
    void (^done)(NSString *) = [completion copy];
    [self invokeBuilt:build handler:^(const exteria_mt_rpc_result *result) {
        NSString *error = result->status == EXTERIA_OK ? nil : ExteriaRpcErrorName(result);
        [self noteRpcError:error];
        NSString *delivered = [[error copy] autorelease];
        [self deliverMain:^{ done(delivered); [done release]; }];
    }];
}

- (void)setBirthdayDay:(int32_t)day month:(int32_t)month year:(int32_t)year completion:(void (^)(NSString *))completion {
    [self runBoolRequest:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_birthday_request(arena, day, month, year, request);
    } completion:completion];
}

- (void)clearBirthday:(void (^)(NSString *))completion {
    [self runBoolRequest:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_birthday_clear_request(arena, request);
    } completion:completion];
}

- (void)loadCommonChatsOfDialog:(ExteriaDialog *)dialog beforeId:(long long)beforeId
                     completion:(void (^)(NSArray *, long long, BOOL, NSString *))completion {
    void (^done)(NSArray *, long long, BOOL, NSString *) = [completion copy];
    exteria_peer_ref peer = ExteriaPeerRefOfDialog(dialog);
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_common_chats_request(arena, &peer, beforeId, EXTERIA_COMMON_CHATS_PAGE, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSMutableArray *chats = nil;
        long long last = 0;
        BOOL finished = NO;
        NSString *error = nil;
        if (result->status != EXTERIA_OK) {
            error = ExteriaRpcErrorName(result);
        } else {
            exteria_dialog_row *rows = calloc(EXTERIA_COMMON_CHATS_PAGE, sizeof(*rows));
            size_t count = 0, raw = 0;
            int64_t lastId = 0;
            exteria_status status = rows ? exteria_common_chats_parse(result->value, rows, EXTERIA_COMMON_CHATS_PAGE, &count, &lastId, &raw) : EXTERIA_E_NOMEM;
            if (status == EXTERIA_OK) {
                chats = [NSMutableArray arrayWithCapacity:count];
                for (size_t i = 0; i < count; ++i) [chats addObject:[[[ExteriaDialog alloc] initWithRow:&rows[i]] autorelease]];
                last = lastId;
                finished = raw < EXTERIA_COMMON_CHATS_PAGE;
            } else {
                NSLog(@"exteria: messages.getCommonChats answer rejected: %s", exteria_status_name(status));
                error = @"INTERNAL";
            }
            free(rows);
        }
        [self noteRpcError:error];
        NSString *deliveredError = [[error copy] autorelease];
        [self deliverMain:^{ done(chats, last, finished, deliveredError); [done release]; }];
    }];
}

- (void)loadChannelsForProfile:(ExteriaListCompletion)completion {
    ExteriaListCompletion done = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_admined_channels_request(arena, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSMutableArray *channels = nil;
        NSString *error = nil;
        if (result->status != EXTERIA_OK) {
            error = ExteriaRpcErrorName(result);
        } else {
            exteria_dialog_row *rows = calloc(EXTERIA_DIALOGS_MAX, sizeof(*rows));
            size_t count = 0;
            exteria_status status = rows ? exteria_admined_channels_parse(result->value, rows, EXTERIA_DIALOGS_MAX, &count) : EXTERIA_E_NOMEM;
            if (status == EXTERIA_OK) {
                channels = [NSMutableArray arrayWithCapacity:count];
                for (size_t i = 0; i < count; ++i) [channels addObject:[[[ExteriaDialog alloc] initWithRow:&rows[i]] autorelease]];
            } else {
                NSLog(@"exteria: channels.getAdminedPublicChannels answer rejected: %s", exteria_status_name(status));
                error = @"INTERNAL";
            }
            free(rows);
        }
        [self finishLoad:channels error:error completion:done];
        [done release];
    }];
}

- (void)setPersonalChannel:(ExteriaDialog *)channel completion:(void (^)(NSString *))completion {
    BOOL has = channel != nil;
    exteria_peer_ref peer;
    memset(&peer, 0, sizeof(peer));
    if (has) peer = ExteriaPeerRefOfDialog(channel);
    [self runBoolRequest:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_personal_channel_request(arena, has ? &peer : NULL, request);
    } completion:completion];
}


- (void)loadAbout:(void (^)(NSString *, NSString *))completion {
    void (^done)(NSString *, NSString *) = [completion copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_full_user_request(arena, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        NSString *about = nil;
        NSString *error = nil;
        if (result->status != EXTERIA_OK) {
            error = ExteriaRpcErrorName(result);
        } else {
            exteria_full_user full;
            exteria_status status = exteria_full_user_parse(result->value, &full);
            if (status == EXTERIA_OK) {
                about = [NSString stringWithUTF8String:full.about];
                if (!about) about = @"";
            } else {
                NSLog(@"exteria: users.getFullUser answer rejected: %s", exteria_status_name(status));
                error = @"INTERNAL";
            }
        }
        [self noteRpcError:error];
        NSString *deliveredAbout = [[about copy] autorelease];
        NSString *deliveredError = [[error copy] autorelease];
        [self deliverMain:^{ done(deliveredAbout, deliveredError); [done release]; }];
    }];
}

/* the answer of a profile change is the user as the server now has them */
- (void)finishPersonResult:(const exteria_mt_rpc_result *)result completion:(void (^)(ExteriaPerson *, NSString *))done {
    ExteriaPerson *person = nil;
    NSString *error = nil;
    if (result->status != EXTERIA_OK) {
        error = ExteriaRpcErrorName(result);
    } else {
        exteria_person_row row;
        exteria_status status = exteria_person_parse(result->value, &row);
        if (status == EXTERIA_OK) {
            person = [[[ExteriaPerson alloc] initWithRow:&row] autorelease];
        } else {
            NSLog(@"exteria: profile change answer rejected: %s", exteria_status_name(status));
            error = @"INTERNAL";
        }
    }
    [self noteRpcError:error];
    NSString *deliveredError = [[error copy] autorelease];
    [self deliverMain:^{ done(person, deliveredError); [done release]; }];
}

- (void)updateFirstName:(NSString *)firstName lastName:(NSString *)lastName about:(NSString *)about
             completion:(void (^)(ExteriaPerson *, NSString *))completion {
    void (^done)(ExteriaPerson *, NSString *) = [completion copy];
    NSString *first = [firstName copy], *last = [lastName copy], *bio = [about copy];
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_profile_update_request(arena, first.UTF8String, last.UTF8String, bio.UTF8String, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        [self finishPersonResult:result completion:done];
    }];
    [first release];
    [last release];
    [bio release];
}

- (void)updateUsername:(NSString *)username completion:(void (^)(ExteriaPerson *, NSString *))completion {
    void (^done)(ExteriaPerson *, NSString *) = [completion copy];
    NSString *name = [username copy];
    if (exteria_username_check(name.UTF8String) != EXTERIA_OK) {
        [name release];
        [self deliverMain:^{ done(nil, @"USERNAME_INVALID"); [done release]; }];
        return;
    }
    [self invokeBuilt:^exteria_status(exteria_arena *arena, exteria_tl_value **request) {
        return exteria_username_request(arena, name.UTF8String, request);
    } handler:^(const exteria_mt_rpc_result *result) {
        [self finishPersonResult:result completion:done];
    }];
    [name release];
}

@end
