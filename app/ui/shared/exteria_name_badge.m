#import "exteria_name_badge.h"

#import "exteria_custom_emoji.h"
#import "exteria_developers.h"
#import "exteria_custom_emoji_loader.h"
#import "exteria_message.h"
#import "exteria_person.h"
#import "exteria_session_bots.h"
#import "exteria_weak_reference.h"
#include "exteria_people.h"

/* a text symbol, not an emoji: the layout replaces it with the badge, and it draws nothing of its own while a status picture loads */
static NSString *const ExteriaBadgePlaceholder = @"★";

long long ExteriaBadgeDocument(long long emojiStatus, BOOL premium) {
    if (emojiStatus > 0) return emojiStatus;
    return premium ? EXTERIA_PREMIUM_STAR_DOCUMENT : 0;
}

long long ExteriaDialogBadgeDocument(ExteriaDialog *dialog) {
    if (dialog.peerKind == 1 && dialog.peerId == EXTERIA_TELEGRAM_SERVICE_USER_ID) return EXTERIA_TELEGRAM_VERIFIED_DOCUMENT;
    return dialog.saved ? 0 : ExteriaBadgeDocument(dialog.emojiStatus, dialog.premium);
}

long long ExteriaPersonBadgeDocument(ExteriaPerson *person) {
    if (person.userId == EXTERIA_TELEGRAM_SERVICE_USER_ID) return EXTERIA_TELEGRAM_VERIFIED_DOCUMENT;
    return ExteriaBadgeDocument(person.emojiStatus, person.premium);
}

NSString *ExteriaNameWithBadge(NSString *name, long long document, NSArray **entities) {
    return ExteriaNameWithBadges(name, document, NO, entities);
}

NSString *ExteriaNameWithBadges(NSString *name, long long document, NSUInteger marks, NSArray **entities) {
    if (entities) *entities = nil;
    if ((!document && !marks) || !name.length) return name;
    NSMutableString *text = [NSMutableString stringWithString:name];
    NSMutableArray *list = [NSMutableArray array];
    const long long documents[] = {document, marks & ExteriaMarkDeveloper ? EXTERIA_DEVELOPER_DOCUMENT : 0, marks & ExteriaMarkLead ? EXTERIA_LEAD_DOCUMENT : 0,
                              marks & ExteriaMarkSenko ? EXTERIA_SENKO_DOCUMENT : 0, marks & ExteriaMarkTester ? EXTERIA_TESTER_DOCUMENT : 0,
                              marks & ExteriaMarkPromotion ? EXTERIA_PROMOTION_DOCUMENT : 0,
                              marks & ExteriaMarkBugHunter ? EXTERIA_BUG_HUNTER_DOCUMENT : 0, marks & ExteriaMarkOfficialTester ? EXTERIA_OFFICIAL_TESTER_DOCUMENT : 0,
                               marks & ExteriaMarkManager ? EXTERIA_MANAGER_DOCUMENT : 0, marks & ExteriaMarkVideoFix ? EXTERIA_VIDEO_FIX_DOCUMENT : 0, marks & ExteriaMarkFlawSeer ? EXTERIA_FLAW_SEER_DOCUMENT : 0,
                              marks & ExteriaMarkM3Designer ? EXTERIA_M3_DESIGNER_DOCUMENT : 0};
    for (NSUInteger i = 0; i < sizeof(documents) / sizeof(documents[0]); ++i) {
        if (!documents[i]) continue;
        [text appendString:@" "];
        ExteriaTextEntity *entity = [[[ExteriaTextEntity alloc] initWithStyle:ExteriaTextStyleCustomEmoji
            range:NSMakeRange(text.length, ExteriaBadgePlaceholder.length) url:nil] autorelease];
        entity.documentId = documents[i];
        [list addObject:entity];
        [text appendString:ExteriaBadgePlaceholder];
    }
    if (entities) *entities = list;
    return text;
}

void ExteriaLoadBadgePictures(NSArray *documents, ExteriaSession *session, ExteriaMediaCache *media, void (^redraw)(void)) {
    NSMutableArray *wanted = [NSMutableArray array];
    for (NSNumber *document in documents) {
        if (document.longLongValue > 0 && ![wanted containsObject:document]) [wanted addObject:document];
    }
    if (!wanted.count || !session || !media) return;
    [ExteriaCustomEmojiLoader loadDocuments:wanted session:session media:media documents:nil picture:redraw];
}

void ExteriaRedrawTreeOfView(UIView *view) {
    [view setNeedsDisplay];
    for (UIView *child in view.subviews) ExteriaRedrawTreeOfView(child);
}

void ExteriaRedrawVisibleRows(UITableView *table) {
    for (UITableViewCell *cell in table.visibleCells) ExteriaRedrawTreeOfView(cell.contentView);
}

void ExteriaShowNameWithBadges(ExteriaEmojiLabel *label, NSString *name, long long userId, ExteriaSession *session, ExteriaMediaCache *media) {
    NSUInteger marks = ExteriaMarksOfId(userId);
    NSArray *entities = nil;
    label.dropsUndrawable = YES;
    label.text = ExteriaNameWithBadges(name, 0, marks, &entities);
    label.entities = entities;
    if (!session || userId <= 0 || !name.length) return;
    NSString *shown = [[name copy] autorelease];
    ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:label];
    [session loadStoredPersonOfUserId:userId completion:^(ExteriaPerson *person) {
        ExteriaEmojiLabel *target = weak.target;
        /* the label may be showing another name by now, as the cells of a list are used again */
        if (!target || !person || ![target.text hasPrefix:shown]) return;
        long long document = ExteriaPersonBadgeDocument(person);
        NSUInteger known = marks | ExteriaPersonIsDeveloper(person);
        if (!document && known == marks) return;
        NSArray *more = nil;
        target.text = ExteriaNameWithBadges(shown, document, known, &more);
        target.entities = more;
        if (person.emojiStatus) {
            ExteriaLoadBadgePictures([NSArray arrayWithObject:[NSNumber numberWithLongLong:person.emojiStatus]], session, media, ^{
                [(ExteriaEmojiLabel *)weak.target setNeedsDisplay];
            });
        }
    }];
}
