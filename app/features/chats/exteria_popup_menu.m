#import "exteria_popup_menu.h"

#import "exteria_apple_surface.h"
#import <QuartzCore/QuartzCore.h>

#import "exteria_animation.h"
#import "exteria_classic_chrome.h"
#import "exteria_platform.h"
#import "exteria_theme.h"
#import "exteria_string_drawing.h"

#define ROW_HEIGHT 48.0
/* a long menu on a short screen gets rows down to this height before it scrolls */
#define ROW_HEIGHT_MIN 38.0
#define EDGE_MARGIN 10.0
#define CARD_WIDTH 232.0
#define ICON_SIDE 22.0

@interface ExteriaPopupMenu () <UIGestureRecognizerDelegate> {
    NSArray *_titles;
    ExteriaSymbol *_symbols;
    void (^_handler)(NSUInteger);
    UIView *_card;
    CGFloat _rowHeight;
    BOOL _opensFromLeft;
    CGFloat _bottomInset;
    BOOL _closing;
}
@end

@implementation ExteriaPopupMenu

@synthesize opensFromLeft = _opensFromLeft;
@synthesize bottomInset = _bottomInset;

- (id)initWithTitles:(NSArray *)titles symbols:(const ExteriaSymbol *)symbols handler:(void (^)(NSUInteger))handler {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _titles = [titles copy];
    _symbols = malloc(sizeof(ExteriaSymbol) * (titles.count ? titles.count : 1));
    memcpy(_symbols, symbols, sizeof(ExteriaSymbol) * titles.count);
    _handler = [handler copy];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UITapGestureRecognizer *tap = [[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)] autorelease];
    tap.delegate = self;
    [self addGestureRecognizer:tap];
    return self;
}

/* the tap that closes the menu belongs to the space around the card: a tap on a row is the row's alone, whatever the system does about the
   tap recognizer of a view that lies under a button */
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    (void)gesture;
    return !_card || ![touch.view isDescendantOfView:_card];
}

- (void)dealloc {
    free(_symbols);
    [_titles release];
    [_handler release];
    [_card release];
    [super dealloc];
}

/* the card always fits the screen: the rows shrink a little first, and a menu that is still too tall scrolls inside its card */
- (void)buildCardWithin:(CGFloat)room width:(CGFloat)width {
    BOOL apple = ExteriaThemeIsApple();
    NSUInteger count = _titles.count ? _titles.count : 1;
    _rowHeight = apple ? 44 : ROW_HEIGHT;
    if (!apple && _rowHeight * (CGFloat)count > room) _rowHeight = MAX(ROW_HEIGHT_MIN, floor(room / (CGFloat)count));
    CGFloat padding = apple ? 10 : 0;
    CGFloat content = _rowHeight * (CGFloat)_titles.count + 2 * padding;
    CGFloat height = MIN(content, room);
    BOOL classic = ExteriaThemeIsClassic();
    CGFloat radius = classic ? 10 : (apple ? MIN(30, height / 2) : 14);
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    UIView *rows = _card;
    if (content > height) {
        UIScrollView *scroll = [[[UIScrollView alloc] initWithFrame:_card.bounds] autorelease];
        scroll.scrollsToTop = NO;
        scroll.contentSize = CGSizeMake(width, content);
        scroll.layer.cornerRadius = radius;
        scroll.clipsToBounds = YES;
        scroll.showsVerticalScrollIndicator = NO;
        [_card addSubview:scroll];
        rows = scroll;
    }
    if (classic) {
        ExteriaClassicApplyMenuPlate(_card, radius);
    } else {
        if (apple) ExteriaAppleSurfaceWithAlpha(_card, radius, 0.94);
        else ExteriaPopupSurface(_card, radius, ExteriaColorCard());
        _card.layer.shadowColor = [UIColor blackColor].CGColor;
        _card.layer.shadowOpacity = ExteriaThemeIsDark() ? 0.5 : 0.22;
        _card.layer.shadowRadius = 12;
        _card.layer.shadowOffset = CGSizeMake(0, 4);
        ExteriaSetShadowPath(_card, radius);
    }
    for (NSUInteger i = 0; i < _titles.count; ++i) {
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.frame = CGRectMake(padding, padding + _rowHeight * (CGFloat)i, width - 2 * padding, _rowHeight);
        if (apple) {
            row.layer.cornerRadius = 20;
            [row addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDragEnter];
            [row addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchDragExit];
        }
        row.tag = (NSInteger)i;
        /* the card cannot clip its rows because of its shadow, so the pressed fill of the first and last row is cut to the card's corners itself */
        UIRectCorner corners = (i == 0 ? (UIRectCornerTopLeft | UIRectCornerTopRight) : 0) | (i + 1 == _titles.count ? (UIRectCornerBottomLeft | UIRectCornerBottomRight) : 0);
        if (!apple && corners) {
            CAShapeLayer *mask = [CAShapeLayer layer];
            mask.path = [UIBezierPath bezierPathWithRoundedRect:row.bounds byRoundingCorners:corners cornerRadii:CGSizeMake(radius, radius)].CGPath;
            row.layer.mask = mask;
        }
        [row addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        [row addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown];
        [row addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        UIImageView *icon = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(_symbols[i], ICON_SIDE, classic ? ExteriaClassicMenuTextColor() : (apple ? ExteriaColorTitle() : ExteriaColorSecondary()))] autorelease];
        icon.contentMode = UIViewContentModeCenter;
        icon.frame = CGRectMake(apple ? 13 : 16, (_rowHeight - ICON_SIDE) / 2, ICON_SIDE + 4, ICON_SIDE);
        icon.userInteractionEnabled = NO;
        [row addSubview:icon];
        UILabel *label = [[[UILabel alloc] initWithFrame:CGRectMake(apple ? 50 : 56, 0, width - (apple ? 78 : 70), _rowHeight)] autorelease];
        label.backgroundColor = [UIColor clearColor];
        label.text = [_titles objectAtIndex:i];
        label.userInteractionEnabled = NO;
        if (classic) {
            label.textColor = ExteriaClassicMenuTextColor();
            ExteriaClassicStyleMenuLabel(label, 16);
        } else {
            label.font = apple ? [UIFont systemFontOfSize:17] : ExteriaFontMedium(16);
            label.textColor = ExteriaColorTitle();
        }
        [row addSubview:label];
        [rows addSubview:row];
        if (apple) ExteriaLabelFitToWidth(label, 14);
        if (classic && i > 0) {
            /* a dark groove over a lit line, the way the old menus split their rows */
            CGFloat y = _rowHeight * (CGFloat)i;
            BOOL charcoal = ExteriaThemeIsDark();
            UIView *groove = [[[UIView alloc] initWithFrame:CGRectMake(0, y - 1, width, 1)] autorelease];
            groove.backgroundColor = [UIColor colorWithWhite:0 alpha:charcoal ? 0.45 : 0.12];
            groove.userInteractionEnabled = NO;
            [rows addSubview:groove];
            UIView *lit = [[[UIView alloc] initWithFrame:CGRectMake(0, y, width, 1)] autorelease];
            lit.backgroundColor = [UIColor colorWithWhite:1 alpha:charcoal ? 0.08 : 0.8];
            lit.userInteractionEnabled = NO;
            [rows addSubview:lit];
        }
    }
    [self addSubview:_card];
}

- (void)rowDown:(UIButton *)row {
    if (ExteriaThemeIsApple()) {
        row.backgroundColor = [ExteriaColorTitle() colorWithAlphaComponent:0.11];
        return;
    }
    row.backgroundColor = ExteriaThemeIsClassic() ? ExteriaClassicMenuPressColor() : ExteriaColorField();
}

- (void)rowUp:(UIButton *)row {
    row.backgroundColor = [UIColor clearColor];
}

- (void)showInView:(UIView *)host anchor:(CGPoint)anchor {
    if (self.superview) return;
    /* the classic navigation bar lies outside the host and keeps taking taps while a card is open, so a second tap on its button would stack another card; it closes the open one instead */
    for (UIView *open in host.subviews) {
        if (![open isKindOfClass:[ExteriaPopupMenu class]]) continue;
        [(ExteriaPopupMenu *)open dismiss];
        return;
    }
    _closing = NO;
    self.userInteractionEnabled = YES;
    [_card removeFromSuperview];
    [_card release];
    _card = nil;
    self.frame = host.bounds;
    BOOL apple = ExteriaThemeIsApple();
    UIEdgeInsets safe = apple ? ExteriaSafeInsets(host) : UIEdgeInsetsZero;
    CGFloat margin = apple ? 12 : 8;
    CGFloat left = safe.left + margin, right = host.bounds.size.width - safe.right - margin;
    CGFloat upper = safe.top + EDGE_MARGIN;
    CGFloat bottom = MAX(upper + ROW_HEIGHT_MIN, host.bounds.size.height - MAX(safe.bottom, _bottomInset) - EDGE_MARGIN);
    CGFloat start = MAX(upper, MIN(anchor.y, bottom - ROW_HEIGHT_MIN));
    CGFloat desired = CARD_WIDTH;
    if (apple) {
        desired = 220;
        for (NSString *title in _titles) {
            desired = MAX(desired, ceil(ExteriaStringSize(title, ExteriaFontRegular(17)).width) + 78);
            if (desired >= 240) break;
        }
        desired = MIN(240, desired);
    }
    CGFloat width = MAX(1, MIN(desired, right - left));
    [self buildCardWithin:bottom - (apple ? upper : start) width:width];
    CGFloat x = MAX(left, MIN(_opensFromLeft ? anchor.x : anchor.x - width, right - width));
    CGFloat height = _card.bounds.size.height;
    CGFloat top = MAX(upper, MIN(anchor.y, bottom - height));
    _card.frame = CGRectMake(x, top, width, height);
    [host addSubview:self];
    CGFloat pivot = apple && height > 0 ? MIN(1, MAX(0, (anchor.y - top) / height)) : 0;
    _card.layer.anchorPoint = CGPointMake(_opensFromLeft ? 0 : 1, pivot);
    _card.layer.position = CGPointMake(_opensFromLeft ? x : x + width, top + pivot * height);
    CGFloat scale = apple ? 0.1 : ExteriaPopupScale();
    _card.transform = CGAffineTransformMakeScale(scale, scale);
    _card.alpha = 0;
    ExteriaCacheForMotion(_card);
    UIView *card = _card;
    ExteriaAnimateView(_card, CGAffineTransformIdentity, 1, apple ? EXTERIA_MOTION_CONTEXT_APPLE_ENTER : ExteriaPopupCurve(YES), ^(BOOL finished) {
        (void)finished;
        ExteriaUncacheAfterMotion(card);
    });
}

- (void)leaveThen:(void (^)(void))after {
    if (_closing) return;
    _closing = YES;
    void (^next)(void) = [after copy];
    self.userInteractionEnabled = NO;
    ExteriaCacheForMotion(_card);
    CGFloat scale = ExteriaThemeIsApple() ? 0.1 : ExteriaPopupScale();
    ExteriaAnimateView(_card, CGAffineTransformMakeScale(scale, scale), 0, ExteriaPopupCurve(NO), ^(BOOL finished) {
        (void)finished;
        /* the completion runs at once when animations are off or reduce motion is on, inside the action of the row button; the host's release and the
           one of picked: then freed the menu before the button sent rowUp: to it on ios 6, which crashed in objc_msgSend. the pool frees it after the touch */
        [[self retain] autorelease];
        [self removeFromSuperview];
        if (next) next();
        [next release];
    });
}

- (void)dismiss {
    [self leaveThen:nil];
}

- (void)picked:(UIButton *)row {
    if (_closing) return;
    NSUInteger index = (NSUInteger)row.tag;
    void (^handler)(NSUInteger) = [_handler retain];
    [self retain];
    [self leaveThen:^{
        handler(index);
        [handler release];
        [self release];
    }];
}

@end
