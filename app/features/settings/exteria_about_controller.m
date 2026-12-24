#import "exteria_ayu_controller.h"
#import "exteria_about_controller.h"
#import "exteria_general_settings_controller.h"
#import "exteria_more_settings_controller.h"
#import "exteria_plugins_controller.h"
#import "exteria_link_router.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_chat_extras_controller.h"
#import "exteria_developers.h"
#import "exteria_developer_settings.h"
#import "exteria_alert.h"
#import "exteria_classic_chrome.h"
#import "exteria_gift_screen.h"
#import "exteria_custom_emoji.h"
#import "exteria_pill_tabs_view.h"
#import "exteria_platform.h"
#import "exteria_shape.h"
#import "exteria_person.h"
#import "exteria_session_bots.h"
#import "exteria_settings_pages.h"
#import "exteria_string_drawing.h"
#import "exteria_team_picture.h"
#import "exteria_theme.h"
#import "exteria_weak_reference.h"

#define ICON_SIDE 88.0
#define HEADER_HEIGHT 196.0
#define PILL_HEIGHT 20.0
#define PERSON_TILE 36.0
#define LEAD_TILE 42.0

static NSString *const ExteriaChannelAddress = @"https://t.me/sqmrakdev";
static NSString *const ExteriaSourceAddress = @"https://github.com/sqmrak/exteria";

typedef struct {
    long long userId;
    NSString *role;
    /* the outline of the picture: a circle pressed in by lobes dents of the given depth, as the shapes of the material 3 expressive set are */
    int lobes;
    CGFloat depth;
    /* the app this person made, with the picture of its icon, or nil */
    NSString *app;
    NSString *appIcon;
} ExteriaCredit;

static const ExteriaCredit ExteriaCredits[] = {
    {8202789099LL, @"about.lead", 9, 0.10, @"Senko", @"app_senko"},
    {5435278149LL, @"about.backend", 4, 0.14, @"LegacyGram", @"app_legacygram"},
    {8510741400LL, @"about.frontend", 8, 0.16, @"MintAI", @"app_mintai"},
    {588487063LL, @"about.backend", 12, 0.08, @"TeleGloss", @"app_telegloss"},
    {8796163695LL, @"about.backend", 5, 0.12, @"Twelve", @"app_twelve"},
    {5191291829LL, @"about.frontend", 6, 0.14, @"iChatter", @"app_ichatter"},
    {5390055485LL, @"about.frontend", 7, 0.12, @"iKlassika", @"app_iklassika"},
    {6233584668LL, @"about.backend", 10, 0.10, @"FlowGram", @"app_flowgram"},
};

/* the slice the running code was built for, which is what the version line shows */
static NSString *ExteriaSliceName(void) {
#if defined(__arm64__)
    return @"arm64";
#elif defined(__arm__)
    return @"armv7";
#else
    return @"host";
#endif
}

/* the picture drawn inside a wavy circle (a plain circle with no depth: the classic style has no wavy shapes), r = R (1 - depth / 2 + depth / 2 cos(lobes angle)), so the outline touches the square at every lobe */
static UIImage *ExteriaShapedPicture(UIImage *source, int lobes, CGFloat depth, CGFloat side) {
    if (!source) return nil;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
    CGFloat radius = side / 2;
    UIBezierPath *outline = [UIBezierPath bezierPath];
    const int steps = 180;
    for (int i = 0; i <= steps; ++i) {
        CGFloat angle = (CGFloat)i * 2 * (CGFloat)M_PI / steps;
        CGFloat reach = radius * (1 - depth / 2 + depth / 2 * cos(lobes * angle));
        CGPoint point = CGPointMake(radius + reach * cos(angle), radius + reach * sin(angle));
        if (i == 0) [outline moveToPoint:point];
        else [outline addLineToPoint:point];
    }
    [outline closePath];
    [outline addClip];
    [source drawInRect:CGRectMake(0, 0, side, side)];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

/* the people that were loaded in this run, with the time, so a page opened again does not ask the server for all of them once more */
static NSMutableDictionary *ExteriaTeamPeopleMemory(void) {
    static NSMutableDictionary *people;
    if (!people) people = [[NSMutableDictionary alloc] init];
    return people;
}
#define TEAM_PERSON_FRESH_SECONDS 900.0

/* the wavy picture of a person, made once for a source picture and kept with it: the source is held, so its address cannot come back for another picture */
static UIImage *ExteriaCachedShapedPicture(NSNumber *identifier, UIImage *source, int lobes, CGFloat depth, CGFloat side) {
    static NSCache *cache;
    if (!cache) {
        cache = [[NSCache alloc] init];
        cache.countLimit = 64;
    }
    NSString *key = [NSString stringWithFormat:@"%@/%d/%g/%g", identifier, lobes, (double)depth, (double)side];
    NSArray *kept = [cache objectForKey:key];
    if (kept && [kept objectAtIndex:0] == source) return [kept objectAtIndex:1];
    UIImage *shaped = ExteriaShapedPicture(source, lobes, depth, side);
    if (shaped) [cache setObject:[NSArray arrayWithObjects:source, shaped, nil] forKey:key];
    return shaped;
}

static UIImage *ExteriaBundledPicture(NSString *name) {
    static NSMutableDictionary *kept;
    if (!kept) kept = [[NSMutableDictionary alloc] init];
    UIImage *cached = [kept objectForKey:name];
    if (cached) return cached;
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"png"];
    UIImage *image = path ? [UIImage imageWithContentsOfFile:path] : nil;
    if (!image) NSLog(@"exteria: about picture %@ is missing from the bundle", name);
    else [kept setObject:image forKey:name];
    return image;
}

/* the picture a person stands behind until the server's one arrives: a colored square with the first letter of the name, drawn here, since no picture of a person
   is kept in the app */
static UIImage *ExteriaInitialPicture(NSString *name, CGFloat side) {
    static NSMutableDictionary *kept;
    if (!kept) kept = [[NSMutableDictionary alloc] init];
    NSString *key = [NSString stringWithFormat:@"%@/%g", name, (double)side];
    UIImage *cached = [kept objectForKey:key];
    if (cached) return cached;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGFloat hue = (CGFloat)(name.hash % 360) / 360;
    [[UIColor colorWithHue:hue saturation:0.45 brightness:0.78 alpha:1] setFill];
    CGContextFillRect(context, CGRectMake(0, 0, side, side));
    NSString *letter = name.length ? [[name substringToIndex:1] uppercaseString] : @"?";
    UIFont *font = ExteriaFontBold(side * 0.5);
    [[UIColor whiteColor] set];
    CGSize size = ExteriaStringSize(letter, font);
    ExteriaDrawStringIn(letter, font, CGRectMake(0, (side - size.height) / 2, side, size.height), ExteriaStringTailTruncate, ExteriaTextAlignmentCenter);
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (image) [kept setObject:image forKey:key];
    return image;
}

/* the icon of the app in a circle */
static UIImage *ExteriaRoundIcon(CGFloat side) {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"Icon-83.5@2x" ofType:@"png"];
    UIImage *source = path ? [UIImage imageWithContentsOfFile:path] : nil;
    if (!source) return ExteriaSettingsMarkTile(side);
    /* the classic style sets the icon in a chrome rim, as the logo of the QR code is */
    if (ExteriaThemeIsClassic()) return ExteriaClassicMetalDisc(source, side);
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, side, side)] addClip];
    [source drawInRect:CGRectMake(0, 0, side, side)];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

@interface ExteriaCreditView : UIControl {
    UIImageView *_picture;
    UILabel *_name;
    UILabel *_role;
    UILabel *_made;
    UIImageView *_appIcon;
    NSMutableArray *_marks;
    long long _userId;
    CAShapeLayer *_morphMask;
    UIRectCorner _corners;
}
@property (nonatomic, assign) long long userId;
@property (nonatomic, assign) UIRectCorner corners;
/* the picture of the lead takes the outlines of the Material shapes one after another, as the power button of Shiro does: it holds one, springs into the next and turns slowly;
   picture is the square one, not cut to any shape */
- (void)morphPicture:(UIImage *)picture;
- (id)initWithName:(NSString *)name role:(NSString *)role made:(NSString *)made picture:(UIImage *)picture appIcon:(UIImage *)icon marks:(NSUInteger)marks;
@end

@implementation ExteriaCreditView
@synthesize userId = _userId;
@synthesize corners = _corners;

- (id)initWithName:(NSString *)name role:(NSString *)role made:(NSString *)made picture:(UIImage *)picture appIcon:(UIImage *)icon marks:(NSUInteger)marks {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    _corners = UIRectCornerAllCorners;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = role.length ? [NSString stringWithFormat:@"@%@, %@", name, role] : [@"@" stringByAppendingString:name];
    _picture = [[UIImageView alloc] initWithImage:picture];
    _picture.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_picture];
    _name = [[UILabel alloc] init];
    _name.backgroundColor = [UIColor clearColor];
    _name.font = ExteriaFontSemibold(16);
    _name.textColor = ExteriaColorTitle();
    _name.text = [@"@" stringByAppendingString:name];
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumFontSize = 10;
    [self addSubview:_name];
    _role = [[UILabel alloc] init];
    _role.backgroundColor = [UIColor clearColor];
    _role.font = ExteriaFontRegular(13);
    _role.textColor = ExteriaColorSecondary();
    _role.text = role;
    [self addSubview:_role];
    _made = [[UILabel alloc] init];
    _made.backgroundColor = [UIColor clearColor];
    _made.font = ExteriaFontRegular(13);
    _made.textColor = ExteriaColorAccent();
    _made.text = made;
    [self addSubview:_made];
    _appIcon = [[UIImageView alloc] initWithImage:icon];
    _appIcon.contentMode = UIViewContentModeScaleAspectFit;
    _appIcon.layer.cornerRadius = 5;
    _appIcon.clipsToBounds = YES;
    [self addSubview:_appIcon];
    _marks = [[NSMutableArray alloc] init];
    const NSUInteger bits[] = {ExteriaMarkDeveloper, ExteriaMarkLead, ExteriaMarkSenko, ExteriaMarkM3Designer, ExteriaMarkOfficialTester, ExteriaMarkBugHunter, ExteriaMarkFlawSeer, ExteriaMarkManager, ExteriaMarkPromotion};
    const long long documents[] = {EXTERIA_DEVELOPER_DOCUMENT, EXTERIA_LEAD_DOCUMENT, EXTERIA_SENKO_DOCUMENT, EXTERIA_M3_DESIGNER_DOCUMENT, EXTERIA_OFFICIAL_TESTER_DOCUMENT, EXTERIA_BUG_HUNTER_DOCUMENT, EXTERIA_FLAW_SEER_DOCUMENT, EXTERIA_MANAGER_DOCUMENT, EXTERIA_PROMOTION_DOCUMENT};
    for (NSUInteger i = 0; i < sizeof(bits) / sizeof(bits[0]); ++i) {
        if (!(marks & bits[i])) continue;
        UIImage *image = [ExteriaCustomEmoji imageForDocument:documents[i]];
        if (!image) continue;
        UIImageView *badge = [[[UIImageView alloc] initWithImage:image] autorelease];
        badge.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:badge];
        [_marks addObject:badge];
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGFloat radius = ExteriaThemeIsApple() ? 20 : 12;
    [ExteriaColorCard() setFill];
    if (ExteriaThemeIsClassic() || !_corners) UIRectFill(self.bounds);
    else [[UIBezierPath bezierPathWithRoundedRect:self.bounds byRoundingCorners:_corners cornerRadii:CGSizeMake(radius, radius)] fill];
    if (!ExteriaThemeIsClassic() && !(_corners & UIRectCornerBottomLeft)) {
        CGFloat pixel = 1 / [UIScreen mainScreen].scale;
        CGFloat left = 12 + LEAD_TILE + 10;
        [ExteriaColorHairline() setFill];
        UIRectFill(CGRectMake(left, self.bounds.size.height - pixel, MAX(0, self.bounds.size.width - left), pixel));
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    _picture.frame = CGRectMake(12, (height - LEAD_TILE) / 2, LEAD_TILE, LEAD_TILE);
    CGFloat right = width - 12;
    _appIcon.frame = CGRectMake(right - 26, (height - 26) / 2, 26, 26);
    if (_appIcon.image) right -= 34;
    CGFloat badges = _marks.count * 20;
    CGFloat left = 12 + LEAD_TILE + 10;
    CGFloat titleWidth = MAX(0, right - left - badges - 4);
    CGFloat measured = ceil(ExteriaStringSize(_name.text, _name.font).width);
    _name.frame = CGRectMake(left, _role.text.length ? (_made.text.length ? 9 : 11) : (height - 22) / 2, MIN(titleWidth, measured), 22);
    CGFloat x = CGRectGetMaxX(_name.frame) + 4;
    for (UIImageView *badge in _marks) {
        badge.frame = CGRectMake(x, _name.frame.origin.y + 2, 18, 18);
        x += 20;
    }
    _role.frame = CGRectMake(left, CGRectGetMaxY(_name.frame), MAX(0, right - left), 18);
    _made.frame = CGRectMake(left, CGRectGetMaxY(_role.frame), MAX(0, right - left), 18);
}

/* the shapes the picture passes through; they are the ones with 240 points, because core animation only interpolates two paths that are built the same way */
static const ExteriaShape ExteriaMorphShapes[] = {ExteriaShapeCookie, ExteriaShapeFlower, ExteriaShapeClover, ExteriaShapeSunny, ExteriaShapeBurst};
#define MORPH_COUNT (sizeof(ExteriaMorphShapes) / sizeof(ExteriaMorphShapes[0]))
#define MORPH_HOLD 1.45
#define MORPH_MOVE 0.55
#define MORPH_TURN 14.0
static NSString *const ExteriaMorphPathKey = @"about.morph";
static NSString *const ExteriaMorphTurnKey = @"about.turn";

- (CGPathRef)morphOutline:(size_t)index {
    return ExteriaShapePath(ExteriaMorphShapes[index % MORPH_COUNT], CGRectMake(0, 0, LEAD_TILE, LEAD_TILE), 0).CGPath;
}

- (void)morphPicture:(UIImage *)picture {
    _picture.image = picture;
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    if (!_morphMask) {
        _morphMask = [[CAShapeLayer layer] retain];
        _morphMask.frame = CGRectMake(0, 0, LEAD_TILE, LEAD_TILE);
        _picture.layer.mask = _morphMask;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(syncMorph) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    _morphMask.path = [self morphOutline:0];
    [self syncMorph];
}

/* core animation drops running animations while the app is in the background, so they are put back when the view comes on a screen and when the app returns */
- (void)syncMorph {
    if (!_morphMask) return;
    if (!self.window || ExteriaReduceMotionEnabled()) {
        [_morphMask removeAnimationForKey:ExteriaMorphPathKey];
        [_morphMask removeAnimationForKey:ExteriaMorphTurnKey];
        return;
    }
    if ([_morphMask animationForKey:ExteriaMorphPathKey]) return;
    /* one hold and one spring into the next shape for each of the shapes, round to the first again */
    CFTimeInterval period = MORPH_HOLD + MORPH_MOVE, total = period * MORPH_COUNT;
    NSMutableArray *values = [NSMutableArray array], *times = [NSMutableArray array], *easing = [NSMutableArray array];
    CAMediaTimingFunction *spring = [CAMediaTimingFunction functionWithControlPoints:0.34f:1.45f:0.64f:1.0f];
    CAMediaTimingFunction *linear = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    for (size_t i = 0; i < MORPH_COUNT; ++i) {
        [values addObject:(id)[self morphOutline:i]];
        [times addObject:[NSNumber numberWithDouble:period * i / total]];
        [values addObject:(id)[self morphOutline:i]];
        [times addObject:[NSNumber numberWithDouble:(period * i + MORPH_HOLD) / total]];
        [easing addObject:linear];
        [easing addObject:spring];
    }
    [values addObject:(id)[self morphOutline:0]];
    [times addObject:[NSNumber numberWithDouble:1]];
    CAKeyframeAnimation *morph = [CAKeyframeAnimation animationWithKeyPath:@"path"];
    morph.values = values;
    morph.keyTimes = times;
    morph.timingFunctions = easing;
    morph.duration = total;
    morph.repeatCount = HUGE_VALF;
    /* the phase follows the clock, so the page made again at the arrival of a name or a photo carries on where the shape was, and not from the first one */
    morph.timeOffset = fmod(CACurrentMediaTime(), total);
    [_morphMask addAnimation:morph forKey:ExteriaMorphPathKey];
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.fromValue = [NSNumber numberWithDouble:0];
    turn.toValue = [NSNumber numberWithDouble:M_PI * 2];
    turn.duration = MORPH_TURN;
    turn.repeatCount = HUGE_VALF;
    turn.timingFunction = linear;
    turn.timeOffset = fmod(CACurrentMediaTime(), MORPH_TURN);
    [_morphMask addAnimation:turn forKey:ExteriaMorphTurnKey];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self syncMorph];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_morphMask release];
    [_picture release];
    [_name release];
    [_role release];
    [_made release];
    [_appIcon release];
    [_marks release];
    [super dealloc];
}
@end

@interface ExteriaAboutController () {
    ExteriaSession *_session;
    ExteriaAvatarCache *_avatars;
    ExteriaWeakReference *_weak;
    /* photos and people by their stable account id */
    NSMutableDictionary *_fresh;
    NSMutableDictionary *_people;
    NSMutableSet *_requested;
    NSUInteger _teamTab;
    /* presses of the lead's picture in a row; the fifth opens the developer settings */
    NSUInteger _leadTaps;
    BOOL _rebuildScheduled;
    NSTimeInterval _leadTapTime;
}
@end

@implementation ExteriaAboutController

- (id)initWithSession:(ExteriaSession *)session avatars:(ExteriaAvatarCache *)avatars {
    self = [super init];
    if (!self) return nil;
    _session = [session retain];
    _avatars = [avatars retain];
    _fresh = [[NSMutableDictionary alloc] init];
    _people = [[NSMutableDictionary alloc] init];
    _requested = [[NSMutableSet alloc] init];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.pageTitle = NSLocalizedString(@"settings.exteria", nil);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(developerModeChanged:) name:ExteriaDeveloperModeDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_weak clear];
    [_weak release];
    [_fresh release];
    [_people release];
    [_requested release];
    [_avatars release];
    [_session release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self rebuild];
    [self fetchPhotos];
}

/* the id stays with the account when its username changes */
- (void)fetchPhotos {
    NSMutableArray *ids = [NSMutableArray array];
    for (size_t i = 0; i < sizeof(ExteriaCredits) / sizeof(ExteriaCredits[0]); ++i)
        [ids addObject:[NSNumber numberWithLongLong:ExteriaCredits[i].userId]];
    if (_teamTab == 1) [ids addObjectsFromArray:ExteriaOfficialTesterIds()];
    for (NSNumber *identifier in ids) {
        if ([_requested containsObject:identifier]) continue;
        [_requested addObject:identifier];
        /* a person loaded a moment ago is taken as it was, with the picture kept for it */
        NSDictionary *held = [ExteriaTeamPeopleMemory() objectForKey:identifier];
        if (held && -[[held objectForKey:@"date"] timeIntervalSinceNow] < TEAM_PERSON_FRESH_SECONDS) {
            [_people setObject:[held objectForKey:@"person"] forKey:identifier];
            continue;
        }
        ExteriaWeakReference *weak = _weak;
        ExteriaLoadTeamPerson(_session, identifier.longLongValue, ^(ExteriaPerson *person, NSString *error) {
            ExteriaAboutController *me = weak.target;
            if (!me) return;
            if (!person) {
                NSLog(@"exteria: team user %@ could not be loaded: %@", identifier, error);
                return;
            }
            [ExteriaTeamPeopleMemory() setObject:[NSDictionary dictionaryWithObjectsAndKeys:person, @"person", [NSDate date], @"date", nil] forKey:identifier];
            [me->_people setObject:person forKey:identifier];
            [me scheduleRebuild];
            if (!person.photo) return;
            [me->_avatars loadImageForPhoto:person.photo completion:^(UIImage *image) {
                if (!image) return;
                /* kept even when the page is gone: the next one opens with it */
                ExteriaKeepTeamImage(identifier, image);
                ExteriaAboutController *again = weak.target;
                if (!again) return;
                [again->_fresh setObject:image forKey:identifier];
                [again scheduleRebuild];
            }];
        });
    }
    [self scheduleRebuild];
}

/* the names and the photos arrive one by one, and a page of the whole team was built again at each; one build after a short wait takes them all */
- (void)scheduleRebuild {
    if (_rebuildScheduled) return;
    _rebuildScheduled = YES;
    [self performSelector:@selector(runScheduledRebuild) withObject:nil afterDelay:0.12];
}

- (void)runScheduledRebuild {
    _rebuildScheduled = NO;
    [self rebuildSections];
}

- (void)themeDidChange {
    [self rebuild];
}

- (UIViewController *)controllerAfterThemeChange {
    return [[[ExteriaAboutController alloc] initWithSession:_session avatars:_avatars] autorelease];
}

#pragma mark header

- (UIView *)makeHeader {
    CGFloat width = self.view.bounds.size.width;
    UIView *header = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, HEADER_HEIGHT)] autorelease];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIImageView *icon = [[[UIImageView alloc] initWithImage:ExteriaRoundIcon(ICON_SIDE)] autorelease];
    icon.frame = CGRectMake(0, 24, ICON_SIDE, ICON_SIDE);
    icon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    icon.center = CGPointMake(width / 2, icon.center.y);
    [header addSubview:icon];
    UILabel *name = [[[UILabel alloc] initWithFrame:CGRectMake(0, 24 + ICON_SIDE + 10, width, 30)] autorelease];
    name.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    name.backgroundColor = [UIColor clearColor];
    name.textAlignment = ExteriaTextAlignmentCenter;
    name.font = ExteriaFontBold(24);
    name.textColor = ExteriaColorTitle();
    name.text = NSLocalizedString(@"about.name", nil);
    [header addSubview:name];

    NSString *version = [@"v" stringByAppendingString:[[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @""];
    UILabel *versionLabel = [[[UILabel alloc] init] autorelease];
    versionLabel.backgroundColor = [UIColor clearColor];
    versionLabel.font = ExteriaFontRegular(15);
    versionLabel.textColor = ExteriaColorSecondary();
    versionLabel.text = version;
    UILabel *pill = [[[UILabel alloc] init] autorelease];
    pill.backgroundColor = [ExteriaColorAccent() colorWithAlphaComponent:0.18];
    pill.textColor = ExteriaColorAccent();
    pill.font = ExteriaFontSemibold(12);
    pill.textAlignment = ExteriaTextAlignmentCenter;
    pill.text = ExteriaSliceName();
    pill.layer.cornerRadius = PILL_HEIGHT / 2;
    pill.layer.masksToBounds = YES;
    /* the widths are the ones the labels themselves ask for: the measure of the string alone came out a point or two short, and the pill sat on the last letter */
    [versionLabel sizeToFit];
    [pill sizeToFit];
    CGFloat versionWidth = ceil(versionLabel.frame.size.width) + 2;
    CGFloat pillWidth = MAX(ceil(pill.frame.size.width), ceil(ExteriaStringSize(pill.text, pill.font).width)) + 18;
    CGFloat gap = 10;
    CGFloat y = CGRectGetMaxY(name.frame) + 4;
    /* the two stand in one view, which is the one that keeps to the middle: with a flexible margin on each, the header changing its width (a tablet turned upright) moved the version and
       the pill by different amounts, and the pill came to stand on the last letters of the version */
    CGFloat lineWidth = versionWidth + gap + pillWidth;
    UIView *line = [[[UIView alloc] initWithFrame:CGRectMake(floor((width - lineWidth) / 2), y, lineWidth, PILL_HEIGHT)] autorelease];
    line.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    versionLabel.frame = CGRectMake(0, 0, versionWidth, PILL_HEIGHT);
    pill.frame = CGRectMake(versionWidth + gap, 0, pillWidth, PILL_HEIGHT);
    [line addSubview:versionLabel];
    [line addSubview:pill];
    [header addSubview:line];
    return header;
}

#pragma mark rows

- (void)open:(NSString *)address {
    NSURL *url = [NSURL URLWithString:address];
    /* t.me addresses open as chats and profiles inside the app, through the main screen */
    if (url && ExteriaIsTelegramLink(url)) {
        [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaOpenLinkNotification object:self userInfo:[NSDictionary dictionaryWithObject:address forKey:@"url"]];
        return;
    }
    if (url && ![[UIApplication sharedApplication] openURL:url]) NSLog(@"exteria: the system did not open %@", address);
}

- (ExteriaSettingsRow *)categoryRow:(ExteriaSymbol)symbol tone:(ExteriaSettingsTone)tone key:(NSString *)key page:(UIViewController *(^)(void))page {
    ExteriaWeakReference *weak = _weak;
    NSString *title = NSLocalizedString(key, nil);
    return [ExteriaSettingsRow rowWithSymbol:symbol tone:tone title:title subtitle:nil value:nil tap:^{
        ExteriaAboutController *me = weak.target;
        if (me) [me.navigationController pushViewController:page() animated:YES];
    }];
}

- (ExteriaSettingsRow *)personRow:(const ExteriaCredit *)person {
    NSNumber *identifier = [NSNumber numberWithLongLong:person->userId];
    ExteriaPerson *known = [_people objectForKey:identifier];
    NSString *name = known.username.length ? known.username : ExteriaTeamUsername(person->userId);
    NSString *role = person->role ? NSLocalizedString(person->role, nil) : nil;
    BOOL lead = person == &ExteriaCredits[0];
    NSString *made = lead && person->app ? [NSString stringWithFormat:NSLocalizedString(@"about.made", nil), person->app] : nil;
    UIImage *picture = [_fresh objectForKey:identifier] ?: ExteriaStoredTeamImage(identifier) ?: ExteriaInitialPicture(name, 2 * LEAD_TILE);
    UIImage *icon = lead && person->appIcon ? ExteriaBundledPicture(person->appIcon) : nil;
    ExteriaCreditView *view = [[[ExteriaCreditView alloc] initWithName:name role:role made:made picture:ExteriaCachedShapedPicture(identifier, picture, ExteriaThemeIsClassic() ? 0 : person->lobes, ExteriaThemeIsClassic() ? 0 : person->depth, LEAD_TILE)
                                                                  appIcon:icon marks:ExteriaMarksOfId(person->userId)] autorelease];
    /* the lead's picture is not one wavy outline but all of the Material shapes in turn; the classic style has no such shapes */
    if (lead && !ExteriaThemeIsClassic()) [view morphPicture:picture];
    [view addTarget:self action:@selector(creditTapped:) forControlEvents:UIControlEventTouchUpInside];
    view.userId = person->userId;
    return [ExteriaSettingsRow viewRowWithView:view height:^CGFloat(CGFloat width) { (void)width; return made ? 80 : 62; }];
}

- (void)developerModeChanged:(NSNotification *)note {
    (void)note;
    [self rebuildSections];
}

/* the lead's row opens the profile after a short wait, which a second press in a row cancels: five presses are the way to the developer settings, and the
   profile is for the single one */
- (void)creditTapped:(ExteriaCreditView *)view {
    if (view.userId != EXTERIA_TEAM_LEAD_ID) {
        [self openCredit:view.userId];
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(openLead) object:nil];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - _leadTapTime > 1.5) _leadTaps = 0;
    _leadTapTime = now;
    if (++_leadTaps >= 5) {
        _leadTaps = 0;
        if (ExteriaDeveloperModeEnabled()) {
            ExteriaShowNotice(nil, NSLocalizedString(@"developer.already", nil));
            return;
        }
        ExteriaDeveloperModeSet(YES);
        [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaDeveloperModeDidChangeNotification object:nil];
        ExteriaShowNotice(nil, NSLocalizedString(@"developer.unlocked", nil));
        return;
    }
    [self performSelector:@selector(openLead) withObject:nil afterDelay:0.45];
}

- (void)openLead {
    [self openCredit:EXTERIA_TEAM_LEAD_ID];
}

- (void)openCredit:(long long)userId {
    ExteriaPerson *person = [_people objectForKey:[NSNumber numberWithLongLong:userId]];
    if (!person || !person.accessHash) {
        ExteriaGiftAlert(nil, NSLocalizedString(@"about.person.unavailable", nil));
        return;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaOpenTeamPersonNotification object:self
                                                      userInfo:[NSDictionary dictionaryWithObject:person forKey:@"person"]];
}

- (void)rebuild {
    self.headerView = [self makeHeader];
    [self rebuildSections];
}

- (void)rebuildSections {
    ExteriaWeakReference *weak = _weak;
    ExteriaSession *session = _session;

    NSArray *categories = [NSArray arrayWithObjects:
        [self categoryRow:ExteriaSymbolGear tone:ExteriaSettingsToneBlue key:@"about.main" page:^UIViewController *{
            return [[[ExteriaGeneralSettingsController alloc] init] autorelease];
        }],
        /* the theme and the dark mode live on this page, so it is the one category that has something in it */
        [self categoryRow:ExteriaSymbolBackground tone:ExteriaSettingsToneOrange key:@"about.look" page:^UIViewController *{
            return [[[ExteriaAppearanceSettingsController alloc] initWithSession:session] autorelease];
        }],
        [self categoryRow:ExteriaSymbolSettingsChat tone:ExteriaSettingsToneGreen key:@"about.chats" page:^UIViewController *{
            return [[[ExteriaChatExtrasController alloc] initWithSession:session] autorelease];
        }],
        [self categoryRow:ExteriaSymbolEyeSlash tone:ExteriaSettingsTonePurplePastel key:@"ayu.title" page:^UIViewController *{
            return [[[ExteriaAyuController alloc] initWithSession:session] autorelease];
        }],
        [self categoryRow:ExteriaSymbolApps tone:ExteriaSettingsToneCyan key:@"plugins.title" page:^UIViewController *{
            return [[[ExteriaPluginsController alloc] init] autorelease];
        }],
        [self categoryRow:ExteriaSymbolEllipsis tone:ExteriaSettingsToneGray key:@"about.more" page:^UIViewController *{
            return [[[ExteriaMoreSettingsController alloc] initWithSession:session] autorelease];
        }], nil];
    /* what only the developers see: a black tile with a hammer, after the others */
    if (ExteriaDeveloperModeEnabled()) {
        categories = [categories arrayByAddingObject:[self categoryRow:ExteriaSymbolHammer tone:ExteriaSettingsToneBlack key:@"developer.settings" page:^UIViewController *{
            return [[[ExteriaDeveloperSettingsController alloc] initWithSession:session] autorelease];
        }]];
    }

    ExteriaSettingsRow *channel = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolMegaphone tone:ExteriaSettingsToneRed title:NSLocalizedString(@"about.channel", nil)
                                                           subtitle:@"@sqmrakdev" value:nil tap:^{ [(ExteriaAboutController *)weak.target open:ExteriaChannelAddress]; }];
    ExteriaSettingsRow *source = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolExternalLink tone:ExteriaSettingsTonePurple title:NSLocalizedString(@"about.source", nil)
                                                          subtitle:[ExteriaSourceAddress substringFromIndex:[@"https://" length]] value:nil tap:^{ [(ExteriaAboutController *)weak.target open:ExteriaSourceAddress]; }];

    ExteriaPillTabsView *tabs = [[[ExteriaPillTabsView alloc] initWithTitles:[NSArray arrayWithObjects:NSLocalizedString(@"about.developers", nil), NSLocalizedString(@"about.testers", nil), nil]] autorelease];
    tabs.selectedIndex = _teamTab;
    tabs.changeHandler = ^(NSUInteger index) {
        ExteriaAboutController *me = weak.target;
        if (!me) return;
        me->_teamTab = index;
        [me rebuildSections];
        [me fetchPhotos];
    };
    NSMutableArray *people = [NSMutableArray array];
    if (_teamTab == 0) {
        for (size_t i = 1; i < sizeof(ExteriaCredits) / sizeof(ExteriaCredits[0]); ++i) [people addObject:[self personRow:&ExteriaCredits[i]]];
    } else {
        for (NSNumber *identifier in ExteriaOfficialTesterIds()) {
            ExteriaCredit tester = {identifier.longLongValue, nil, 8, 0.12, nil, nil};
            [people addObject:[self personRow:&tester]];
        }
    }

    for (NSUInteger i = 0; i < people.count; ++i) {
        ExteriaSettingsRow *row = [people objectAtIndex:i];
        UIRectCorner corners = 0;
        if (i == 0) corners |= UIRectCornerTopLeft | UIRectCornerTopRight;
        if (i + 1 == people.count) corners |= UIRectCornerBottomLeft | UIRectCornerBottomRight;
        ((ExteriaCreditView *)row.customView).corners = corners;
    }
    self.sections = [NSArray arrayWithObjects:
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"about.categories", nil) footer:nil rows:categories],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"about.links", nil) footer:nil rows:[NSArray arrayWithObjects:channel, source, nil]],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"about.team", nil) footer:nil rows:[NSArray arrayWithObject:[self personRow:&ExteriaCredits[0]]]],
        [ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:[NSArray arrayWithObject:[ExteriaSettingsRow viewRowWithView:tabs height:^CGFloat(CGFloat width) { (void)width; return 40; }]]],
        [ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:people], nil];
}

@end
