#import "exteria_sheet.h"

#import "exteria_apple_surface.h"
#import <QuartzCore/QuartzCore.h>

#import "exteria_alert.h"
#import "exteria_classic_chrome.h"
#import "exteria_animation.h"
#import "exteria_dismiss_pan.h"
#import "exteria_platform.h"
#import "exteria_theme.h"

#define CARD_RADIUS 14.0
#define ROW_HEIGHT 54.0
#define GAP 8.0
#define SIDE 10.0
#define TEXT_PAD 18.0

@interface ExteriaSheet () {
    UIView *_dim;
    UIView *_stack;
    UIScrollView *_options;
    UILabel *_heading;
    UILabel *_message;
    UIView *_cancelCard;
    void (^_handler)(NSUInteger index);
    BOOL _closing;
    CGFloat _bottomInset;
}
@end

@implementation ExteriaSheet

- (void)dealloc {
    [_dim release];
    [_stack release];
    [_handler release];
    [super dealloc];
}

#define CLASSIC_RADIUS 10.0

static UIView *ExteriaSheetCard(void) {
    UIView *card = [[[UIView alloc] init] autorelease];
    /* the classic card is a plate of polished metal, which is put on once the card has its size, and its shadow must not be clipped */
    if (ExteriaThemeIsClassic()) return card;
    if (ExteriaThemeIsApple()) ExteriaAppleSurfaceWithAlpha(card, 28, 0.96);
    else ExteriaPopupSurface(card, CARD_RADIUS, ExteriaColorCard());
    card.layer.masksToBounds = YES;
    return card;
}

static UIColor *ExteriaSheetText(void) { return ExteriaThemeIsClassic() ? ExteriaClassicMenuTextColor() : ExteriaColorTitle(); }

static UILabel *ExteriaSheetLabel(UIFont *font, UIColor *color) {
    UILabel *label = [[[UILabel alloc] init] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.font = font;
    label.textColor = color;
    label.textAlignment = ExteriaTextAlignmentCenter;
    label.numberOfLines = 0;
    return label;
}

- (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color font:(UIFont *)font tag:(NSInteger)tag {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.titleLabel.font = font;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.tag = tag;
    if (ExteriaThemeIsApple()) {
        button.layer.cornerRadius = 24;
        [button addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDragEnter];
        [button addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchDragExit];
    }
    [button addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown];
    [button addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return button;
}

- (void)rowDown:(UIButton *)row {
    if (ExteriaThemeIsClassic()) {
        /* the cancel key is a picture and shows its own pressed one */
        if (row.tag >= 0) row.backgroundColor = ExteriaClassicMenuPressColor();
        return;
    }
    row.backgroundColor = ExteriaThemeIsApple() ? [ExteriaColorTitle() colorWithAlphaComponent:0.11] : ExteriaColorField();
}
- (void)rowUp:(UIButton *)row { row.backgroundColor = [UIColor clearColor]; }

+ (void)presentInView:(UIView *)host title:(NSString *)title message:(NSString *)message options:(NSArray *)options destructive:(NSIndexSet *)destructive
          cancelTitle:(NSString *)cancelTitle handler:(void (^)(NSUInteger))handler {
    /* a view put in the window itself keeps the turn of the device before ios 8, and on an ipad held sideways the sheet lay on its side: the screen on top turns with the interface */
    if ([host isKindOfClass:[UIWindow class]] && ExteriaOverlayHost()) host = ExteriaOverlayHost();
    ExteriaSheet *sheet = [[[ExteriaSheet alloc] initWithFrame:host.bounds] autorelease];
    sheet.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    sheet->_handler = [handler copy];
    /* the sheet is built before it is in the window, so the home indicator is read from the host */
    sheet->_bottomInset = ExteriaSafeInsets(host).bottom;
    [sheet buildWithTitle:title message:message options:options destructive:destructive cancelTitle:cancelTitle];
    [host addSubview:sheet];
    [sheet layoutIfNeeded];
    [sheet enter];
}

- (void)buildWithTitle:(NSString *)title message:(NSString *)message options:(NSArray *)options destructive:(NSIndexSet *)destructive cancelTitle:(NSString *)cancelTitle {
    CGSize size = self.bounds.size;
    CGFloat width = MIN(size.width - 2 * SIDE, 420);
    _dim = [[UIView alloc] initWithFrame:self.bounds];
    _dim.backgroundColor = [UIColor blackColor];
    _dim.alpha = 0;
    _dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_dim addGestureRecognizer:[[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cancel)] autorelease]];
    [self addSubview:_dim];

    BOOL classic = ExteriaThemeIsClassic();
    UIView *card = ExteriaSheetCard();
    CGFloat y = 0;
    CGFloat textWidth = width - 2 * TEXT_PAD;
    if (title.length) {
        UILabel *label = ExteriaSheetLabel(classic ? [UIFont boldSystemFontOfSize:16] : ExteriaFontSemibold(16), ExteriaSheetText());
        _heading = label;
        label.text = title;
        CGSize fit = [label sizeThatFits:CGSizeMake(textWidth, 200)];
        label.frame = CGRectMake(TEXT_PAD, y + 16, textWidth, fit.height);
        [card addSubview:label];
        y += 16 + fit.height + (message.length ? 4 : 12);
    }
    if (message.length) {
        UILabel *label = ExteriaSheetLabel(classic ? [UIFont systemFontOfSize:14] : ExteriaFontRegular(14.5), classic ? [ExteriaClassicMenuTextColor() colorWithAlphaComponent:0.7] : ExteriaColorSecondary());
        _message = label;
        label.text = message;
        CGSize fit = [label sizeThatFits:CGSizeMake(textWidth, 300)];
        label.frame = CGRectMake(TEXT_PAD, y + (title.length ? 0 : 16), textWidth, fit.height);
        [card addSubview:label];
        y += (title.length ? 0 : 16) + fit.height + 14;
    }
    CGFloat head = y;
    /* a long list scrolls inside the card, which keeps its room above the cancel card */
    BOOL apple = ExteriaThemeIsApple();
    CGFloat rowHeight = apple ? 48 : ROW_HEIGHT;
    CGFloat cancelHeight = apple ? 56 : rowHeight;
    CGFloat limit = MAX(rowHeight * 2, size.height - 120 - cancelHeight - GAP);
    CGFloat rows = rowHeight * (CGFloat)options.count;
    CGFloat cardHeight = MIN(head + rows, limit);
    UIScrollView *list = [[[UIScrollView alloc] initWithFrame:CGRectMake(0, head, width, MAX(0, cardHeight - head))] autorelease];
    if (apple) {
        _options = list;
        list.scrollsToTop = NO;
        ExteriaScrollViewOwnsInsets(list);
        if (_heading) [list addSubview:_heading];
        if (_message) [list addSubview:_message];
    }
    list.contentSize = CGSizeMake(width, rows);
    list.showsVerticalScrollIndicator = NO;
    list.bounces = rows > list.bounds.size.height;
    if (classic) {
        /* the bottom rows follow the round corners of the plate under them */
        list.layer.cornerRadius = CLASSIC_RADIUS;
        list.layer.masksToBounds = YES;
    }
    for (NSUInteger i = 0; i < options.count; ++i) {
        UIColor *color = [destructive containsIndex:i] ? (classic ? ExteriaClassicMenuRedColor() : ExteriaColorBadgeRed()) : ExteriaSheetText();
        UIButton *button = [self buttonWithTitle:[options objectAtIndex:i] color:color font:classic ? [UIFont boldSystemFontOfSize:17] : (apple ? ExteriaFontRegular(17) : ExteriaFontMedium(17)) tag:(NSInteger)i];
        button.frame = CGRectMake(0, rowHeight * (CGFloat)i, width, rowHeight);
        [button addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        if (classic) {
            /* a dark groove over a lit line, the way the old menus split their rows */
            BOOL charcoal = ExteriaThemeIsDark();
            UIView *groove = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 1)] autorelease];
            groove.backgroundColor = [UIColor colorWithWhite:0 alpha:charcoal ? 0.45 : 0.14];
            groove.userInteractionEnabled = NO;
            [button addSubview:groove];
            UIView *lit = [[[UIView alloc] initWithFrame:CGRectMake(0, 1, width, 1)] autorelease];
            lit.backgroundColor = [UIColor colorWithWhite:1 alpha:charcoal ? 0.08 : 0.85];
            lit.userInteractionEnabled = NO;
            [button addSubview:lit];
        } else if (!apple) {
            UIView *line = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 1.0 / ExteriaScreenScale())] autorelease];
            line.backgroundColor = ExteriaColorHairline();
            [button addSubview:line];
        }
        [list addSubview:button];
    }
    [card addSubview:list];
    card.frame = CGRectMake(0, 0, width, cardHeight);
    if (classic) ExteriaClassicApplyMenuPlate(card, CLASSIC_RADIUS);

    UIView *cancel = ExteriaSheetCard();
    _cancelCard = cancel;
    cancel.frame = CGRectMake(0, cardHeight + GAP, width, cancelHeight);
    UIButton *cancelButton = [self buttonWithTitle:cancelTitle color:classic ? [UIColor whiteColor] : ExteriaColorAccent() font:classic ? [UIFont boldSystemFontOfSize:17] : ExteriaFontSemibold(17) tag:-1];
    cancelButton.frame = cancel.bounds;
    cancelButton.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (classic) {
        /* the cancel key is a glossy slate key of its own, apart from the plate, as on the old action sheets */
        [cancelButton setBackgroundImage:ExteriaClassicGlossButtonImage(ExteriaClassicGlossSlate, NO) forState:UIControlStateNormal];
        [cancelButton setBackgroundImage:ExteriaClassicGlossButtonImage(ExteriaClassicGlossSlate, YES) forState:UIControlStateHighlighted];
        cancelButton.titleLabel.shadowOffset = CGSizeMake(0, -1);
        [cancelButton setTitleShadowColor:[UIColor colorWithWhite:0 alpha:0.5] forState:UIControlStateNormal];
    }
    [cancelButton addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    [cancel addSubview:cancelButton];

    CGFloat total = cardHeight + GAP + cancelHeight;
    _stack = [[UIView alloc] initWithFrame:CGRectMake((size.width - width) / 2, size.height - total - MAX(GAP + 4, _bottomInset + GAP), width, total)];
    _stack.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
    ExteriaAddDismissPan(_stack, self, @selector(cancel));
    [_stack addSubview:card];
    [_stack addSubview:cancel];
    [self addSubview:_stack];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_options || _closing) return;
    UIEdgeInsets safe = ExteriaSafeInsets(self);
    CGSize size = self.bounds.size;
    CGFloat width = MIN(420, size.width - safe.left - safe.right - 24);
    CGFloat bottom = size.height - MAX(12, safe.bottom + GAP);
    CGFloat y = 10;
    for (UIView *view in _options.subviews) {
        if (view == _heading || view == _message) {
            CGFloat h = ceil([view sizeThatFits:CGSizeMake(width - 36, CGFLOAT_MAX)].height);
            view.frame = CGRectMake(18, y + 6, width - 36, h);
            y += h + 10;
        } else if ([view isKindOfClass:[UIButton class]]) {
            view.frame = CGRectMake(10, y, width - 20, 48);
            y += 48;
        }
    }
    y += 10;
    CGFloat height = MIN(y, MAX(48, bottom - safe.top - 12 - GAP - 56));
    _stack.bounds = CGRectMake(0, 0, width, height + GAP + 56);
    _stack.center = CGPointMake((size.width + safe.left - safe.right) / 2, bottom - _stack.bounds.size.height / 2);
    _options.superview.frame = CGRectMake(0, 0, width, height);
    _options.frame = _options.superview.bounds;
    _options.contentSize = CGSizeMake(width, y);
    _options.bounces = y > height;
    _cancelCard.frame = CGRectMake(0, height + GAP, width, 56);
}

- (void)enter {
    CGFloat shift = _stack.frame.size.height + 40;
    _stack.transform = CGAffineTransformMakeTranslation(0, shift);
    /* the two cards clip their rows with rounded corners, which is drawn off screen on every frame of the slide; as a bitmap it slides as a picture */
    ExteriaCacheForMotion(_stack);
    UIView *stack = _stack;
    ExteriaAnimateView(_dim, CGAffineTransformIdentity, 0.42, ExteriaThemeIsApple() ? EXTERIA_MOTION_APPLE_COMPONENT : ExteriaPopupCurve(YES), nil);
    ExteriaAnimateView(_stack, CGAffineTransformIdentity, 1,
                       ExteriaThemeIsApple() ? EXTERIA_MOTION_APPLE_ACTION_ENTER : ExteriaPopupCurve(YES), ^(BOOL finished) {
        (void)finished;
        ExteriaUncacheAfterMotion(stack);
    });
}

- (void)leaveThen:(void (^)(void))after {
    if (_closing) return;
    _closing = YES;
    self.userInteractionEnabled = NO;
    void (^next)(void) = [after copy];
    [self retain];
    ExteriaCacheForMotion(_stack);
    ExteriaAnimateView(_dim, CGAffineTransformIdentity, 0, ExteriaThemeIsApple() ? EXTERIA_MOTION_APPLE_DIM : ExteriaPopupCurve(NO), nil);
    ExteriaAnimateView(_stack, CGAffineTransformMakeTranslation(0, _stack.frame.size.height + 40), 1, ExteriaThemeIsApple() ? EXTERIA_MOTION_APPLE_ACTION_EXIT : ExteriaPopupCurve(NO), ^(BOOL finished) {
        (void)finished;
        [self removeFromSuperview];
        if (next) next();
        [next release];
        [self release];
    });
}

- (void)cancel {
    [self leaveThen:nil];
}

- (void)picked:(UIButton *)button {
    NSUInteger index = (NSUInteger)button.tag;
    void (^handler)(NSUInteger) = [_handler retain];
    [self leaveThen:^{
        if (handler) handler(index);
        [handler release];
    }];
}

@end

void ExteriaConfirmAction(UIViewController *host, NSString *message, NSString *actionTitle, void (^confirmed)(void)) {
    if (!ExteriaThemeIsClassic() && host.view) {
        [ExteriaSheet presentInView:host.view title:nil message:message options:[NSArray arrayWithObject:actionTitle]
                        destructive:[NSIndexSet indexSetWithIndex:0] cancelTitle:NSLocalizedString(@"picker.cancel", nil)
                            handler:^(NSUInteger index) {
            (void)index;
            if (confirmed) confirmed();
        }];
        return;
    }
    /* the classic style keeps the system alert it always had */
    ExteriaConfirm(nil, message, actionTitle, confirmed);
}
