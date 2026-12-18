#import "exteria_developers.h"

#import "exteria_apple_surface.h"
#import <QuartzCore/QuartzCore.h>

#import "exteria_animation.h"
#import "exteria_emoji_label.h"
#import "exteria_platform.h"
#import "exteria_theme.h"
#import "exteria_dialog.h"
#import "exteria_person.h"
#import "exteria_session_bots.h"
#import "exteria_session_profile.h"
#import "exteria_custom_emoji.h"

/* the class methods stand in for a target the plate's gestures and its timer can reach without holding anything */
@interface ExteriaDeveloperPlateTarget : NSObject
+ (void)hide;
+ (void)tapped:(UITapGestureRecognizer *)tap;
@end

NSString *const ExteriaOpenTeamPersonNotification = @"ExteriaOpenTeamPerson";

void ExteriaLoadTeamPerson(ExteriaSession *session, long long userId, void (^completion)(ExteriaPerson *, NSString *)) {
    NSString *hint = ExteriaTeamUsername(userId);
    if (!session || !hint || !completion) {
        if (completion) completion(nil, @"USER_ID_INVALID");
        return;
    }
    [session loadStoredPersonOfUserId:userId completion:^(ExteriaPerson *held) {
        ExteriaDialog *dialog = held ? [ExteriaDialog dialogWithPerson:held] : nil;
        if (dialog) {
            [session loadFullUserOfDialog:dialog completion:^(ExteriaFullUser *full, NSString *error) {
                if (full.person && full.person.userId == userId) completion(full.person, nil);
                else {
                    NSLog(@"exteria: team user %lld could not be refreshed: %@", userId, error ? error : @"unexpected user");
                    completion(held, nil);
                }
            }];
        } else {
            [session resolveUsername:hint completion:^(ExteriaDialog *resolved, ExteriaPerson *person, NSString *error) {
                (void)resolved;
                if (person.userId == userId) completion(person, nil);
                else completion(nil, error ? error : @"USER_ID_INVALID");
            }];
        }
    }];
}

BOOL ExteriaIsDeveloperId(long long userId) { return exteria_team_is_developer(userId) != 0; }
NSString *const ExteriaLocalMarksDidChangeNotification = @"ExteriaLocalMarksDidChange";
static NSString *const ExteriaLocalMarksKey = @"exteria.developer.localmarks";

static NSString *ExteriaLocalMarksName(long long userId) { return [NSString stringWithFormat:@"%lld", userId]; }

BOOL ExteriaHasLocalMarks(long long userId) {
    return userId > 0 && [[[NSUserDefaults standardUserDefaults] dictionaryForKey:ExteriaLocalMarksKey] objectForKey:ExteriaLocalMarksName(userId)] != nil;
}

NSUInteger ExteriaLocalMarks(long long userId) {
    return (NSUInteger)[[[[NSUserDefaults standardUserDefaults] dictionaryForKey:ExteriaLocalMarksKey] objectForKey:ExteriaLocalMarksName(userId)] unsignedIntegerValue];
}

void ExteriaSetLocalMarks(long long userId, NSUInteger marks) {
    if (userId <= 0) return;
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:[[NSUserDefaults standardUserDefaults] dictionaryForKey:ExteriaLocalMarksKey]];
    [all setObject:[NSNumber numberWithUnsignedInteger:marks] forKey:ExteriaLocalMarksName(userId)];
    [[NSUserDefaults standardUserDefaults] setObject:all forKey:ExteriaLocalMarksKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaLocalMarksDidChangeNotification object:nil];
}

void ExteriaClearLocalMarks(long long userId) {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:[[NSUserDefaults standardUserDefaults] dictionaryForKey:ExteriaLocalMarksKey]];
    [all removeObjectForKey:ExteriaLocalMarksName(userId)];
    [[NSUserDefaults standardUserDefaults] setObject:all forKey:ExteriaLocalMarksKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaLocalMarksDidChangeNotification object:nil];
}

NSUInteger ExteriaMarksOfId(long long userId) {
    return ExteriaHasLocalMarks(userId) ? ExteriaLocalMarks(userId) : exteria_team_marks(userId);
}
NSString *ExteriaTeamUsername(long long userId) {
    const exteria_team_member *member = exteria_team_member_for_id(userId);
    return member ? [NSString stringWithUTF8String:member->username] : nil;
}
NSArray *ExteriaOfficialTesterIds(void) {
    NSMutableArray *ids = [NSMutableArray array];
    for (size_t i = 0; i < exteria_team_member_count(); ++i) {
        const exteria_team_member *member = exteria_team_member_at(i);
        if (member->official_list) [ids addObject:[NSNumber numberWithLongLong:member->id]];
    }
    return ids;
}
NSUInteger ExteriaDialogIsDeveloper(ExteriaDialog *dialog) {
    return dialog && dialog.peerKind == 1 && !dialog.saved ? ExteriaMarksOfId(dialog.peerId) : 0;
}
NSUInteger ExteriaPersonIsDeveloper(ExteriaPerson *person) {
    return person ? ExteriaMarksOfId(person.userId) : 0;
}

NSUInteger ExteriaMarkForDocument(long long document) {
    if (document == EXTERIA_FLAW_SEER_DOCUMENT) return ExteriaMarkFlawSeer;
    if (document == EXTERIA_MANAGER_DOCUMENT) return ExteriaMarkManager;
    if (document == EXTERIA_VIDEO_FIX_DOCUMENT) return ExteriaMarkVideoFix;
    if (document == EXTERIA_PROMOTION_DOCUMENT) return ExteriaMarkPromotion;
    if (document == EXTERIA_BUG_HUNTER_DOCUMENT) return ExteriaMarkBugHunter;
    if (document == EXTERIA_DEVELOPER_DOCUMENT) return ExteriaMarkDeveloper;
    if (document == EXTERIA_LEAD_DOCUMENT) return ExteriaMarkLead;
    if (document == EXTERIA_SENKO_DOCUMENT) return ExteriaMarkSenko;
    if (document == EXTERIA_M3_DESIGNER_DOCUMENT) return ExteriaMarkM3Designer;
    if (document == EXTERIA_TESTER_DOCUMENT) return ExteriaMarkTester;
    if (document == EXTERIA_OFFICIAL_TESTER_DOCUMENT) return ExteriaMarkOfficialTester;
    return 0;
}

/* the plate is a view of the app, not a system alert: the name on it is drawn by the label that knows odd nicks and emoji, and it comes up at once */
#define PLATE_SECONDS 3.2
#define PLATE_SIDE 52.0

static UIView *ExteriaPlate;

static void ExteriaHidePlate(UIView *plate) {
    if (ExteriaPlate != plate) return;
    ExteriaPlate = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget:[ExteriaDeveloperPlateTarget class]];
    ExteriaCacheForMotion(plate);
    [UIView animateWithDuration:0.18 animations:^{
        if (ExteriaThemeIsApple()) {
            plate.transform = CGAffineTransformMakeTranslation(0, -CGRectGetMaxY(plate.frame));
        } else {
            plate.alpha = 0;
            plate.transform = CGAffineTransformMakeScale(0.94, 0.94);
        }
    } completion:^(BOOL finished) {
        (void)finished;
        [plate removeFromSuperview];
        [plate release];
    }];
}

@implementation ExteriaDeveloperPlateTarget
+ (void)hide { if (ExteriaPlate) ExteriaHidePlate(ExteriaPlate); }
+ (void)tapped:(UITapGestureRecognizer *)tap { if (tap.view == ExteriaPlate) ExteriaHidePlate(ExteriaPlate); }
@end

/* the line under the nickname of a flaw seer: the account may have one of its own in the strings, and the rest share the common one */
static NSString *ExteriaFlawSeerNotice(long long userId) {
    if (userId > 0) {
        NSString *key = [NSString stringWithFormat:@"developer.flaw_seer.notice.%lld", userId];
        NSString *own = [[NSBundle mainBundle] localizedStringForKey:key value:@"" table:nil];
        if (own.length && ![own isEqualToString:key]) return own;
    }
    return NSLocalizedString(@"developer.flaw_seer.notice", nil);
}

void ExteriaShowMarkNotice(NSString *name, NSUInteger mark) {
    ExteriaShowMarkNoticeForUser(name, mark, 0);
}

void ExteriaShowMarkNoticeForUser(NSString *name, NSUInteger mark, long long userId) {
    UIView *window = ExteriaOverlayHost();
    if (!window) return;
    if (ExteriaPlate) {
        UIView *old = ExteriaPlate;
        ExteriaPlate = nil;
        [old removeFromSuperview];
        [old release];
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:[ExteriaDeveloperPlateTarget class]];
    CGFloat width = MIN(window.bounds.size.width - 32, 360);
    CGFloat textX = 16 + PLATE_SIDE + 12;
    CGFloat textWidth = MAX(1, width - textX - 16);
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 84)];
    plate.layer.shadowColor = [UIColor blackColor].CGColor;
    plate.layer.shadowOpacity = 0.28f;
    plate.layer.shadowRadius = 14;
    plate.layer.shadowOffset = CGSizeMake(0, 4);
    UIImage *badge = mark == ExteriaMarkM3Designer ? [ExteriaCustomEmoji imageForDocument:EXTERIA_M3_DESIGNER_DOCUMENT] :
        mark == ExteriaMarkFlawSeer ? [ExteriaCustomEmoji imageForDocument:EXTERIA_FLAW_SEER_DOCUMENT] : mark == ExteriaMarkVideoFix ? [ExteriaCustomEmoji imageForDocument:EXTERIA_VIDEO_FIX_DOCUMENT] : mark == ExteriaMarkManager ? [ExteriaCustomEmoji imageForDocument:EXTERIA_MANAGER_DOCUMENT] : mark == ExteriaMarkOfficialTester ? [ExteriaCustomEmoji imageForDocument:EXTERIA_OFFICIAL_TESTER_DOCUMENT] : mark == ExteriaMarkBugHunter ? [ExteriaCustomEmoji imageForDocument:EXTERIA_BUG_HUNTER_DOCUMENT] : mark == ExteriaMarkPromotion ? [ExteriaCustomEmoji imageForDocument:EXTERIA_PROMOTION_DOCUMENT] :
        [UIImage imageWithContentsOfFile:[[NSBundle mainBundle] pathForResource:mark == ExteriaMarkTester ? @"badge_tester" : (mark == ExteriaMarkSenko ? @"badge_senko" : (mark == ExteriaMarkLead ? @"badge_lead" : @"badge_developer")) ofType:@"png"]];
    UIImageView *hammer = [[[UIImageView alloc] initWithImage:badge] autorelease];
    hammer.contentMode = UIViewContentModeScaleAspectFit;
    [plate addSubview:hammer];
    ExteriaEmojiLabel *who = [[[ExteriaEmojiLabel alloc] init] autorelease];
    who.font = ExteriaFontSemibold(17);
    who.textColor = ExteriaColorTitle();
    who.dropsUndrawable = YES;
    /* the elite testers wear their own nickname on the plate */
    who.text = name.length ? name : NSLocalizedString(@"developer.someone", nil);
    who.frame = CGRectMake(textX, 17, textWidth, 22);
    [plate addSubview:who];
    UILabel *what = [[[UILabel alloc] init] autorelease];
    what.backgroundColor = [UIColor clearColor];
    what.font = ExteriaFontRegular(14);
    what.textColor = ExteriaColorSecondary();
    what.numberOfLines = 0;
    what.lineBreakMode = UILineBreakModeWordWrap;
    what.text = mark == ExteriaMarkM3Designer ? NSLocalizedString(@"developer.m3_designer", nil) :
        mark == ExteriaMarkFlawSeer ? ExteriaFlawSeerNotice(userId) : NSLocalizedString(mark == ExteriaMarkVideoFix ? @"developer.videofix" : mark == ExteriaMarkManager ? @"developer.manager" : mark == ExteriaMarkOfficialTester ? @"developer.official_tester" : mark == ExteriaMarkBugHunter ? @"developer.bug_hunter.notice" : (mark == ExteriaMarkPromotion ? @"developer.promotion" : (mark == ExteriaMarkTester ? @"developer.tester" : (mark == ExteriaMarkSenko ? @"developer.senko" : (mark == ExteriaMarkLead ? @"developer.lead" : @"developer.notice")))), nil);
    CGFloat textHeight = MAX(34, ceil([what sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height));
    CGFloat height = MAX(84, 41 + textHeight + 9);
    what.frame = CGRectMake(textX, 41, textWidth, textHeight);
    [plate addSubview:what];
    plate.bounds = CGRectMake(0, 0, width, height);
    ExteriaPopupSurface(plate, 20, ExteriaColorCard());
    ExteriaSetShadowPath(plate, 20);
    hammer.frame = CGRectMake(16, (height - PLATE_SIDE) / 2, PLATE_SIDE, PLATE_SIDE);
    CGFloat top = ExteriaStatusBarHeight() + 10;
    plate.center = CGPointMake(CGRectGetMidX(window.bounds), top + height / 2);
    plate.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [plate addGestureRecognizer:[[[UITapGestureRecognizer alloc] initWithTarget:[ExteriaDeveloperPlateTarget class] action:@selector(tapped:)] autorelease]];
    [window addSubview:plate];
    ExteriaPlate = plate;
    [plate layoutIfNeeded];
    /* fading a visual effect view's parent interrupts the live blur on ios 8 */
    BOOL apple = ExteriaThemeIsApple();
    if (!apple) plate.alpha = 0;
    plate.transform = CGAffineTransformMakeTranslation(0, apple ? -top - height : -24);
    ExteriaCacheForMotion(plate);
    [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        plate.alpha = 1;
        plate.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        (void)finished;
        if (ExteriaPlate == plate) ExteriaUncacheAfterMotion(plate);
    }];
    [[ExteriaDeveloperPlateTarget class] performSelector:@selector(hide) withObject:nil afterDelay:PLATE_SECONDS];
}
