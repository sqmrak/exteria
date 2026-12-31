#import "exteria_tab_bar.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_avatar_view.h"
#import "exteria_lottie_view.h"
#import "exteria_weak_reference.h"
#import "exteria_animation.h"
#import "exteria_platform.h"
#import "exteria_pill_label.h"
#import "exteria_chat_settings.h"
#import "exteria_shape.h"
#import "exteria_theme.h"
#import "exteria_apple_surface.h"
#import "exteria_imported_theme.h"

#define TAB_BAR_HEIGHT 49.0
#define TAB_ICON_SIZE 26.0
#define TAB_BADGE_HEIGHT 18.0

/* the bar is opaque white, so the selected tab takes the accent and idle ones a quiet blue lilac */
static UIColor *ExteriaTabIdleColor(void) {
    if (ExteriaThemeIsClassic()) return ExteriaColorSecondary();
    UIColor *imported = ExteriaImportedThemeColor("root.tabBar.icon");
    if (imported) return imported;
    /* the lilac of the palette reads as color noise on the black bars of the oled theme, so the idle keys are neutral grey there */
    if (ExteriaThemeIsOLED()) return ExteriaColorMuted();
    return ExteriaThemeTinted(ExteriaThemeIsDark() ? [UIColor colorWithRed:0.52 green:0.49 blue:0.68 alpha:1] : [UIColor colorWithRed:0.58 green:0.55 blue:0.75 alpha:1]);
}
static UIColor *ExteriaTabActiveColor(void) { return ExteriaImportedThemeColor("root.tabBar.selectedIcon") ?: ExteriaColorAccent(); }

static NSString *ExteriaAppleTabName(ExteriaSymbol symbol) {
    switch (symbol) {
        case ExteriaSymbolNews: return @"news";
        case ExteriaSymbolChats: return @"chats";
        case ExteriaSymbolPerson: return @"contacts";
        case ExteriaSymbolPhone: return @"calls";
        case ExteriaSymbolGear: return @"settings";
        default: return nil;
    }
}

static UIImage *ExteriaTabImage(ExteriaSymbol symbol, UIColor *color) {
    NSString *name = ExteriaThemeIsApple() ? ExteriaAppleTabName(symbol) : nil;
    if (!name) return ExteriaSymbolImage(symbol, TAB_ICON_SIZE, color);
    NSString *asset = symbol == ExteriaSymbolNews ? @"tab-news" : [@"apple-tab-" stringByAppendingString:name];
    UIImage *image = ExteriaTintedAssetImage(asset, 30, color);
    return image ?: ExteriaSymbolImage(symbol, TAB_ICON_SIZE, color);
}

@interface ExteriaTabItem : UIControl {
    UIImageView *_icon;
    UILabel *_caption;
    UILabel *_badge;
    UIImage *_idleImage;
    UIImage *_activeImage;
    ExteriaSymbol _symbol;
    ExteriaAvatarView *_avatar;
    UIView *_ring;
    CAShapeLayer *_ringStroke;
    /* the pill of the Material navigation bar behind the icon of the selected tab, when the customization asks for it */
    UIView *_pill;
    BOOL _active;
    ExteriaLottieView *_tabAnimation;
}
/* a nil symbol makes the avatar item */
- (id)initWithTitle:(NSString *)title symbol:(NSNumber *)symbol;
- (void)setAvatarInitials:(NSString *)initials seed:(NSUInteger)seed photo:(ExteriaPhoto *)photo cache:(ExteriaAvatarCache *)cache;
- (void)setActive:(BOOL)active;
- (void)setBadge:(NSInteger)count;
- (void)setTitle:(NSString *)title symbol:(NSNumber *)symbol;
@end

@implementation ExteriaTabItem

- (id)initWithTitle:(NSString *)title symbol:(NSNumber *)symbolNumber {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    if (symbolNumber) {
        _pill = [[UIView alloc] init];
        _pill.backgroundColor = [ExteriaTabActiveColor() colorWithAlphaComponent:0.2f];
        _pill.userInteractionEnabled = NO;
        _pill.alpha = 0;
        [self addSubview:_pill];
        _symbol = (ExteriaSymbol)[symbolNumber intValue];
        _idleImage = [ExteriaTabImage(_symbol, ExteriaTabIdleColor()) retain];
        _activeImage = [ExteriaTabImage(_symbol, ExteriaTabActiveColor()) retain];
        _icon = [[UIImageView alloc] initWithImage:_idleImage];
        _icon.contentMode = UIViewContentModeCenter;
        _icon.userInteractionEnabled = NO;
        [self addSubview:_icon];
    } else {
        /* the ring marks the selected tab, the avatar sits inside it */
        _ring = [[UIView alloc] init];
        _ring.userInteractionEnabled = NO;
        /* the mark of the selected tab is a stroke along the shape of the avatars, so it follows the shape the person chose */
        _ringStroke = [[CAShapeLayer layer] retain];
        _ringStroke.fillColor = nil;
        _ringStroke.strokeColor = ExteriaTabActiveColor().CGColor;
        _ringStroke.lineWidth = 2;
        _ringStroke.opacity = 0;
        [_ring.layer addSublayer:_ringStroke];
        [self addSubview:_ring];
        _avatar = [[ExteriaAvatarView alloc] init];
        _avatar.circular = YES;
        [_ring addSubview:_avatar];
    }
    _caption = [[UILabel alloc] init];
    _caption.backgroundColor = [UIColor clearColor];
    _caption.text = title;
    _caption.font = ExteriaFontMedium(10);
    _caption.textColor = ExteriaImportedThemeColor("root.tabBar.text") ?: ExteriaTabIdleColor();
    _caption.textAlignment = ExteriaTextAlignmentCenter;
    if (ExteriaThemeIsApple()) {
        _caption.adjustsFontSizeToFitWidth = YES;
        _caption.minimumFontSize = 8;
    }
    [self addSubview:_caption];
    _badge = [[ExteriaPillLabel alloc] init];
    _badge.backgroundColor = ExteriaImportedThemeColor("root.tabBar.badgeBackground") ?: ExteriaColorAccent();
    _badge.textColor = ExteriaImportedThemeColor("root.tabBar.badgeText") ?: [UIColor whiteColor];
    _badge.font = ExteriaFontSemibold(11);
    _badge.textAlignment = ExteriaTextAlignmentCenter;
    _badge.layer.cornerRadius = TAB_BADGE_HEIGHT / 2;
    _badge.layer.masksToBounds = YES;
    _badge.hidden = YES;
    [self addSubview:_badge];
    ExteriaAttachBounce(self, ExteriaThemeIsApple() ? -0.04f : 0.035f);
    return self;
}

- (void)dealloc {
    [self stopTabAnimation];
    [_pill release];
    [_ringStroke release];
    [_ring release];
    [_avatar release];
    [_icon release];
    [_caption release];
    [_badge release];
    [_idleImage release];
    [_activeImage release];
    [super dealloc];
}

- (void)setAvatarInitials:(NSString *)initials seed:(NSUInteger)seed photo:(ExteriaPhoto *)photo cache:(ExteriaAvatarCache *)cache {
    _avatar.initials = initials;
    _avatar.seed = seed;
    [_avatar setPhoto:photo cache:cache];
}

- (void)stopTabAnimation {
    _tabAnimation.firstFrameHandler = nil;
    _tabAnimation.finishHandler = nil;
    [_tabAnimation setLoaded:NO];
    [_tabAnimation removeFromSuperview];
    [_tabAnimation release];
    _tabAnimation = nil;
    _icon.hidden = NO;
}

- (void)playAppleTabAnimation {
    NSString *name = _icon ? ExteriaAppleTabName(_symbol) : nil;
    if (!name || ExteriaReduceMotionEnabled() || ![UIView areAnimationsEnabled]) return;
    [self stopTabAnimation];
    NSString *resource = [NSString stringWithFormat:@"apple-tab-%@-%@", name, ExteriaThemeIsDark() ? @"night" : @"day"];
    _tabAnimation = [[ExteriaLottieView alloc] initWithAnimationNamed:resource];
    if (!_tabAnimation) return;
    ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
    _tabAnimation.userInteractionEnabled = NO;
    _tabAnimation.firstFrameHandler = ^{
        ExteriaTabItem *item = weak.target;
        if (item) item->_icon.hidden = YES;
    };
    ExteriaWeakReference *animation = [ExteriaWeakReference referenceTo:_tabAnimation];
    _tabAnimation.finishHandler = ^{
        ExteriaTabItem *item = weak.target;
        if (item && animation.target && item->_tabAnimation == animation.target) [item stopTabAnimation];
    };
    [self insertSubview:_tabAnimation aboveSubview:_icon];
    [self setNeedsLayout];
    [_tabAnimation playOnce];
}

- (void)setActive:(BOOL)active {
    BOOL changed = active != _active;
    _active = active;
    if (!active && _tabAnimation) [self stopTabAnimation];
    if (changed && active && self.window && ExteriaThemeIsApple()) {
        [self playAppleTabAnimation];
    } else if (changed && active && self.window) {
        UIView *icon = _icon ? (UIView *)_icon : _ring;
        icon.transform = CGAffineTransformMakeScale(0.86, 0.86);
        ExteriaAnimateView(icon, CGAffineTransformIdentity, 1, EXTERIA_MOTION_SPRING, nil);
    }
    if (_icon) _icon.image = active ? _activeImage : _idleImage;
    BOOL pill = active && _pill && !ExteriaThemeIsClassic() && !ExteriaThemeIsApple() && ExteriaTabIndicatorOn();
    if (changed && self.window) [UIView animateWithDuration:0.2 animations:^{ _pill.alpha = pill ? 1 : 0; }];
    else _pill.alpha = pill ? 1 : 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _ringStroke.opacity = active ? 1 : 0;
    [CATransaction commit];
    _caption.textColor = active ? (ExteriaImportedThemeColor("root.tabBar.selectedText") ?: ExteriaTabActiveColor()) : (ExteriaImportedThemeColor("root.tabBar.text") ?: ExteriaTabIdleColor());
    self.accessibilityTraits = active ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton;
}

- (void)setTitle:(NSString *)title symbol:(NSNumber *)symbol {
    _caption.text = title;
    self.accessibilityLabel = title;
    if (!_icon || !symbol) return;
    _symbol = (ExteriaSymbol)[symbol intValue];
    [_idleImage release];
    [_activeImage release];
    _idleImage = [ExteriaTabImage(_symbol, ExteriaTabIdleColor()) retain];
    _activeImage = [ExteriaTabImage(_symbol, ExteriaTabActiveColor()) retain];
    _icon.image = _active ? _activeImage : _idleImage;
}

- (void)setBadge:(NSInteger)count {
    _badge.hidden = count <= 0;
    _badge.text = count > 999 ? @"999+" : [NSString stringWithFormat:@"%ld", (long)count];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    BOOL apple = ExteriaThemeIsApple();
    _icon.frame = apple ? CGRectMake((width - 34) / 2, 1, 34, 32)
                        : CGRectMake((width - TAB_ICON_SIZE * 1.4) / 2, 5, TAB_ICON_SIZE * 1.4, TAB_ICON_SIZE);
    /* IconNews sits one point left of center on its 30 point canvas */
    if (_symbol == ExteriaSymbolNews) _tabAnimation.frame = CGRectMake((width - 49) / 2 - 1, -7, 49, 49);
    else _tabAnimation.frame = CGRectMake((width - 51) / 2, -9, 51, 51);
    CGFloat pillHeight = TAB_ICON_SIZE + 2;
    CGFloat pillWidth = MAX(0, MIN(56, width - 6));
    _pill.frame = CGRectMake((width - pillWidth) / 2, 5 + (TAB_ICON_SIZE - pillHeight) / 2, pillWidth, pillHeight);
    _pill.layer.cornerRadius = pillHeight / 2;
    /* the ring keeps its place whether or not it is drawn, so the avatar does not jump on selection */
    CGFloat ringSide = TAB_ICON_SIZE + 4;
    _ring.frame = CGRectMake((width - ringSide) / 2, apple ? 1 : 3, ringSide, ringSide);
    _avatar.frame = CGRectInset(_ring.bounds, 3, 3);
    if (_ringStroke) {
        ExteriaShape shape = ExteriaThemeIsClassic() ? ExteriaShapeCircle : (ExteriaShape)ExteriaAvatarShapeStored();
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _ringStroke.frame = _ring.bounds;
        _ringStroke.path = ExteriaShapePath(shape, CGRectInset(_ring.bounds, 1, 1), shape == ExteriaShapeCircle ? 100 : ExteriaAvatarCornerPercent()).CGPath;
        [CATransaction commit];
    }
    _caption.frame = apple ? CGRectMake(8, 32, MAX(0, width - 16), 13)
                           : CGRectMake(0, 5 + TAB_ICON_SIZE + 1, width, 13);
    [_badge sizeToFit];
    CGFloat badgeWidth = MAX(TAB_BADGE_HEIGHT, _badge.frame.size.width + 10);
    _badge.frame = CGRectMake(width / 2 + 2, 1, badgeWidth, TAB_BADGE_HEIGHT);
}

@end

@interface ExteriaTabBar () <UIGestureRecognizerDelegate> {
    NSMutableArray *_items;
    UIView *_indicator;
    BOOL _dragging;
}
@end

@implementation ExteriaTabBar

@synthesize delegate = _delegate;
@synthesize selectedIndex = _selectedIndex;

+ (CGFloat)barHeight {
    return TAB_BAR_HEIGHT;
}

- (id)initWithTitles:(NSArray *)titles symbols:(NSArray *)symbols {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.backgroundColor = ExteriaImportedThemeColor("root.tabBar.background") ?: ExteriaColorBar();
    if (ExteriaThemeIsApple()) {
        ExteriaAppleSurface(self, TAB_BAR_HEIGHT / 2);
        _indicator = [[UIView alloc] init];
        _indicator.userInteractionEnabled = NO;
        _indicator.backgroundColor = [ExteriaTabActiveColor() colorWithAlphaComponent:0.14];
        _indicator.layer.cornerRadius = (TAB_BAR_HEIGHT - 6) / 2;
        [self addSubview:_indicator];
    } else {
        self.layer.cornerRadius = 18;
        self.layer.borderWidth = 1.0 / ExteriaScreenScale();
        self.layer.borderColor = (ExteriaImportedThemeColor("root.tabBar.separator") ?: ExteriaColorHairline()).CGColor;
        self.layer.shadowOpacity = ExteriaThemeIsDark() ? 0.32f : 0.15f;
        self.layer.shadowOffset = CGSizeMake(0, 3);
        self.layer.shadowRadius = 7;
    }
    UIView *content = self;
    if (ExteriaThemeIsMaterial()) {
        /* clip the ripple and the tab bounce together, leaving the bar's shadow outside */
        content = [[[UIView alloc] initWithFrame:self.bounds] autorelease];
        content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        content.layer.cornerRadius = self.layer.cornerRadius;
        content.clipsToBounds = YES;
        [self addSubview:content];
    }
    _items = [[NSMutableArray alloc] init];
    for (NSUInteger i = 0; i < [titles count]; ++i) {
        id symbol = [symbols objectAtIndex:i];
        ExteriaTabItem *item = [[[ExteriaTabItem alloc] initWithTitle:[titles objectAtIndex:i]
                                                               symbol:symbol == [NSNull null] ? nil : symbol] autorelease];
        [item addTarget:self action:@selector(itemTapped:) forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer *hold = [[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(itemHeld:)] autorelease];
        hold.minimumPressDuration = 0.45;
        [item addGestureRecognizer:hold];
        [_items addObject:item];
        [content addSubview:item];
    }
    [self setSelectedIndex:0];
    return self;
}

- (void)dealloc {
    [_indicator release];
    [_items release];
    [super dealloc];
}

- (void)enableTabDrag {
    UIPanGestureRecognizer *pan = [[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragTab:)] autorelease];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = self;
    [self addGestureRecognizer:pan];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (![gesture isKindOfClass:[UIPanGestureRecognizer class]]) return YES;
    CGPoint speed = [(UIPanGestureRecognizer *)gesture velocityInView:self];
    return fabs(speed.x) > fabs(speed.y);
}

- (void)dragTab:(UIPanGestureRecognizer *)pan {
    if (_selectedIndex < 0 || _selectedIndex >= (NSInteger)_items.count) return;
    UIView *item = [_items objectAtIndex:(NSUInteger)_selectedIndex];
    CGFloat width = item.bounds.size.width;
    CGFloat distance = [pan translationInView:self].x;
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        if (!_dragging) [_indicator.layer removeAllAnimations];
        _dragging = YES;
        CGFloat first = item.center.x - width * _selectedIndex;
        CGFloat last = first + width * (_items.count - 1);
        _indicator.center = CGPointMake(MAX(first, MIN(last, item.center.x + distance)), item.center.y);
        return;
    }
    _dragging = NO;
    NSInteger target = _selectedIndex;
    if (pan.state == UIGestureRecognizerStateEnded) {
        target = exteria_tab_drag_target((int)_selectedIndex, distance, [pan velocityInView:self].x, width);
    }
    if (target != _selectedIndex) {
        [self setSelectedIndex:target];
        [_delegate tabBar:self didSelectIndex:target];
    } else if (_indicator) {
        ExteriaAnimatePosition(_indicator, item.center, EXTERIA_MOTION_APPLE_COMPONENT);
    }
}

- (void)setSelectedIndex:(NSInteger)index {
    if (_indicator && self.window && index != _selectedIndex && index >= 0 && index < (NSInteger)_items.count) {
        UIView *item = [_items objectAtIndex:(NSUInteger)index];
        ExteriaAnimatePosition(_indicator, item.center, EXTERIA_MOTION_APPLE_COMPONENT);
    }
    _selectedIndex = index;
    for (NSUInteger i = 0; i < [_items count]; ++i) [[_items objectAtIndex:i] setActive:(NSInteger)i == index];
}

- (void)setBadge:(NSInteger)count forIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_items count]) return;
    [[_items objectAtIndex:index] setBadge:count];
}

- (void)setTitle:(NSString *)title symbol:(NSNumber *)symbol forIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_items count]) return;
    [[_items objectAtIndex:index] setTitle:title symbol:symbol];
}

- (void)setAvatarInitials:(NSString *)initials seed:(NSUInteger)seed photo:(ExteriaPhoto *)photo cache:(ExteriaAvatarCache *)cache
                 forIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_items count]) return;
    [[_items objectAtIndex:index] setAvatarInitials:initials seed:seed photo:photo cache:cache];
}

- (void)itemTapped:(ExteriaTabItem *)item {
    NSInteger index = (NSInteger)[_items indexOfObject:item];
    if (index == _selectedIndex) {
        if ([_delegate respondsToSelector:@selector(tabBar:didReselectIndex:)]) [_delegate tabBar:self didReselectIndex:index];
        return;
    }
    [self setSelectedIndex:index];
    [_delegate tabBar:self didSelectIndex:index];
}

- (void)itemHeld:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    NSInteger index = (NSInteger)[_items indexOfObject:hold.view];
    if (index == NSNotFound || ![_delegate respondsToSelector:@selector(tabBar:didLongPressIndex:frame:)]) return;
    [_delegate tabBar:self didLongPressIndex:index frame:hold.view.frame];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat each = [_items count] ? width / (CGFloat)[_items count] : 0;
    for (NSUInteger i = 0; i < [_items count]; ++i) {
        [[_items objectAtIndex:i] setFrame:CGRectMake(each * (CGFloat)i, 0, each, TAB_BAR_HEIGHT)];
    }
    if (_indicator) {
        _indicator.hidden = _selectedIndex < 0 || _selectedIndex >= (NSInteger)_items.count;
        if (!_indicator.hidden && !_dragging) {
            UIView *item = [_items objectAtIndex:(NSUInteger)_selectedIndex];
            _indicator.frame = CGRectInset(item.frame, 3, 3);
        }
    }
    if (!_indicator) {
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:self.layer.cornerRadius].CGPath;
    }
}

@end
