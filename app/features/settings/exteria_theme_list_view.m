#import "exteria_theme_list_view.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_theme.h"
#import "exteria_imported_theme.h"
#import "exteria_wallpaper.h"
#import "exteria_blur.h"
#import "exteria_symbol.h"
#import "exteria_alert.h"

#define CARD_WIDTH 96.0
#define CARD_HEIGHT 132.0
#define CARD_GAP 12.0
#define CARD_RADIUS 14.0
#define LABEL_HEIGHT 34.0
#define SIDE_PAD 16.0
#define TOP_PAD 14.0
#define RING 3.0
/* the scrolling area stops this far from the edges of the rounded list, so a card that slides out is cut inside the corner and never shows beside it */
#define EDGE 8.0

@interface ExteriaThemeCard : UIControl {
    BOOL _classic;
    BOOL _dark;
    BOOL _oled;
    BOOL _apple;
}
- (id)initWithClassic:(BOOL)classic dark:(BOOL)dark oled:(BOOL)oled apple:(BOOL)apple;
@property (nonatomic, readonly) BOOL classic;
@property (nonatomic, readonly) BOOL dark;
@property (nonatomic, readonly) BOOL oled;
@property (nonatomic, readonly) BOOL apple;
@end

@implementation ExteriaThemeCard

@synthesize classic = _classic;
@synthesize dark = _dark;
@synthesize oled = _oled;
@synthesize apple = _apple;

static UIView *ExteriaThemeBubble(UIView *host, UIColor *color, CGRect frame, CGFloat radius) {
    UIView *bubble = [[[UIView alloc] initWithFrame:frame] autorelease];
    bubble.backgroundColor = color;
    bubble.layer.cornerRadius = radius;
    bubble.userInteractionEnabled = NO;
    [host addSubview:bubble];
    return bubble;
}

- (id)initWithClassic:(BOOL)classic dark:(BOOL)dark oled:(BOOL)oled apple:(BOOL)apple {
    self = [super initWithFrame:CGRectMake(0, 0, CARD_WIDTH, CARD_HEIGHT + LABEL_HEIGHT)];
    if (!self) return nil;
    _classic = classic;
    _dark = dark;
    _oled = oled;
    _apple = apple;
    UIView *picture = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, CARD_WIDTH, CARD_HEIGHT)] autorelease];
    picture.layer.cornerRadius = CARD_RADIUS;
    picture.layer.masksToBounds = YES;
    /* the picture of a card never changes, so it is clipped once and moves with the list as a texture */
    picture.layer.shouldRasterize = YES;
    picture.layer.rasterizationScale = [UIScreen mainScreen].scale;
    picture.userInteractionEnabled = NO;
    picture.tag = 1;
    [self addSubview:picture];
    UIImageView *wallpaper = [[[UIImageView alloc] initWithFrame:picture.bounds] autorelease];
    ExteriaImportedThemeSuspend(YES);
    if (apple) ExteriaApplyAppleWallpaper(wallpaper, dark);
    else ExteriaApplyWallpaperStyle(wallpaper, classic, dark);
    if (oled) { wallpaper.image = nil; wallpaper.backgroundColor = [UIColor blackColor]; }
    [picture addSubview:wallpaper];
    UIColor *incoming = nil, *outgoing = nil;
    ExteriaThemePreviewColors(classic, dark, &incoming, &outgoing, NULL, NULL);
    if (apple) {
        incoming = dark ? [UIColor colorWithRed:0.11 green:0.15 blue:0.20 alpha:1] : [UIColor whiteColor];
        outgoing = dark ? [UIColor colorWithRed:0.17 green:0.32 blue:0.48 alpha:1] : [UIColor colorWithRed:0.88 green:1 blue:0.78 alpha:1];
    }
    if (oled) incoming = [UIColor colorWithWhite:0.125 alpha:1];
    /* two bubbles of the theme: theirs on the left, ours on the right, and a shorter reply under them */
    ExteriaThemeBubble(picture, incoming, CGRectMake(10, 18, 58, 26), 11);
    ExteriaThemeBubble(picture, outgoing, CGRectMake(CARD_WIDTH - 10 - 62, 52, 62, 26), 11);
    ExteriaThemeBubble(picture, incoming, CGRectMake(10, 86, 44, 22), 10);
    ExteriaImportedThemeSuspend(NO);
    if (classic && !ExteriaClassicThemeAvailable()) {
        UIView *blur = ExteriaBlurBackdrop(picture, picture.bounds);
        blur.alpha = 0.65;
        blur.userInteractionEnabled = NO;
        if (blur) [picture addSubview:blur];
        UIImageView *lock = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(ExteriaSymbolLock, 24, [UIColor whiteColor])] autorelease];
        lock.frame = CGRectMake((CARD_WIDTH - 24) / 2, (CARD_HEIGHT - 24) / 2, 24, 24);
        [picture addSubview:lock];
    }
    UILabel *name = [[[UILabel alloc] initWithFrame:CGRectMake(-6, CARD_HEIGHT + 4, CARD_WIDTH + 12, LABEL_HEIGHT - 4)] autorelease];
    name.backgroundColor = [UIColor clearColor];
    name.textAlignment = ExteriaTextAlignmentCenter;
    name.numberOfLines = 2;
    name.font = ExteriaFontMedium(12);
    name.tag = 2;
    name.text = oled ? NSLocalizedString(@"chatset.theme.oled", nil) : [NSString stringWithFormat:@"%@\n%@", NSLocalizedString(apple ? @"chatset.theme.apple" : classic ? @"chatset.theme.classic" : @"chatset.theme.modern", nil),
                 NSLocalizedString(dark ? @"chatset.theme.night.short" : @"chatset.theme.day.short", nil)];
    [self addSubview:name];
    self.accessibilityLabel = [name.text stringByReplacingOccurrencesOfString:@"\n" withString:@", "];
    return self;
}

/* the ring stands outside the picture, so a chosen card is the same size as the others */
- (void)showSelected:(BOOL)selected {
    UIView *picture = [self viewWithTag:1];
    picture.layer.borderWidth = selected ? RING : 0;
    picture.layer.borderColor = ExteriaColorAccent().CGColor;
    UILabel *name = (UILabel *)[self viewWithTag:2];
    name.textColor = selected ? ExteriaColorAccent() : ExteriaColorSecondary();
    self.accessibilityTraits = selected ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.7 : 1;
}

@end

@interface ExteriaThemeListView () {
    UIScrollView *_scroll;
    CALayer *_join;
    NSMutableArray *_cards;
    void (^_chooseHandler)(BOOL classic, BOOL dark, BOOL oled, BOOL apple);
    CGPoint _tapPoint;
}
@end

@implementation ExteriaThemeListView

@synthesize chooseHandler = _chooseHandler;
@synthesize tapPoint = _tapPoint;

+ (CGFloat)height {
    return TOP_PAD + CARD_HEIGHT + LABEL_HEIGHT + TOP_PAD;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = ExteriaColorCard();
    /* the list scrolls, and a clip to rounded corners over scrolling content is drawn again at every frame; the cards stop short of the corners instead */
    self.layer.cornerRadius = 22;
    if (ExteriaThemeIsApple()) {
        /* the import row continues the card below the carousel */
        _join = [CALayer layer];
        _join.backgroundColor = self.backgroundColor.CGColor;
        [self.layer addSublayer:_join];
    }
    _scroll = [[UIScrollView alloc] init];
    _scroll.showsHorizontalScrollIndicator = NO;
    [self addSubview:_scroll];
    _cards = [[NSMutableArray alloc] init];
    /* modern by day and by night, then classic by day and by night */
    static const BOOL styles[][4] = {
        {NO, NO, NO, NO}, {NO, YES, NO, NO}, {NO, YES, YES, NO},
        {NO, NO, NO, YES}, {NO, YES, NO, YES}, {YES, NO, NO, NO}, {YES, YES, NO, NO}
    };
    for (NSUInteger i = 0; i < sizeof(styles) / sizeof(styles[0]); ++i) {
        ExteriaThemeCard *card = [[[ExteriaThemeCard alloc] initWithClassic:styles[i][0] dark:styles[i][1] oled:styles[i][2] apple:styles[i][3]] autorelease];
        [card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_scroll addSubview:card];
        [_cards addObject:card];
    }
    [self refreshSelection];
    return self;
}

- (void)dealloc {
    [_scroll release];
    [_cards release];
    [_chooseHandler release];
    [super dealloc];
}

- (void)refreshSelection {
    for (ExteriaThemeCard *card in _cards) [card showSelected:card.classic == ExteriaThemeIsClassic() && card.dark == ExteriaThemeIsDark() && card.oled == ExteriaThemeIsOLED() && card.apple == ExteriaThemeIsApple() && (card.apple || card.classic || !ExteriaImportedThemeSelected(card.dark))];
}

- (void)cardTapped:(ExteriaThemeCard *)card {
    if (card.classic && !ExteriaClassicThemeAvailable()) {
        ExteriaShowAlert(nil, NSLocalizedString(@"chatset.theme.classic.unavailable", nil),
                         [NSArray arrayWithObject:NSLocalizedString(@"notice.ok", nil)], 0, NO, nil);
        return;
    }
    if (card.classic == ExteriaThemeIsClassic() && card.dark == ExteriaThemeIsDark() && card.oled == ExteriaThemeIsOLED() && card.apple == ExteriaThemeIsApple() && (card.apple || card.classic || !ExteriaImportedThemeSelected(card.dark))) return;
    _tapPoint = [card.superview convertPoint:card.center toView:nil];
    if (_chooseHandler) _chooseHandler(card.classic, card.dark, card.oled, card.apple);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _join.frame = CGRectMake(0, self.bounds.size.height - 22, self.bounds.size.width, 22);
    [CATransaction commit];
    _scroll.frame = CGRectInset(self.bounds, EDGE, 0);
    CGFloat x = SIDE_PAD - EDGE;
    for (ExteriaThemeCard *card in _cards) {
        card.frame = CGRectMake(x, TOP_PAD, CARD_WIDTH, CARD_HEIGHT + LABEL_HEIGHT);
        x += CARD_WIDTH + CARD_GAP;
    }
    _scroll.contentSize = CGSizeMake(x - CARD_GAP + SIDE_PAD - EDGE, self.bounds.size.height);
}

@end
