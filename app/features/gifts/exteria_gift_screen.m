#import "exteria_emoji_label.h"
#import "exteria_alert_view.h"
#import "exteria_gift_screen.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_bar_button.h"
#import "exteria_classic_chrome.h"
#import "exteria_platform.h"
#import "exteria_split_controller.h"
#import "exteria_theme.h"
#import "exteria_apple_surface.h"

#define BAR_HEIGHT 44.0

static NSString *ExteriaGroupedNumber(long long value) {
    NSNumberFormatter *formatter = [[[NSNumberFormatter alloc] init] autorelease];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    return [formatter stringFromNumber:[NSNumber numberWithLongLong:value]];
}

NSString *ExteriaStarsText(long long stars) {
    NSString *language = [[NSLocale preferredLanguages] count] ? [[NSLocale preferredLanguages] objectAtIndex:0] : @"en";
    long long ones = stars % 10, tens = stars % 100;
    NSString *key;
    if ([language hasPrefix:@"ru"]) {
        if (ones == 1 && tens != 11) key = @"gifts.stars.one";
        else if (ones >= 2 && ones <= 4 && (tens < 12 || tens > 14)) key = @"gifts.stars.few";
        else key = @"gifts.stars.many";
    } else {
        key = stars == 1 ? @"gifts.stars.one" : @"gifts.stars.many";
    }
    return [NSString stringWithFormat:NSLocalizedString(key, nil), ExteriaGroupedNumber(stars)];
}

UIImage *ExteriaStarsImage(NSString *prefix, long long stars, UIFont *font, UIColor *color) {
    NSString *count = ExteriaGroupedNumber(stars);
    NSString *lead = prefix.length ? [prefix stringByAppendingString:@" "] : @"";
    CGSize leadSize = lead.length ? [lead sizeWithFont:font] : CGSizeZero;
    CGSize countSize = [count sizeWithFont:font];
    CGFloat side = ceil(font.pointSize * 1.05);
    UIImage *star = ExteriaStarsGlyph(side);
    CGFloat gap = 3;
    CGFloat width = ceil(leadSize.width + side + gap + countSize.width);
    CGFloat height = ceil(MAX(side, countSize.height));
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, height), NO, 0);
    [color set];
    if (lead.length) [lead drawAtPoint:CGPointMake(0, (height - leadSize.height) / 2) withFont:font];
    [star drawInRect:CGRectMake(leadSize.width, (height - side) / 2, side, side)];
    [count drawAtPoint:CGPointMake(leadSize.width + side + gap, (height - countSize.height) / 2) withFont:font];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

NSString *ExteriaGiftErrorText(NSString *errorName) {
    if ([errorName isEqualToString:@"TIMEOUT"]) return NSLocalizedString(@"error.offline", nil);
    if ([errorName isEqualToString:@"BALANCE_LOW"] || [errorName isEqualToString:@"BALANCE_TOO_LOW"]) return NSLocalizedString(@"gifts.error.balance", nil);
    if ([errorName isEqualToString:@"STARS_UNSUPPORTED"]) return NSLocalizedString(@"gifts.error.unsupported", nil);
    if ([errorName isEqualToString:@"STARGIFT_USAGE_LIMITED"]) return NSLocalizedString(@"gifts.error.limited", nil);
    if ([errorName isEqualToString:@"USER_PRIVACY_RESTRICTED"] || [errorName isEqualToString:@"PRIVACY_PREMIUM_REQUIRED"]) return NSLocalizedString(@"gifts.error.privacy", nil);
    if ([errorName isEqualToString:@"PEER_ID_INVALID"] || [errorName isEqualToString:@"USER_BOT"]) return NSLocalizedString(@"gifts.error.peer", nil);
    if ([errorName isEqualToString:@"JOIN_WEBVIEW"]) return NSLocalizedString(@"channel.join.webview", nil);
    if ([errorName isEqualToString:@"CHANNELS_TOO_MUCH"]) return NSLocalizedString(@"channel.join.toomuch", nil);
    if ([errorName isEqualToString:@"USER_BANNED_IN_CHANNEL"] || [errorName isEqualToString:@"CHANNEL_PRIVATE"]) return NSLocalizedString(@"channel.join.denied", nil);
    if ([errorName isEqualToString:@"NOT_REPORTED"]) return NSLocalizedString(@"report.refused", nil);
    if ([errorName isEqualToString:@"SHARE_FILE_UNREADABLE"]) return NSLocalizedString(@"share.error.unreadable", nil);
    return [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName ? errorName : @"?"];
}

void ExteriaGiftAlert(NSString *title, NSString *message) {
    Class alertClass = ExteriaAlertClass();
    id alert = [[alertClass alloc] initWithTitle:title message:message delegate:nil cancelButtonTitle:NSLocalizedString(@"notice.ok", nil) otherButtonTitles:nil];
    [alert show];
    [alert release];
}

@interface ExteriaGiftHeader : UIView
@end

@implementation ExteriaGiftHeader
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

@interface ExteriaGiftScreen () {
    UIView *_header;
    UIView *_headerLine;
    ExteriaBarButton *_back;
    UIView *_titleSurface;
    ExteriaEmojiLabel *_titleLabel;
    ExteriaBarButton *_action;
    UIButton *_actionIcon;
    ExteriaSymbol _actionSymbol;
    NSString *_actionLabel;
    NSString *_screenTitle;
    NSString *_classicTitleText;
    NSArray *_classicTitleEntities;
    NSString *_actionTitle;
    void (^_actionHandler)(void);
    BOOL _clearBar;
    UIColor *_barTint;
    BOOL _barShaded;
    BOOL _barOverPhoto;
    CGFloat _profileTitleFade;
    BOOL _symbolAction;
}
@end

@implementation ExteriaGiftScreen

@synthesize session = _session;
@synthesize avatars = _avatars;
@synthesize media = _media;
@synthesize screenTitle = _screenTitle;
@synthesize clearBar = _clearBar;
@synthesize barTint = _barTint;

- (id)initWithSession:(ExteriaSession *)session avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media {
    self = [super init];
    if (!self) return nil;
    _session = [session retain];
    _avatars = [avatars retain];
    _media = [media retain];
    return self;
}

- (void)dealloc {
    [_session release];
    [_avatars release];
    [_media release];
    [_screenTitle release];
    [_classicTitleText release];
    [_classicTitleEntities release];
    [_actionTitle release];
    [_actionHandler release];
    [_header release];
    [_headerLine release];
    [_back release];
    [_barTint release];
    [_titleSurface release];
    [_titleLabel release];
    [_action release];
    [_actionIcon release];
    [_actionLabel release];
    [super dealloc];
}

/* the look of the bar for the tint and the shade it is in; set inside an animation block it moves there */
- (void)refreshBarLook {
    if (!_header) return;
    if (ExteriaThemeIsApple()) {
        _header.backgroundColor = [UIColor clearColor];
        _headerLine.hidden = YES;
        _titleSurface.alpha = _barOverPhoto ? 0 : 1 - _profileTitleFade;
        _back.inkColor = ExteriaColorTitle();
        return;
    }
    if (_barOverPhoto) {
        _header.backgroundColor = [UIColor clearColor];
        _headerLine.hidden = YES;
        _titleLabel.alpha = 0;
        _back.inkColor = [UIColor whiteColor];
        return;
    }
    BOOL tinted = _barTint != nil;
    UIColor *plain = _clearBar ? [UIColor clearColor] : ExteriaColorBar();
    _header.backgroundColor = tinted ? (_barShaded ? _barTint : [UIColor clearColor]) : plain;
    _headerLine.hidden = _clearBar || tinted;
    _titleLabel.alpha = tinted && !_barShaded ? 0 : 1;
    _titleLabel.textColor = tinted ? [UIColor whiteColor] : ExteriaColorTitle();
    /* the arrow has the ink of the dots at the other end of the bar, whatever picture a clear bar lies over */
    _back.inkColor = tinted ? [UIColor whiteColor] : (_clearBar ? ExteriaColorTitle() : nil);
}

- (void)setBarTint:(UIColor *)tint {
    if (tint == _barTint || (tint && [tint isEqual:_barTint])) return;
    [_barTint release];
    _barTint = [tint retain];
    if (ExteriaThemeIsClassic()) return;
    [self refreshBarLook];
    [self refreshActionIcon];
    if (self.isViewLoaded) [self.view setNeedsLayout];
}

- (void)setProfileTitleProgress:(CGFloat)progress {
    if (!ExteriaThemeIsApple()) return;
    _profileTitleFade = 1 - MIN(1, MAX(0, progress));
    _titleSurface.alpha = _barOverPhoto ? 0 : 1 - _profileTitleFade;
}

- (void)setBarOverPhoto:(BOOL)over {
    if (over == _barOverPhoto) return;
    _barOverPhoto = over;
    if (ExteriaThemeIsClassic()) return;
    [self refreshActionIcon];
    [self refreshBarLook];
}

- (void)setBarShaded:(BOOL)shaded animated:(BOOL)animated {
    if (shaded == _barShaded) return;
    _barShaded = shaded;
    if (ExteriaThemeIsClassic() || !_barTint) return;
    [self refreshActionIcon];
    if (!animated || ExteriaReduceMotionEnabled()) {
        [self refreshBarLook];
        return;
    }
    [UIView animateWithDuration:0.42 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ [self refreshBarLook]; } completion:nil];
}

- (void)setScreenTitle:(NSString *)title {
    if (title == _screenTitle) return;
    [_screenTitle release];
    _screenTitle = [title copy];
    self.title = _screenTitle;
    _titleLabel.text = _screenTitle;
    [self showClassicTitle];
}

/* the name in the classic bar is drawn by the app's own label: the system title shows boxes for the letters of a styled nick and has no emoji of the app. the bar centers the view
   between its buttons, so on a phone it is as wide as what is left beside them */
- (void)showClassicTitle {
    if (!ExteriaThemeIsClassic() || !self.isViewLoaded) return;
    NSString *text = _classicTitleText.length ? _classicTitleText : _screenTitle;
    UIView *title = nil;
    if (text.length) {
        CGSize screen = [UIScreen mainScreen].bounds.size;
        CGFloat width = ExteriaIsPad() ? 420 : MIN(190, MIN(screen.width, screen.height) - 2 * 92);
        title = ExteriaClassicTitleViewWithStatusWidth(text, nil, 0, width);
        if (_classicTitleText.length) {
            for (UIView *view in title.subviews) {
                if (![view isKindOfClass:[ExteriaEmojiLabel class]]) continue;
                ExteriaEmojiLabel *label = (ExteriaEmojiLabel *)view;
                label.entities = _classicTitleEntities;
                /* the name in the body keeps every character it has a font for, so the title does not cut them either */
                label.dropsUndrawable = NO;
            }
        }
    }
    self.navigationItem.titleView = title;
}

- (void)setClassicTitleText:(NSString *)text entities:(NSArray *)entities {
    [_classicTitleText release];
    _classicTitleText = [text copy];
    [_classicTitleEntities release];
    _classicTitleEntities = [entities copy];
    [self showClassicTitle];
}

- (void)refreshClassicTitle {
    for (UIView *view in self.navigationItem.titleView.subviews) [view setNeedsDisplay];
}

- (void)setActionTitle:(NSString *)title handler:(void (^)(void))handler {
    /* the classic load path passes these ivars back into the setter */
    NSString *copiedTitle = [title copy];
    void (^copiedHandler)(void) = [handler copy];
    [_actionTitle release];
    _actionTitle = copiedTitle;
    [_actionHandler release];
    _actionHandler = copiedHandler;
    _symbolAction = NO;
    if (ExteriaThemeIsClassic()) {
        self.navigationItem.rightBarButtonItem = title ? [[[UIBarButtonItem alloc] initWithTitle:title style:UIBarButtonItemStyleBordered
                                                                                          target:self action:@selector(actionTapped)] autorelease] : nil;
        return;
    }
    _action.title = title ? title : @"";
    _action.hidden = title == nil;
    [self refreshActionIcon];
    if (self.isViewLoaded) [self.view setNeedsLayout];
}

- (void)setActionSymbol:(ExteriaSymbol)symbol label:(NSString *)label handler:(void (^)(void))handler {
    void (^copiedHandler)(void) = [handler copy];
    NSString *copiedLabel = [label copy];
    [_actionHandler release];
    _actionHandler = copiedHandler;
    _symbolAction = handler != nil;
    [_actionTitle release]; _actionTitle = nil;
    _action.hidden = YES;
    [_actionLabel release];
    _actionLabel = copiedLabel;
    _actionSymbol = symbol;
    if (ExteriaThemeIsClassic()) {
        self.navigationItem.rightBarButtonItem = handler ? [[[UIBarButtonItem alloc] initWithImage:ExteriaSymbolImage(symbol, 22, [UIColor whiteColor])
                                                                                              style:UIBarButtonItemStyleBordered target:self
                                                                                             action:@selector(actionTapped)] autorelease] : nil;
        self.navigationItem.rightBarButtonItem.accessibilityLabel = label;
        return;
    }
    [self refreshActionIcon];
}

/* the bar is built in loadView, so a symbol set before it waits there */
- (void)refreshActionIcon {
    if (!_header) return;
    if (!_symbolAction || !_actionHandler) {
        [_actionIcon removeFromSuperview];
        [_actionIcon release];
        _actionIcon = nil;
        return;
    }
    if (!_actionIcon) {
        _actionIcon = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        _actionIcon.contentMode = UIViewContentModeCenter;
        if (ExteriaThemeIsApple()) ExteriaAppleSurface(_actionIcon, 20);
        [_actionIcon addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [_header addSubview:_actionIcon];
    }
    [_actionIcon setImage:ExteriaSymbolImage(_actionSymbol, 24, !ExteriaThemeIsApple() && (_barOverPhoto || (_barTint && !_barShaded)) ? [UIColor whiteColor] : ExteriaColorTitle()) forState:UIControlStateNormal];
    _actionIcon.accessibilityLabel = _actionLabel;
    [self.view setNeedsLayout];
}

- (CGPoint)actionSymbolAnchor {
    UIEdgeInsets insets = ExteriaLayoutInsets(self);
    /* the classic style has its bar above the screen, so its insets already end under it; the modern bar is drawn inside */
    return CGPointMake(self.view.bounds.size.width - insets.right - 8, ExteriaThemeIsClassic() ? insets.top + 4 : insets.top + BAR_HEIGHT);
}

- (void)actionTapped {
    if (_actionHandler) _actionHandler();
}

- (void)goBack {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)loadView {
    UIView *root = [[[UIView alloc] initWithFrame:[[UIScreen mainScreen] bounds]] autorelease];
    root.backgroundColor = ExteriaColorScreen();
    root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view = root;
    [self buildBodyInView:root];
    if (ExteriaThemeIsClassic()) {
        self.title = _screenTitle;
        [self showClassicTitle];
        if (_actionTitle) [self setActionTitle:_actionTitle handler:_actionHandler];
        return;
    }
    _header = ExteriaThemeIsApple() ? [[ExteriaGiftHeader alloc] init] : [[UIView alloc] init];
    _header.backgroundColor = _clearBar ? [UIColor clearColor] : ExteriaColorBar();
    [root addSubview:_header];
    _headerLine = [[UIView alloc] init];
    _headerLine.backgroundColor = ExteriaColorHairline();
    _headerLine.hidden = _clearBar;
    [_header addSubview:_headerLine];
    _back = [[ExteriaBarButton alloc] init];
    _back.chevron = !self.showsCloseButton;
    if (self.showsCloseButton) {
        UIImageView *close = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(ExteriaSymbolClose, 18, ExteriaColorTitle())] autorelease];
        close.contentMode = UIViewContentModeCenter;
        close.frame = CGRectMake(0, 0, 44, 44);
        [_back addSubview:close];
    }
    _back.title = @"";
    [_back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_header addSubview:_back];
    /* the title may be the name of a person, with emoji, which a plain label draws as boxes */
    _titleLabel = [[ExteriaEmojiLabel alloc] init];
    _titleLabel.dropsUndrawable = YES;
    _titleLabel.textColor = ExteriaColorTitle();
    _titleLabel.textAlignment = ExteriaTextAlignmentCenter;
    _titleLabel.font = ExteriaFontSemibold(17);
    _titleLabel.text = _screenTitle;
    _titleLabel.hidden = _clearBar;
    if (ExteriaThemeIsApple() && !_clearBar) {
        _titleSurface = [[UIView alloc] init];
        _titleSurface.userInteractionEnabled = NO;
        ExteriaAppleSurface(_titleSurface, 20);
        [_header addSubview:_titleSurface];
        [_titleSurface addSubview:_titleLabel];
    } else {
        [_header addSubview:_titleLabel];
    }
    [self refreshBarLook];
    _action = [[ExteriaBarButton alloc] init];
    _action.bold = YES;
    _action.title = _actionTitle ? _actionTitle : @"";
    _action.hidden = _actionTitle == nil;
    [_action addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
    if (ExteriaThemeIsApple()) {
        _back.accessibilityLabel = NSLocalizedString(self.showsCloseButton ? @"story.close" : @"phone.back", nil);
        ExteriaAppleSurface(_back, 22);
        ExteriaAppleSurface(_action, 20);
        _titleLabel.backgroundColor = [UIColor clearColor];
    }
    [_header addSubview:_action];
    [self refreshActionIcon];
}

- (void)buildBodyInView:(UIView *)root {
    (void)root;
}

- (void)layoutBody:(CGRect)body {
    (void)body;
}

- (CGRect)bodyFrame {
    CGSize size = self.view.bounds.size;
    UIEdgeInsets insets = ExteriaLayoutInsets(self);
    CGFloat top = insets.top + (ExteriaThemeIsApple() ? 52 : (ExteriaThemeIsClassic() ? 0 : BAR_HEIGHT));
    /* the body stands in one column; a layoutBody: places what is not inside its own scroll view or grid from the body's origin, not from zero */
    CGRect column = ExteriaContentColumn(size, insets, EXTERIA_COLUMN_PAGE);
    return CGRectMake(column.origin.x, top, column.size.width, size.height - top);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    UIEdgeInsets insets = ExteriaLayoutInsets(self);
    if (!ExteriaThemeIsClassic()) {
        CGFloat height = insets.top + (ExteriaThemeIsApple() ? 52 : BAR_HEIGHT);
        _header.frame = CGRectMake(0, 0, size.width, height);
        _headerLine.frame = CGRectMake(0, height - 1.0 / ExteriaScreenScale(), size.width, 1.0 / ExteriaScreenScale());
        CGRect column = ExteriaContentColumn(size, insets, EXTERIA_COLUMN_PAGE);
        CGFloat left = column.origin.x, edge = CGRectGetMaxX(column);
        BOOL alone = self.tabRoot || ExteriaIsDetailRoot(self);
        _back.hidden = alone;
        _back.frame = CGRectMake(left, insets.top, 52, BAR_HEIGHT);
        CGFloat actionWidth = _action.hidden ? 0 : MIN(column.size.width * 0.42, ceil([_action.title sizeWithFont:ExteriaFontSemibold(17)].width) + 28);
        if (ExteriaThemeIsApple()) {
            CGFloat y = insets.top + 2;
            CGFloat trailing = MAX(_actionIcon ? 40 : 0, actionWidth);
            _back.hidden = alone || self.navigationController == nil;
            _back.frame = self.showsCloseButton && !actionWidth ? CGRectMake(edge - 54, y + 6, 44, 44) : CGRectMake(left + 8, y - 2, 44, 44);
            _action.frame = CGRectMake(edge - 8 - actionWidth, y, actionWidth, 40);
            _actionIcon.frame = CGRectMake(edge - 48, y, 40, 40);
            _titleSurface.frame = ExteriaAppleTitleFrame(column, y, _back.hidden ? 8 : 60, trailing ? trailing + 16 : 8, 260);
            if (_titleSurface) _titleLabel.frame = CGRectInset(_titleSurface.bounds, 8, 0);
        } else {
            CGFloat rightSpace = MAX(_actionIcon ? 56 : 0, actionWidth) + 8;
            CGFloat leftSpace = alone ? 8 : 56;
            CGFloat side = MAX(leftSpace, rightSpace);
            CGFloat centeredWidth = MAX(0, column.size.width - 2 * side);
            CGFloat titleWidth = ceil([_screenTitle sizeWithFont:ExteriaFontSemibold(17)].width);
            CGFloat titleLeft = left + (titleWidth <= centeredWidth ? side : leftSpace);
            CGFloat titleRight = edge - (titleWidth <= centeredWidth ? side : rightSpace);
            _titleLabel.frame = CGRectMake(titleLeft, insets.top, MAX(0, titleRight - titleLeft), BAR_HEIGHT);
            _action.frame = CGRectMake(edge - actionWidth, insets.top, actionWidth, BAR_HEIGHT);
            _actionIcon.frame = CGRectMake(edge - 56, insets.top, 52, BAR_HEIGHT);
        }
    }
    [self layoutBody:[self bodyFrame]];
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation { return ExteriaAllowsOrientation(orientation); }
- (BOOL)shouldAutorotate { return YES; }

/* the armv7 sdk declares this as NSUInteger and the arm64 sdk as the mask enum */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmismatched-return-types"
- (NSUInteger)supportedInterfaceOrientations { return ExteriaOrientationMask(); }
#pragma clang diagnostic pop

@end
