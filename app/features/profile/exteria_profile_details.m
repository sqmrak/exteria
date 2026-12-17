#import "exteria_profile_details.h"
#import <QuartzCore/QuartzCore.h>
#import "exteria_theme.h"
#import "exteria_emoji_label.h"
#import "exteria_blur.h"
#import "exteria_browser_settings.h"
#import "exteria_string_drawing.h"
#import "exteria_platform.h"
#import "exteria_weak_reference.h"
#import "exteria_qr_view.h"
#import "exteria_gram_qr_motion.h"
#include "exteria_qr.h"

static NSString *gram_number(int64_t value) {
    NSString *number = [NSString stringWithFormat:@"%lld.%09lld", (long long)(value / 1000000000), (long long)(value % 1000000000)];
    while ([number hasSuffix:@"0"]) number = [number substringToIndex:number.length - 1];
    if ([number hasSuffix:@"."]) number = [number substringToIndex:number.length - 1];
    return number;
}

static NSString *gram_amount(int64_t value) {
    return [gram_number(value) stringByAppendingString:@" GRAM"];
}

static UIButton *detail_button(UIView *parent, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.titleLabel.font = ExteriaFontSemibold(16);
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    [button setTitleColor:ExteriaColorAccent() forState:UIControlStateNormal];
    [button setTitleColor:ExteriaColorSecondary() forState:UIControlStateHighlighted];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [parent addSubview:button];
    return button;
}

static UILabel *detail_label(UIView *parent, UIFont *font, UIColor *color) {
    UILabel *label = [[[UILabel alloc] init] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.font = font;
    label.textColor = color;
    label.textAlignment = ExteriaTextAlignmentCenter;
    label.numberOfLines = 0;
    [parent addSubview:label];
    return label;
}

static NSString *clock_text(int minute) {
    return [NSString stringWithFormat:@"%02d:%02d", minute / 60, minute % 60];
}

static NSString *day_text(const exteria_work_hours *hours, int day, int offset, BOOL editing) {
    NSMutableArray *ranges = [NSMutableArray array];
    int start = -1;
    for (int i = 0; i <= 1440; ++i) {
        int minute = (day * 1440 + i - offset + EXTERIA_WEEK_MINUTES) % EXTERIA_WEEK_MINUTES;
        if (i < 1440 && exteria_work_open(hours, minute)) {
            if (start < 0) start = i;
        } else if (start >= 0) {
            if (!editing && !start && i == 1440) return NSLocalizedString(@"hours.always", nil);
            [ranges addObject:[NSString stringWithFormat:editing ? @"%@-%@" : @"%@ – %@", clock_text(start), clock_text(i)]];
            start = -1;
        }
    }
    return ranges.count ? [ranges componentsJoinedByString:@", "] : (editing ? @"" : NSLocalizedString(@"hours.closed", nil));
}

@interface ExteriaDetailSheet : UIView {
    UIScrollView *_scroll;
    UIView *_panel;
    UIButton *_close;
    UIButton *_action;
    UILabel *_title;
    UILabel *_body;
    UIView *_card;
    CAGradientLayer *_gradient;
    UIImageView *_diamond;
    UILabel *_balance;
    UILabel *_address;
    ExteriaEmojiLabel *_holder;
    UILabel *_unit;
    UILabel *_usd;
    UILabel *_glint;
    UIButton *_chip;
    UIButton *_money;
    ExteriaSession *_session;
    NSUInteger _receiveGeneration;
    UIControl *_shade;
    UIView *_receive;
    UIView *_paper;
    CAGradientLayer *_blue;
    UIButton *_dismiss;
    UIButton *_copy;
    UIButton *_buy;
    UILabel *_hint;
    ExteriaGramQrMotion *_motion;
    ExteriaQrView *_qr;
    exteria_work_hours _hours;
    BOOL _local;
    NSString *_account;
    ExteriaWeakReference *_weak;
    CGRect _origin;
}
- (void)showFrom:(UIView *)source;
- (void)showWallet:(exteria_wallet)wallet session:(ExteriaSession *)session own:(BOOL)own owner:(NSString *)owner;
- (void)showHours:(exteria_work_hours)hours;
@end

@implementation ExteriaDetailSheet

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.accessibilityViewIsModal = YES;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.48];
    _scroll = [[[UIScrollView alloc] initWithFrame:self.bounds] autorelease];
    [self addSubview:_scroll];
    _panel = [[[UIView alloc] init] autorelease];
    _panel.backgroundColor = ExteriaColorCard();
    _panel.layer.cornerRadius = ExteriaThemeIsClassic() ? 9 : (ExteriaThemeIsApple() ? 26 : 16);
    [_scroll addSubview:_panel];
    _close = detail_button(_panel, self, @selector(close));
    [_close setTitle:NSLocalizedString(@"story.close", nil) forState:UIControlStateNormal];
    _title = detail_label(_panel, ExteriaFontBold(19), ExteriaColorTitle());
    _body = detail_label(_panel, ExteriaFontRegular(15), ExteriaColorTitle());
    _action = detail_button(_panel, self, @selector(action));
    return self;
}

- (void)dealloc {
    [_weak clear];
    [_weak release];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_session release];
    [_account release];
    [super dealloc];
}

- (void)showHours:(exteria_work_hours)hours {
    _hours = hours;
    NSString *name = [NSString stringWithUTF8String:hours.zone];
    NSTimeZone *zone = name ? [NSTimeZone timeZoneWithName:name] : nil;
    NSTimeZone *local = [NSTimeZone localTimeZone];
    int offset = zone ? (int)(local.secondsFromGMT - zone.secondsFromGMT) / 60 : 0;
    _action.hidden = !offset;
    [_action setTitle:NSLocalizedString(_local ? @"hours.business" : @"hours.local", nil) forState:UIControlStateNormal];
    _title.text = NSLocalizedString(@"hours.title", nil);
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    NSArray *names = formatter.weekdaySymbols;
    NSMutableString *text = [NSMutableString stringWithString:(_local ? local.name : name) ?: @""];
    for (int day = 0; day < 7; ++day) {
        [text appendFormat:@"\n\n%@\n%@", [names objectAtIndex:(day + 1) % 7], day_text(&_hours, day, _local ? offset : 0, NO)];
    }
    _body.text = text;
    [self setNeedsLayout];
}

- (void)action {
    if (_account) {
        [UIPasteboard generalPasteboard].string = _account;
        [_action setTitle:NSLocalizedString(@"profile.copied", nil) forState:UIControlStateNormal];
    } else {
        _local = !_local;
        [self showHours:_hours];
    }
}

- (void)history:(NSArray *)rows error:(NSString *)error {
    if (error || !rows.count) _body.text = error ?: NSLocalizedString(@"gram.nohistory", nil);
    else {
        NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
        formatter.dateStyle = NSDateFormatterShortStyle;
        formatter.timeStyle = NSDateFormatterShortStyle;
        NSMutableString *text = [NSMutableString stringWithString:NSLocalizedString(@"gram.history", nil)];
        for (NSDictionary *row in rows) {
            NSString *sign = [[row objectForKey:@"incoming"] boolValue] ? @"+" : @"−";
            if ([[row objectForKey:@"failed"] boolValue]) sign = NSLocalizedString(@"gram.failed", nil);
            [text appendFormat:@"\n\n%@\n%@ %@", [formatter stringFromDate:[row objectForKey:@"date"]], sign,
                gram_amount([[row objectForKey:@"amount"] longLongValue])];
        }
        _body.text = text;
    }
    [self setNeedsLayout];
}

- (void)showWallet:(exteria_wallet)wallet session:(ExteriaSession *)session own:(BOOL)own owner:(NSString *)owner {
    _account = [[NSString alloc] initWithUTF8String:wallet.address];
    if (own) _session = [session retain];
    _panel.backgroundColor = [UIColor clearColor];
    _title.text = NSLocalizedString(own ? @"gram.public.own" : @"gram.public", nil);
    _title.font = ExteriaFontRegular(14);
    _title.textColor = [UIColor colorWithWhite:1 alpha:0.72];
    _body.textColor = [UIColor whiteColor];
    [_close setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_action setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _money = detail_button(_panel, self, @selector(openMoney));
    [_money setTitle:NSLocalizedString(own ? @"gram.money" : @"gram.copy", nil) forState:UIControlStateNormal];
    [_money setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _money.backgroundColor = ExteriaColorOfRGB(0x178fe6);
    _money.layer.cornerRadius = ExteriaThemeIsClassic() ? 9 : 22;
    _card = [[[UIView alloc] init] autorelease];
    _card.clipsToBounds = YES;
    _card.layer.cornerRadius = ExteriaThemeIsClassic() ? 8 : 18;
    [_panel addSubview:_card];
    _gradient = [CAGradientLayer layer];
    _gradient.colors = [NSArray arrayWithObjects:(id)ExteriaColorOfRGB(0x0477e8).CGColor, (id)ExteriaColorOfRGB(0x13a9ff).CGColor,
        (id)ExteriaColorOfRGB(0x0068cf).CGColor, (id)ExteriaColorOfRGB(0x1497fe).CGColor, nil];
    _gradient.startPoint = CGPointMake(0, 0.3);
    _gradient.endPoint = CGPointMake(1, 0.7);
    _card.layer.borderWidth = 1;
    _card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.24].CGColor;
    [_card.layer addSublayer:_gradient];
    _diamond = [[[UIImageView alloc] initWithImage:[UIImage imageNamed:@"gram-card.png"]] autorelease];
    [_card addSubview:_diamond];
    _diamond.contentMode = UIViewContentModeScaleAspectFit;
    _balance = detail_label(_card, ExteriaFontSemibold(23), [UIColor whiteColor]);
    _balance.numberOfLines = 1;
    _balance.adjustsFontSizeToFitWidth = YES;
    int64_t visible = exteria_gram_display_balance(wallet.balance);
    _balance.text = gram_number(visible);
    _unit = detail_label(_card, ExteriaFontSemibold(23), ExteriaColorOfRGB(0x6ddcff));
    _unit.text = @"GRAM";
    _unit.numberOfLines = 1;
    if (!ExteriaReduceMotionEnabled()) {
        _glint = detail_label(_card, _unit.font, [UIColor colorWithWhite:1 alpha:0.72]);
        _glint.text = _unit.text;
        _glint.numberOfLines = 1;
        CAGradientLayer *mask = [CAGradientLayer layer];
        mask.colors = [NSArray arrayWithObjects:(id)[UIColor clearColor].CGColor, (id)[UIColor whiteColor].CGColor,
                       (id)[UIColor clearColor].CGColor, nil];
        mask.startPoint = CGPointMake(0, 0.4);
        mask.endPoint = CGPointMake(1, 0.6);
        _glint.layer.mask = mask;
        CABasicAnimation *sweep = [CABasicAnimation animationWithKeyPath:@"position.x"];
        sweep.fromValue = @(-130);
        sweep.toValue = @350;
        sweep.duration = 4;
        sweep.repeatCount = HUGE_VALF;
        [mask addAnimation:sweep forKey:@"gram.shimmer"];
    }
    _usd = detail_label(_card, ExteriaFontMedium(14), ExteriaColorOfRGB(0x87efff));
    _usd.numberOfLines = 1;
    _usd.textAlignment = ExteriaTextAlignmentLeft;
    _usd.adjustsFontSizeToFitWidth = YES;
    if (!wallet.balance) _usd.text = @"$0.00";
    else {
        ExteriaWeakReference *weak = _weak;
        [session loadGramUsdRate:^(double rate, NSString *error) {
            ExteriaDetailSheet *sheet = weak.target;
            if (!sheet) return;
            double cents = round((double)wallet.balance / 1000000000.0 * rate * 100.0);
            if (error || !isfinite(cents)) {
                NSLog(@"exteria: USD equivalent unavailable: %@", error ?: @"invalid amount");
                return;
            }
            sheet->_usd.text = [NSString stringWithFormat:@"$%.2f", cents / 100.0];
        }];
    }
    _holder = [[[ExteriaEmojiLabel alloc] init] autorelease];
    _holder.font = ExteriaFontSemibold(13);
    _holder.textColor = [UIColor whiteColor];
    _holder.dropsUndrawable = YES;
    _holder.text = owner;
    _holder.numberOfLines = 1;
    _holder.textAlignment = ExteriaTextAlignmentLeft;
    [_card addSubview:_holder];
    _chip = detail_button(_card, self, @selector(toggleQR));
    _chip.backgroundColor = [UIColor colorWithWhite:1 alpha:0.92];
    _chip.layer.cornerRadius = 9;
    _chip.accessibilityLabel = NSLocalizedString(@"profile.qr", nil);
    [_chip setImage:ExteriaSymbolImage(ExteriaSymbolQr, 22, ExteriaColorOfRGB(0x34506b)) forState:UIControlStateNormal];
    _address = detail_label(_card, [UIFont fontWithName:@"Courier-Bold" size:10], [UIColor colorWithWhite:0 alpha:0.52]);
    _address.transform = CGAffineTransformMakeRotation(M_PI_2);
    _address.numberOfLines = 2;
    _address.text = [NSString stringWithFormat:@"%@\n%@", [_account substringToIndex:24], [_account substringFromIndex:24]];
    [_action setTitle:NSLocalizedString(@"gram.copy", nil) forState:UIControlStateNormal];
    NSString *url = [@"ton://transfer/" stringByAppendingString:_account];
    uint8_t modules[EXTERIA_QR_MAX_MODULES];
    int side = 0;
    if (exteria_qr_encode_min_version((const uint8_t *)url.UTF8String, strlen(url.UTF8String), EXTERIA_QR_LOGO_MIN_VERSION,
            modules, sizeof(modules), &side, NULL) == EXTERIA_OK) {
        _qr = [[[ExteriaQrView alloc] init] autorelease];
        _qr.paperColor = [UIColor whiteColor];
        _qr.stillMode = ExteriaReduceMotionEnabled();
        _qr.metallic = ExteriaThemeIsClassic();
        [_qr setModules:[NSData dataWithBytes:modules length:side * side] side:side animated:NO];
        [_qr setModuleTopColor:[UIColor blackColor] bottomColor:[UIColor blackColor]];
        _qr.centerImage = [UIImage imageNamed:@"gram-card.png"];
        _shade = [[[UIControl alloc] init] autorelease];
        _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.38];
        [_shade addTarget:self action:@selector(toggleQR) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_shade];
        _shade.hidden = YES;
        _receive = [[[UIView alloc] init] autorelease];
        _receive.clipsToBounds = YES;
        _receive.layer.cornerRadius = 24;
        _receive.accessibilityViewIsModal = YES;
        [self addSubview:_receive];
        _receive.hidden = YES;
        _blue = [CAGradientLayer layer];
        _blue.colors = [NSArray arrayWithObjects:(id)ExteriaColorOfRGB(0x008bea).CGColor, (id)ExteriaColorOfRGB(0x4abafa).CGColor, nil];
        [_receive.layer addSublayer:_blue];
        _dismiss = detail_button(_receive, self, @selector(toggleQR));
        [_dismiss setImage:ExteriaSymbolImage(ExteriaSymbolClose, 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        _dismiss.accessibilityLabel = NSLocalizedString(@"story.close", nil);
        _paper = [[[UIView alloc] init] autorelease];
        _paper.backgroundColor = [UIColor whiteColor];
        _paper.layer.cornerRadius = 20;
        [_receive addSubview:_paper];
        [_paper addSubview:_qr];
        _copy = detail_button(_paper, self, @selector(copyAddress));
        _copy.titleLabel.font = ExteriaFontSemibold(13);
        [_copy setTitle:NSLocalizedString(@"gram.copy", nil) forState:UIControlStateNormal];
        [_copy setTitleColor:ExteriaColorOfRGB(0x087dc4) forState:UIControlStateNormal];
        _copy.backgroundColor = ExteriaColorOfRGB(0xeff8fe);
        _copy.layer.cornerRadius = 14;
        _motion = [[[ExteriaGramQrMotion alloc] initWithAddress:_account] autorelease];
        [_receive addSubview:_motion];
        _hint = detail_label(_receive, ExteriaFontRegular(14), [UIColor whiteColor]);
        _hint.text = NSLocalizedString(@"gram.receive", nil);
        if (own) {
            _buy = detail_button(_receive, self, @selector(buy));
            [_buy setTitle:NSLocalizedString(@"gram.buy", nil) forState:UIControlStateNormal];
            [_buy setTitleColor:ExteriaColorOfRGB(0x087dc4) forState:UIControlStateNormal];
            _buy.backgroundColor = [UIColor whiteColor];
            _buy.layer.cornerRadius = 22;
        }
    } else {
        _chip.hidden = YES;
        NSLog(@"exteria: could not encode Gram address");
    }
}

- (void)layoutReceive {
    if (!_receive || !CGAffineTransformIsIdentity(_receive.transform)) return;
    CGFloat width = MIN(480, self.bounds.size.width);
    CGFloat height = self.bounds.size.height;
    CGFloat footer = _buy ? 140 : 88;
    CGFloat side = floor(MIN(MIN(width * 0.58, 244), height - footer - 90));
    if (side < 120) {
        footer = _buy ? 78 : 24;
        side = floor(MIN(174, height - footer - 84));
    }
    _hint.hidden = footer < 88;
    CGFloat span = side + 84 + footer;
    _receive.frame = CGRectMake(floor((self.bounds.size.width - width) / 2), height - span, width, span + 24);
    _shade.frame = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _blue.frame = _receive.bounds;
    [CATransaction commit];
    _dismiss.frame = CGRectMake(4, 2, 46, 46);
    _paper.frame = CGRectMake(floor((width - side) / 2), 46, side, side + 34);
    _qr.frame = CGRectMake(4, 4, side - 8, side - 8);
    _copy.frame = CGRectMake(9, side - 2, side - 18, 30);
    [_qr layoutIfNeeded];
    [_motion layoutAroundPaper:_paper.frame code:[_qr convertRect:_qr.logoFrame toView:_paper]];
    _hint.frame = CGRectMake(20, side + 99, width - 40, 45);
    _buy.frame = CGRectMake(12, span - 72, width - 24, 44);
}

- (void)toggleQR {
    BOOL opening = _receive.hidden;
    ++_receiveGeneration;
    [_motion setRunning:opening];
    _buy.enabled = YES;
    _receive.userInteractionEnabled = NO;
    _shade.userInteractionEnabled = NO;
    if (opening) {
        [self layoutReceive];
        _shade.alpha = 0;
        _receive.transform = CGAffineTransformMakeTranslation(0, _receive.bounds.size.height);
        _shade.hidden = _receive.hidden = NO;
    }
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.28 animations:^{
        _shade.alpha = opening ? 1 : 0;
        _receive.transform = opening ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, _receive.bounds.size.height);
    } completion:^(BOOL finished) {
        _shade.hidden = _receive.hidden = !opening;
        _receive.transform = CGAffineTransformIdentity;
        _receive.userInteractionEnabled = _shade.userInteractionEnabled = YES;
        [self setNeedsLayout];
    }];
}

- (void)copyAddress {
    [UIPasteboard generalPasteboard].string = _account;
    [_copy setTitle:NSLocalizedString(@"profile.copied", nil) forState:UIControlStateNormal];
}

- (void)buy {
    NSUInteger generation = _receiveGeneration;
    _buy.enabled = NO;
    ExteriaWeakReference *weak = _weak;
    [_session loadGramPurchaseForAddress:_account completion:^(NSURL *url, NSString *error) {
        ExteriaDetailSheet *sheet = weak.target;
        if (!sheet || generation != sheet->_receiveGeneration) return;
        sheet->_buy.enabled = YES;
        if (!sheet.window || sheet->_receive.hidden || !sheet->_receive.userInteractionEnabled) return;
        NSString *choice = ExteriaBrowserChoice();
        if ([choice isEqualToString:@"exteria"]) choice = @"safari";
        if (error || !ExteriaBrowserOpenExternal(url, choice))
            ExteriaGiftAlert(NSLocalizedString(@"gram.wallet", nil), error ?: NSLocalizedString(@"gram.unavailable", nil));
    }];
}

- (void)openMoney {
    if (!_session) {
        [UIPasteboard generalPasteboard].string = _account;
        [_money setTitle:NSLocalizedString(@"profile.copied", nil) forState:UIControlStateNormal];
        return;
    }
    _money.hidden = YES;
    _body.text = NSLocalizedString(@"profile.loading", nil);
    [self setNeedsLayout];
    [self layoutIfNeeded];
    [_scroll scrollRectToVisible:[_body convertRect:_body.bounds toView:_scroll] animated:!ExteriaReduceMotionEnabled()];
    ExteriaWeakReference *weak = _weak;
    [_session loadGramHistory:^(NSArray *items, NSString *error) {
        [(ExteriaDetailSheet *)weak.target history:items error:error];
    }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _scroll.frame = self.bounds;
    CGFloat width = MIN(410, self.bounds.size.width - 24);
    CGFloat inner = width - 32;
    CGFloat y = 52;
    _title.frame = CGRectMake(8, 8, width - 16, 40);
    if (_card) {
        CGFloat screen = self.bounds.size.height;
        CGFloat height = floor(inner * 0.605);
        _title.frame = CGRectMake(18, MAX(30, floor(screen * 0.08)), width - 36, 58);
        y = MAX(CGRectGetMaxY(_title.frame) + 10, floor((screen - height) / 2));
        _card.frame = CGRectMake(16, y, inner, height);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _gradient.frame = _card.bounds;
        [CATransaction commit];
        _diamond.frame = CGRectMake(18, height / 2 - 22, 24, 24);
        CGFloat available = inner - 150;
        CGFloat natural = ExteriaStringSize(_balance.text, ExteriaFontSemibold(23)).width + ExteriaStringSize(_unit.text, ExteriaFontSemibold(23)).width + 8;
        CGFloat fontSize = MAX(12, MIN(23, floor(23 * available / natural)));
        _balance.font = _unit.font = ExteriaFontSemibold(fontSize);
        _glint.font = _unit.font;
        CGFloat unitWidth = ceil(ExteriaStringSize(_unit.text, _unit.font).width) + 2;
        CGFloat valueWidth = MIN(available - unitWidth - 5, ceil(ExteriaStringSize(_balance.text, _balance.font).width) + 2);
        _balance.frame = CGRectMake(48, height / 2 - 28, valueWidth, 36);
        _unit.frame = CGRectMake(CGRectGetMaxX(_balance.frame) + 5, _balance.frame.origin.y, unitWidth, 36);
        _glint.frame = _unit.frame;
        _glint.layer.mask.bounds = CGRectMake(0, 0, 42, 36);
        _glint.layer.mask.position = CGPointMake(-40, 18);
        _usd.frame = CGRectMake(20, height / 2 + 6, inner - 120, 21);
        _holder.frame = CGRectMake(20, height - 38, inner - 66, 26);
        _address.bounds = CGRectMake(0, 0, height - 14, 28);
        _address.center = CGPointMake(inner - 18, height / 2);
        _chip.frame = CGRectMake(inner - 92, height / 2 - 25, 48, 36);
        y = CGRectGetMaxY(_card.frame) + 14;
        _action.hidden = !_money.hidden;
        if (!_money.hidden) y = MAX(y, screen - 118);
        [self layoutReceive];
    }
    if (_money && !_money.hidden) {
        CGFloat span = MIN(inner, 248);
        _money.frame = CGRectMake((width - span) / 2, y, span, 44);
        y += 46;
    }
    if (!_action.hidden) {
        _action.frame = CGRectMake(12, y, width - 24, 44);
        y += 44;
    }
    _close.frame = CGRectMake(12, y, width - 24, 44);
    y += 44;
    if (_body.text.length) {
        CGFloat height = ceil([_body sizeThatFits:CGSizeMake(inner, 20000)].height);
        _body.frame = CGRectMake(16, y + 6, inner, height);
        y += height + 18;
    }
    CGFloat inset = _card ? 0 : MAX(28, floor((self.bounds.size.height - y) / 2));
    _panel.frame = CGRectMake(floor((self.bounds.size.width - width) / 2), inset, width, y);
    _scroll.contentSize = CGSizeMake(self.bounds.size.width, inset + y + 28);
}

- (void)animateCardOpening:(BOOL)opening {
    if (!_card || ExteriaReduceMotionEnabled()) return;
    CGFloat scale = MIN(0.7, MAX(0.2, _origin.size.width / _card.bounds.size.height));
    CGPoint slot = CGPointMake(CGRectGetMidX(_origin), CGRectGetMidY(_origin));
    CGFloat travel = _card.bounds.size.width * scale / 2;
    CGPoint end = _card.center;
    CAKeyframeAnimation *move = [CAKeyframeAnimation animationWithKeyPath:@"position"];
    CAKeyframeAnimation *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    CAKeyframeAnimation *clip = [CAKeyframeAnimation animationWithKeyPath:@"bounds"];
    NSMutableArray *points = [NSMutableArray array];
    NSMutableArray *transforms = [NSMutableArray array];
    NSMutableArray *frames = [NSMutableArray array];
    /* the card comes out upright for the first 40%, then turns with the spring of ProfileWalletCardDialog */
    int steps = opening ? 39 : 23;
    for (int i = 0; i <= steps; ++i) {
        double progress = opening ? (double)i / steps : 1 - (double)i / steps;
        double slide = 1 - pow(1 - MIN(1, progress / 0.4), 3);
        double t = MAX(0, (progress - 0.3) / 0.7);
        double frequency = 10 * sqrt(1 - 0.75 * 0.75);
        double spring = 1 - exp(-7.5 * t) * (cos(frequency * t) + 7.5 / frequency * sin(frequency * t));
        CGFloat amount = progress == 1 ? 1 : (opening ? spring : 1 - pow(1 - t, 5));
        CGFloat size = scale + (1 - scale) * amount;
        CGPoint point = CGPointMake(slot.x + (end.x - slot.x) * amount, end.y * amount + (slot.y + travel * slide) * (1 - amount));
        CGRect bounds = _card.bounds;
        bounds.size.width *= slide;
        CATransform3D transform = CATransform3DIdentity;
        transform.m34 = -(1 - amount) / 600;
        transform = CATransform3DRotate(transform, 35 * M_PI / 180 * (1 - amount), 1, 0, 0);
        transform = CATransform3DRotate(transform, -M_PI_2 * (1 - amount), 0, 0, 1);
        transform = CATransform3DScale(transform, size, size, 1);
        [points addObject:[NSValue valueWithCGPoint:point]];
        [transforms addObject:[NSValue valueWithCATransform3D:transform]];
        [frames addObject:[NSValue valueWithCGRect:bounds]];
    }
    move.values = points;
    turn.values = transforms;
    clip.values = frames;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = [NSArray arrayWithObjects:move, turn, clip, nil];
    group.duration = opening ? 0.65 : 0.38;
    [_card.layer addAnimation:group forKey:@"gram.card"];
}

- (void)showFrom:(UIView *)source {
    UIResponder *responder = source;
    while (responder && ![responder isKindOfClass:[UIViewController class]]) responder = responder.nextResponder;
    UIViewController *controller = (UIViewController *)responder;
    UIView *host = controller.navigationController.view ?: controller.view;
    if (!host) return;
    if (_account && source.window) host = source.window;
    self.frame = host.bounds;
    if (_account) {
        UIView *blur = ExteriaBlurBackdrop(host, self.bounds);
        if (blur) {
            blur.autoresizingMask = self.autoresizingMask;
            [self insertSubview:blur belowSubview:_scroll];
        }
        UIView *shade = [[[UIView alloc] initWithFrame:self.bounds] autorelease];
        shade.backgroundColor = [UIColor colorWithWhite:0 alpha:ExteriaThemeIsDark() ? 0.5 : 0.72];
        shade.autoresizingMask = self.autoresizingMask;
        [self insertSubview:shade belowSubview:_scroll];
    }
    [host addSubview:self];
    if (_account) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(hideWallet:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    }
    [self setNeedsLayout];
    [self layoutIfNeeded];
    _origin = [source convertRect:source.bounds toView:_panel];
    [self animateCardOpening:YES];
    self.alpha = 0;
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.18 animations:^{ self.alpha = 1; }];
}

- (void)hideWallet:(NSNotification *)note {
    [self removeFromSuperview];
}

- (void)close {
    self.userInteractionEnabled = NO;
    [self animateCardOpening:NO];
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.38 animations:^{ self.alpha = 0; }
        completion:^(BOOL finished) { [self removeFromSuperview]; }];
}
@end

@implementation ExteriaProfileDetails {
    ExteriaSession *_session;
    ExteriaWeakReference *_weak;
    BOOL _own;
    NSString *_owner;
    NSUInteger _generation;
    UIButton *_gram;
    exteria_work_hours _hours;
    exteria_wallet _wallet;
}

- (id)initWithSession:(ExteriaSession *)session own:(BOOL)own {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _own = own;
    _session = [session retain];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    _gram = detail_button(self, self, @selector(wallet));
    _gram.titleLabel.font = ExteriaFontSemibold(13);
    ExteriaLabelFitToWidth(_gram.titleLabel, 10);
    [_gram setTitleColor:ExteriaColorTitle() forState:UIControlStateNormal];
    _gram.backgroundColor = ExteriaColorCard();
    _gram.layer.cornerRadius = ExteriaThemeIsClassic() ? 8 : 15;
    _gram.layer.borderColor = ExteriaColorHairline().CGColor;
    _gram.layer.borderWidth = ExteriaThemeIsClassic() ? 1 : 0;
    _gram.contentEdgeInsets = UIEdgeInsetsMake(0, 9, 0, 9);
    [self configure:nil];
    return self;
}

- (void)dealloc {
    [_weak clear];
    [_weak release];
    [_owner release];
    [_session release];
    [super dealloc];
}

- (void)updateBalance {
    NSString *title = _wallet.address[0] ? [NSString stringWithFormat:NSLocalizedString(@"gram.balance", nil), gram_number(exteria_gram_display_balance(_wallet.balance))] :
        NSLocalizedString(@"gram.wallet", nil);
    [_gram setTitle:title forState:UIControlStateNormal];
}

- (void)configure:(ExteriaFullUser *)user {
    NSUInteger generation = ++_generation;
    [_owner release];
    _owner = [user.person.name copy];
    _gram.enabled = YES;
    _hours = user ? user.hours : (exteria_work_hours){0};
    _wallet = user ? user.wallet : (exteria_wallet){0};
    self.hidden = !_own && !_wallet.address[0];
    [self updateBalance];
    if (!_own || !user || _wallet.address[0]) return;
    /* a private wallet is absent from the public profile even for its owner */
    ExteriaWeakReference *weak = _weak;
    [_session loadGramWallet:^(exteria_wallet wallet, NSString *error) {
        ExteriaProfileDetails *details = weak.target;
        if (!details || generation != details->_generation) return;
        if (error) {
            NSLog(@"exteria: profile balance unavailable: %@", error);
            return;
        }
        details->_wallet = wallet;
        [details updateBalance];
    }];
}

- (CGFloat)layoutMusic:(UIControl *)music x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width {
    if (music.hidden && self.hidden) return 0;
    CGFloat gap = music.hidden || self.hidden ? 0 : 6;
    CGFloat balance = self.hidden ? 0 : MIN(music.hidden ? width : floor(width * 0.47), MAX(134, ceil([_gram sizeThatFits:CGSizeMake(width, 30)].width)));
    CGFloat song = music.hidden ? 0 : MIN(MAX(0, width - gap - balance), ceil(ExteriaStringSize(music.accessibilityLabel, ExteriaFontSemibold(13)).width) + 56);
    CGFloat left = x + floor((width - song - gap - balance) / 2);
    music.frame = CGRectMake(left, y, song, 30);
    self.frame = CGRectMake(left + song + gap, y, balance, 30);
    _gram.frame = self.bounds;
    return 30;
}

- (void)insertHoursInRows:(NSMutableArray *)rows inlineRange:(BOOL)inlineRange {
    if (!_hours.zone[0]) return;
    NSCalendar *calendar = [[[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar] autorelease];
    NSTimeZone *zone = [NSTimeZone timeZoneWithName:[NSString stringWithUTF8String:_hours.zone]];
    if (zone) calendar.timeZone = zone;
    NSDateComponents *now = [calendar components:NSWeekdayCalendarUnit | NSHourCalendarUnit | NSMinuteCalendarUnit fromDate:[NSDate date]];
    int day = (int)((now.weekday + 5) % 7);
    BOOL open = zone ? exteria_work_open(&_hours, day * 1440 + (int)now.hour * 60 + (int)now.minute) : _hours.open_now;
    NSString *status = NSLocalizedString(open ? @"hours.open" : @"hours.closed", nil);
    NSString *times = zone ? day_text(&_hours, day, 0, NO) : [NSString stringWithUTF8String:_hours.zone];
    NSString *range = [times isEqualToString:status] ? @"›" : [times stringByAppendingString:@"  ›"];
    NSString *value = inlineRange ? [NSString stringWithFormat:@"%@   %@", status, range] : status;
    NSArray *hours = [NSArray arrayWithObjects:NSLocalizedString(@"hours.title", nil), value, inlineRange ? nil : range, nil];
    NSUInteger index = 0;
    for (NSArray *pair in rows) {
        ++index;
        if ([[pair objectAtIndex:0] isEqualToString:NSLocalizedString(@"profile.username", nil)]) break;
    }
    [rows insertObject:hours atIndex:index];
}

- (void)schedule:(UIView *)source {
    ExteriaDetailSheet *sheet = [[[ExteriaDetailSheet alloc] initWithFrame:CGRectZero] autorelease];
    [sheet showHours:_hours];
    [sheet showFrom:source];
}

- (void)presentWallet:(exteria_wallet)wallet error:(NSString *)error {
    _gram.enabled = YES;
    if (!self.window) return;
    if (error) {
        ExteriaGiftAlert(NSLocalizedString(@"gram.wallet", nil), error);
        return;
    }
    ExteriaDetailSheet *sheet = [[[ExteriaDetailSheet alloc] initWithFrame:CGRectZero] autorelease];
    [sheet showWallet:wallet session:_session own:_own owner:_owner];
    [sheet showFrom:_gram];
}

- (void)wallet {
    if (_wallet.address[0]) {
        [self presentWallet:_wallet error:nil];
        return;
    }
    _gram.enabled = NO;
    NSUInteger generation = ++_generation;
    ExteriaWeakReference *weak = _weak;
    [_session loadGramWallet:^(exteria_wallet wallet, NSString *error) {
        ExteriaProfileDetails *details = weak.target;
        if (!details || details->_generation != generation) return;
        if (!error) {
            details->_wallet = wallet;
            [details updateBalance];
        }
        [details presentWallet:wallet error:error];
    }];
}
@end

@interface ExteriaHoursController () <UITextFieldDelegate>
@end

@implementation ExteriaHoursController {
    UIScrollView *_scroll;
    UISwitch *_enabled;
    UILabel *_hint;
    UILabel *_names[8];
    UITextField *_fields[8];
    BOOL _saving;
}
@synthesize hours = _hours, saved = _saved;

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    for (int i = 0; i < 8; ++i) _fields[i].delegate = nil;
    [_saved release];
    [super dealloc];
}

- (void)toggle {
    for (int i = 0; i < 8; ++i) {
        _fields[i].enabled = _enabled.on;
        _fields[i].alpha = _enabled.on ? 1 : 0.5;
    }
}

- (void)buildBodyInView:(UIView *)root {
    self.screenTitle = NSLocalizedString(@"hours.title", nil);
    __block ExteriaHoursController *owner = self;
    [self setActionTitle:NSLocalizedString(@"profile.edit.save", nil) handler:^{ [owner save]; }];
    _scroll = [[[UIScrollView alloc] init] autorelease];
    [root addSubview:_scroll];
    _enabled = [[[UISwitch alloc] init] autorelease];
    _enabled.on = _hours.zone[0] != 0;
    _enabled.accessibilityLabel = self.screenTitle;
    [_enabled addTarget:self action:@selector(toggle) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_enabled];
    _hint = detail_label(_scroll, ExteriaFontRegular(14), ExteriaColorSecondary());
    _hint.text = NSLocalizedString(@"hours.hint", nil);
    _hint.textAlignment = ExteriaTextAlignmentLeft;
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    for (int i = 0; i < 8; ++i) {
        _names[i] = detail_label(_scroll, ExteriaFontSemibold(14), ExteriaColorSecondary());
        _names[i].textAlignment = ExteriaTextAlignmentLeft;
        _names[i].text = i ? [formatter.weekdaySymbols objectAtIndex:i % 7] : NSLocalizedString(@"hours.zone", nil);
        UITextField *field = [[[UITextField alloc] init] autorelease];
        field.delegate = self;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.returnKeyType = UIReturnKeyDone;
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.font = ExteriaFontRegular(16);
        field.textColor = ExteriaColorTitle();
        field.backgroundColor = ExteriaColorCard();
        field.layer.cornerRadius = ExteriaThemeIsClassic() ? 6 : 12;
        field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
        field.leftView = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)] autorelease];
        field.leftViewMode = UITextFieldViewModeAlways;
        field.accessibilityLabel = _names[i].text;
        if (i) {
            field.placeholder = NSLocalizedString(@"hours.closed", nil);
            field.text = day_text(&_hours, i - 1, 0, YES);
        } else {
            field.text = _hours.zone[0] ? [NSString stringWithUTF8String:_hours.zone] : [NSTimeZone localTimeZone].name;
        }
        [_scroll addSubview:field];
        _fields[i] = field;
    }
    [self toggle];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillShowNotification object:nil];
    [center addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillHideNotification object:nil];
}

- (void)layoutBody:(CGRect)body {
    _scroll.frame = body;
    CGFloat width = MIN(480, body.size.width - 32);
    CGFloat x = floor((body.size.width - width) / 2);
    _enabled.frame = CGRectMake(x, 12, _enabled.bounds.size.width, _enabled.bounds.size.height);
    CGFloat left = CGRectGetMaxX(_enabled.frame) + 12;
    CGFloat room = x + width - left;
    _hint.frame = CGRectMake(left, 10, room, ceil([_hint sizeThatFits:CGSizeMake(room, 250)].height));
    CGFloat y = MAX(CGRectGetMaxY(_hint.frame), CGRectGetMaxY(_enabled.frame)) + 12;
    for (int i = 0; i < 8; ++i) {
        _names[i].frame = CGRectMake(x, y, width, 20);
        _fields[i].frame = CGRectMake(x, y + 22, width, 44);
        y += 76;
    }
    _scroll.contentSize = CGSizeMake(body.size.width, y + 12);
}

- (void)keyboard:(NSNotification *)note {
    if (!self.view.window) return;
    CGRect frame = [[note.userInfo objectForKey:UIKeyboardFrameEndUserInfoKey] CGRectValue];
    frame = [self.view convertRect:[self.view.window convertRect:frame fromWindow:nil] fromView:nil];
    CGFloat height = [note.name isEqualToString:UIKeyboardWillHideNotification] ? 0 : MAX(0, CGRectGetMaxY(_scroll.frame) - CGRectGetMinY(frame));
    _scroll.contentInset = UIEdgeInsetsMake(0, 0, height, 0);
    for (int i = 0; i < 8; ++i) {
        if (_fields[i].isFirstResponder) [_scroll scrollRectToVisible:CGRectInset(_fields[i].frame, 0, -6) animated:YES];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return NO;
}

- (BOOL)textField:(UITextField *)field shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)text {
    return field.text.length - range.length + text.length <= 4096;
}

- (void)save {
    if (_saving) return;
    [self.view endEditing:YES];
    exteria_work_hours hours = {0};
    if (_enabled.on) {
        NSString *zone = _fields[0].text;
        if (![NSTimeZone timeZoneWithName:zone] || ![zone getCString:hours.zone maxLength:sizeof(hours.zone) encoding:NSUTF8StringEncoding]) {
            ExteriaGiftAlert(_names[0].text, NSLocalizedString(@"hours.invalidZone", nil));
            return;
        }
        BOOL any = NO;
        for (int i = 1; i < 8; ++i) {
            NSString *text = [_fields[i].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (exteria_work_day_set(&hours, i - 1, text.length ? text.UTF8String : "") != EXTERIA_OK) {
                ExteriaGiftAlert(_names[i].text, NSLocalizedString(@"hours.hint", nil));
                return;
            }
            if (text.length) any = YES;
        }
        if (!any) {
            ExteriaGiftAlert(self.screenTitle, NSLocalizedString(@"hours.required", nil));
            return;
        }
    }
    _saving = YES;
    _scroll.userInteractionEnabled = NO;
    [self retain];
    [self.session updateHours:hours enabled:_enabled.on completion:^(NSString *error) {
        [self autorelease];
        _saving = NO;
        _scroll.userInteractionEnabled = YES;
        if (error) {
            ExteriaGiftAlert(self.screenTitle, ExteriaGiftErrorText(error));
            return;
        }
        if (_saved) _saved();
        if (self.navigationController.topViewController == self) [self goBack];
    }];
}
@end
