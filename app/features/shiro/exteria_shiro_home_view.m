#import "exteria_symbol.h"
#import "exteria_shiro_home_view.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_animation.h"
#import "exteria_apple_surface.h"
#import "exteria_platform.h"
#import "exteria_shiro_fox_field.h"
#import "exteria_shiro_shimmer_label.h"
#import "exteria_shiro_style.h"
#import "exteria_theme.h"

/* the extra large corner of the Material shape scale */
#define CARD_CORNER 28.0

@interface ExteriaShiroShield : UIView {
    ExteriaShiroPowerState _state;
}
@property (nonatomic, assign) ExteriaShiroPowerState state;
@end

@implementation ExteriaShiroShield

@synthesize state = _state;

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [super dealloc];
}

- (void)syncMotion {
    if (!self.window || ExteriaReduceMotionEnabled()) {
        [self.layer removeAnimationForKey:@"shieldPulse"];
        [self.layer removeAnimationForKey:@"shieldChange"];
        return;
    }
    if (_state != ExteriaShiroPowerWorking) {
        [self.layer removeAnimationForKey:@"shieldPulse"];
        return;
    }
    if ([self.layer animationForKey:@"shieldPulse"]) return;
    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pulse.fromValue = [NSNumber numberWithFloat:1];
    pulse.toValue = [NSNumber numberWithFloat:0.92f];
    pulse.duration = 0.72;
    pulse.autoreverses = YES;
    pulse.repeatCount = HUGE_VALF;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.layer addAnimation:pulse forKey:@"shieldPulse"];
}

- (void)motionChanged:(NSNotification *)notification {
    (void)notification;
    [self syncMotion];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    NSString *motion = ExteriaReduceMotionChangedNotification();
    [center removeObserver:self name:UIApplicationDidBecomeActiveNotification object:nil];
    if (motion) [center removeObserver:self name:motion object:nil];
    if (self.window) {
        /* ios can drop the pulse while the tunnel is connecting in the background */
        [center addObserver:self selector:@selector(motionChanged:) name:UIApplicationDidBecomeActiveNotification object:nil];
        if (motion) [center addObserver:self selector:@selector(motionChanged:) name:motion object:nil];
    }
    [self syncMotion];
}

- (void)setState:(ExteriaShiroPowerState)state {
    BOOL changed = _state != state;
    _state = state;
    [self setNeedsDisplay];
    if (changed) [self.layer removeAnimationForKey:@"shieldChange"];
    [self syncMotion];
    if (!changed || !self.window || state == ExteriaShiroPowerWorking || ExteriaReduceMotionEnabled() || ![UIView areAnimationsEnabled]) return;

    BOOL failed = state == ExteriaShiroPowerFailed;
    CAKeyframeAnimation *change = [CAKeyframeAnimation animationWithKeyPath:failed ? @"transform.translation.x" : @"transform.scale"];
    if (failed) {
        change.values = [NSArray arrayWithObjects:@0, @(-5), @4, @(-2), @0, nil];
    } else {
        change.values = [NSArray arrayWithObjects:@0.94, @1.04, @0.99, @1, nil];
    }
    change.duration = failed ? 0.28 : 0.38;
    change.calculationMode = kCAAnimationCubic;
    [self.layer addAnimation:change forKey:@"shieldChange"];
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGFloat scale = self.bounds.size.width / 140;
    CGContextScaleCTM(context, scale, scale);
    UIColor *ink = ExteriaColorAccent();
    if (_state == ExteriaShiroPowerOn) ink = ExteriaColorOfRGB(0x24b77a);
    if (_state == ExteriaShiroPowerFailed) ink = ExteriaColorBadgeRed();
    for (int i = 0; i < 3; ++i) {
        CGRect ring = CGRectInset(CGRectMake(0, 0, 140, 140), 1 + 11 * i, 1 + 11 * i);
        [[ink colorWithAlphaComponent:0.045 + i * 0.025] setFill];
        CGContextFillEllipseInRect(context, ring);
        [[ink colorWithAlphaComponent:0.12] setStroke];
        CGContextStrokeEllipseInRect(context, ring);
    }
    UIBezierPath *shield = [UIBezierPath bezierPath];
    [shield moveToPoint:CGPointMake(70, 32)];
    [shield addLineToPoint:CGPointMake(100, 44)];
    [shield addCurveToPoint:CGPointMake(70, 108) controlPoint1:CGPointMake(100, 76) controlPoint2:CGPointMake(100, 91)];
    [shield addCurveToPoint:CGPointMake(40, 44) controlPoint1:CGPointMake(40, 91) controlPoint2:CGPointMake(40, 76)];
    [shield closePath];
    [ink setFill];
    [shield fill];
    CGContextSaveGState(context);
    [shield addClip];
    [[UIColor colorWithWhite:1 alpha:0.16] setFill];
    CGContextFillEllipseInRect(context, CGRectMake(0, -40, 140, 110));
    CGContextRestoreGState(context);

    [[UIColor whiteColor] set];
    UIBezierPath *mark = [UIBezierPath bezierPath];
    mark.lineWidth = 5;
    mark.lineCapStyle = kCGLineCapRound;
    mark.lineJoinStyle = kCGLineJoinRound;
    switch (_state) {
        case ExteriaShiroPowerOff:
            [mark addArcWithCenter:CGPointMake(70, 70) radius:14 startAngle:-0.9 endAngle:4.04 clockwise:YES];
            [mark moveToPoint:CGPointMake(70, 52)];
            [mark addLineToPoint:CGPointMake(70, 68)];
            break;
        case ExteriaShiroPowerWorking:
            for (int i = 0; i < 3; ++i) CGContextFillEllipseInRect(context, CGRectMake(55 + i * 12, 65, 6, 6));
            return;
        case ExteriaShiroPowerOn:
            [mark moveToPoint:CGPointMake(56, 69)];
            [mark addLineToPoint:CGPointMake(66, 79)];
            [mark addLineToPoint:CGPointMake(85, 58)];
            break;
        case ExteriaShiroPowerFailed:
            [mark moveToPoint:CGPointMake(70, 53)];
            [mark addLineToPoint:CGPointMake(70, 71)];
            CGContextFillEllipseInRect(context, CGRectMake(67, 78, 6, 6));
            break;
    }
    [mark stroke];
}

@end

@interface ExteriaShiroHomeView () {
    ExteriaShiroFoxField *_foxes;
    ExteriaShiroShimmerLabel *_wordmark;
    UILabel *_tagline;
    ExteriaShiroPowerButton *_power;
    UIButton *_connect;
    CAGradientLayer *_raspberry;
    ExteriaShiroShield *_shield;
    UIImageView *_provider;
    UILabel *_stateLabel;
    UIControl *_card;
    UILabel *_cardTitle;
    UILabel *_cardSubtitle;
}
@end

@implementation ExteriaShiroHomeView


@synthesize stateLabel = _stateLabel;
@synthesize cardTitle = _cardTitle;
@synthesize cardSubtitle = _cardSubtitle;
@synthesize card = _card;

static UILabel *ExteriaShiroLabel(UIView *host, int alignment) {
    UILabel *label = [[[UILabel alloc] init] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.textAlignment = alignment;
    label.userInteractionEnabled = NO;
    [host addSubview:label];
    return label;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    if (ExteriaThemeIsApple()) {
        _shield = [[ExteriaShiroShield alloc] init];
        _shield.backgroundColor = [UIColor clearColor];
        _shield.contentMode = UIViewContentModeRedraw;
        _shield.userInteractionEnabled = NO;
        [self addSubview:_shield];
        _connect = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        _connect.layer.cornerRadius = 25;
        _connect.layer.shadowColor = ExteriaColorOfRGB(0xd4115b).CGColor;
        _connect.layer.shadowRadius = 10;
        _connect.layer.shadowOpacity = 0.24;
        _connect.layer.shadowOffset = CGSizeMake(0, 5);
        _raspberry = [CAGradientLayer layer];
        _raspberry.cornerRadius = 25;
        _raspberry.startPoint = CGPointMake(0, 0);
        _raspberry.endPoint = CGPointMake(1, 0.8);
        _raspberry.colors = [NSArray arrayWithObjects:(id)ExteriaColorOfRGB(0xec2265).CGColor, (id)ExteriaColorOfRGB(0xc80d53).CGColor, nil];
        _raspberry.borderWidth = 0.5;
        _raspberry.borderColor = [UIColor colorWithWhite:1 alpha:0.32].CGColor;
        [_connect.layer insertSublayer:_raspberry atIndex:0];
        [_connect setImage:ExteriaSymbolImage(ExteriaSymbolSettingsPower, 21, [UIColor whiteColor]) forState:UIControlStateNormal];
        _connect.imageEdgeInsets = UIEdgeInsetsMake(0, -12, 0, 0);
        [_connect setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        _connect.titleLabel.font = ExteriaFontSemibold(17);
        ExteriaAttachBounce(_connect, -0.04);
        [self addSubview:_connect];
        _provider = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"shiro_cloudflare.png"]];
    } else {
        _foxes = [[ExteriaShiroFoxField alloc] initWithFrame:self.bounds spriteName:@"shiro_fox"];
        _foxes.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_foxes];
        _wordmark = [[ExteriaShiroShimmerLabel alloc] init];
        _wordmark.text = @"shiro";
        [self addSubview:_wordmark];
        _tagline = [ExteriaShiroLabel(self, ExteriaTextAlignmentCenter) retain];
        _tagline.text = @"by sqmrak :3";
        _power = [[ExteriaShiroPowerButton alloc] init];
        [self addSubview:_power];
    }
    _stateLabel = [ExteriaShiroLabel(self, ExteriaTextAlignmentCenter) retain];
    _card = [[UIControl alloc] init];
    _card.userInteractionEnabled = NO;
    [self addSubview:_card];
    if (_provider) [_card addSubview:_provider];
    _cardTitle = [ExteriaShiroLabel(_card, ExteriaTextAlignmentLeft) retain];
    _cardSubtitle = [ExteriaShiroLabel(_card, ExteriaTextAlignmentLeft) retain];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [_wordmark release];
    [_tagline release];
    [_power release];
    [_connect release];
    [_shield release];
    [_provider release];
    [_stateLabel release];
    [_foxes release];
    [_card release];
    [_cardTitle release];
    [_cardSubtitle release];
    [super dealloc];
}

- (UIControl *)power {
    return _connect ? (UIControl *)_connect : _power;
}

- (void)setPowerState:(ExteriaShiroPowerState)state {
    _power.powerState = state;
    [self setNeedsLayout];
    if (!_connect) return;
    _shield.state = state;
    BOOL failed = state == ExteriaShiroPowerFailed;
    BOOL on = state == ExteriaShiroPowerOn;
    NSString *key = failed ? @"shiro.fail.retry" : on ? @"shiro.card.turnoff" :
                    state == ExteriaShiroPowerWorking ? @"notice.cancel" : @"proxy.enable";
    NSString *title = NSLocalizedString(key, nil);
    [_connect setTitle:title forState:UIControlStateNormal];
    _connect.accessibilityLabel = title;
    _provider.hidden = failed;
    _cardTitle.textAlignment = failed ? ExteriaTextAlignmentCenter : ExteriaTextAlignmentLeft;
    _cardTitle.textColor = failed ? ExteriaColorBadgeRed() : ExteriaColorTitle();
    _card.isAccessibilityElement = failed;
    _card.accessibilityTraits = UIAccessibilityTraitButton;
    _card.accessibilityLabel = failed ? NSLocalizedString(@"shiro.card.turnoff", nil) : nil;
}

- (void)applyTheme {
    if (_connect) {
        [_shield setNeedsDisplay];
        _stateLabel.textColor = ExteriaColorTitle();
        _stateLabel.numberOfLines = 2;
        ExteriaAppleSurface(_card, 20);
        _provider.contentMode = UIViewContentModeScaleAspectFit;
        _cardTitle.font = ExteriaFontSemibold(16);
        _cardSubtitle.font = ExteriaFontRegular(13);
        _cardSubtitle.adjustsFontSizeToFitWidth = YES;
        _cardSubtitle.textColor = ExteriaColorSecondary();
        return;
    }
    [_wordmark applyTheme];
    _tagline.textColor = ExteriaShiroColorOnSurfaceVariant();
    _stateLabel.textColor = ExteriaShiroColorOnSurface();
    _cardTitle.textColor = ExteriaShiroColorOnSurface();
    _cardSubtitle.textColor = ExteriaShiroColorOnSurfaceVariant();
    _card.backgroundColor = ExteriaShiroColorSurfaceContainer();
    _card.layer.cornerRadius = CARD_CORNER;
    [_power applyTheme];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (size.width < 1 || size.height < 1) return;
    if (_connect) {
        BOOL split = size.height < 270 && size.width >= 380;
        CGFloat left = split ? floor(size.width * 0.40) : size.width;
        CGFloat x = split ? left + 6 : 16;
        CGFloat width = size.width - x - 16;
        CGFloat y = split ? floor((size.height - 132) / 2) : size.height - 148;
        _card.frame = CGRectMake(x, y, width, 68);
        _connect.frame = CGRectMake(x, y + 82, width, 50);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _raspberry.frame = _connect.bounds;
        _connect.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_connect.bounds cornerRadius:25].CGPath;
        [CATransaction commit];
        _provider.frame = CGRectMake(14, 14, 40, 40);
        _cardTitle.frame = _provider.hidden ? _card.bounds : CGRectMake(64, 12, width - 76, 22);
        _cardSubtitle.frame = CGRectMake(64, 34, width - 76, 21);

        CGFloat room = split ? size.height : y;
        CGFloat side = MAX(0, MIN(144, MIN(left - 16, room - 70)));
        CGFloat top = floor((room - side - 56) / 2);
        _shield.frame = CGRectMake(floor((left - side) / 2), top, side, side);
        _stateLabel.font = ExteriaFontSemibold(split ? 18 : 22);
        _stateLabel.frame = CGRectMake(8, top + side, left - 16, 54);
        return;
    }
    BOOL pad = ExteriaIsPad();
    BOOL wide = size.width > size.height && size.height < 420;
    BOOL compact = !pad && !wide && size.height <= 440;
    CGFloat margin = pad ? 28 : (size.width <= 320 ? 14 : 18);
    CGFloat columnWidth = MIN(size.width - 2 * margin, pad ? 480 : 440);
    CGFloat columnX = floor((size.width - columnWidth) / 2);
    CGFloat bottom = pad ? 24 : 14;

    CGFloat wordSize = pad ? 58 : ((compact || wide) ? 32 : 44);
    _wordmark.font = ExteriaShiroFontDisplay(wordSize);
    CGFloat wordHeight = ceil(wordSize * 1.2);
    _wordmark.frame = CGRectMake(margin, 4, size.width - 2 * margin, wordHeight);
    CGFloat tagSize = pad ? 17 : (compact || wide ? 12 : 14);
    _tagline.font = ExteriaShiroFontBody(tagSize, NO);
    CGFloat tagHeight = ceil(tagSize * 1.4);
    _tagline.frame = CGRectMake(margin, 4 + wordHeight - 4, size.width - 2 * margin, tagHeight);
    CGFloat top = CGRectGetMaxY(_tagline.frame) + (compact ? 4 : 10);

    CGFloat cardHeight = pad ? 78 : (compact || wide ? 58 : 68);
    CGFloat stateSize = pad ? 26 : (compact || wide ? 19 : 22);
    _stateLabel.font = ExteriaShiroFontBody(stateSize, YES);
    CGFloat stateHeight = ceil(stateSize * 1.3);

    if (wide) {
        /* a phone on its side has no height for a stacked screen: the control takes the left half, the texts the right */
        CGFloat leftWidth = floor((size.width - 2 * margin) * 0.44);
        CGFloat available = size.height - top - bottom;
        CGFloat side = MAX(80, MIN(available, leftWidth));
        _power.frame = CGRectMake(margin + floor((leftWidth - side) / 2), top + floor((available - side) / 2), side, side);
        CGFloat x = margin + leftWidth + 14;
        CGFloat width = size.width - margin - x;
        CGFloat block = stateHeight + 12 + cardHeight;
        CGFloat y = MAX(top, top + floor((available - block) / 2));
        _stateLabel.frame = CGRectMake(x, y, width, stateHeight);
        _card.frame = CGRectMake(x, y + stateHeight + 12, width, cardHeight);
    } else {
        CGFloat y = size.height - bottom - cardHeight;
        _card.frame = CGRectMake(columnX, y, columnWidth, cardHeight);
        y -= (compact ? 8 : 14) + stateHeight;
        _stateLabel.frame = CGRectMake(columnX, y, columnWidth, stateHeight);
        CGFloat available = y - (compact ? 4 : 10) - top;
        CGFloat side = MIN(available, columnWidth * (pad ? 0.7 : 0.82));
        side = MAX(90, MIN(side, pad ? 380 : 320));
        _power.frame = CGRectMake(floor((size.width - side) / 2), top + floor((available - side) / 2), side, side);
    }

    CGFloat titleSize = cardHeight >= 66 ? 17 : 15;
    _cardTitle.font = ExteriaShiroFontBody(titleSize, YES);
    _cardSubtitle.font = ExteriaShiroFontBody(titleSize - 3, NO);
    CGFloat titleHeight = ceil(titleSize * 1.3), subHeight = ceil((titleSize - 3) * 1.35);
    /* a plate with no second line centers its title */
    CGFloat textTop = floor((cardHeight - titleHeight - ([_cardSubtitle.text length] ? subHeight : 0)) / 2);
    CGFloat textWidth = _card.bounds.size.width - 40;
    _cardTitle.frame = CGRectMake(20, textTop, textWidth, titleHeight);
    _cardSubtitle.frame = CGRectMake(20, textTop + titleHeight, textWidth, subHeight);
}

@end
