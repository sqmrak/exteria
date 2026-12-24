#import "exteria_profile_action.h"
#import "exteria_animation.h"
#import "exteria_platform.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

#import "exteria_classic_chrome.h"
#import "exteria_theme.h"

static UIImage *ExteriaProfileActionImage(ExteriaSymbol symbol, UIColor *ink) {
    NSString *asset = nil;
    BOOL call = symbol == ExteriaSymbolPhone || symbol == ExteriaSymbolVideoCamera;
    if (ExteriaThemeIsApple() || (call && !ExteriaThemeIsClassic())) {
        switch (symbol) {
            case ExteriaSymbolPlusCircle: asset = @"apple-profile-add"; break;
            case ExteriaSymbolShare: asset = @"apple-profile-share"; break;
            case ExteriaSymbolProfileMessage: asset = @"apple-profile-message"; break;
            case ExteriaSymbolPhone: asset = @"apple-profile-call"; break;
            case ExteriaSymbolVideoCamera: asset = @"apple-profile-video"; break;
            case ExteriaSymbolProfileMute: asset = @"apple-profile-mute"; break;
            case ExteriaSymbolProfileUnmute: asset = @"apple-profile-unmute"; break;
            default: break;
        }
    }
    UIImage *image = asset ? ExteriaTintedAssetImage(asset, 24, ink) : nil;
    return image ?: ExteriaSymbolImage(symbol, 24, ink);
}

static UIColor *ExteriaProfileActionPlate(void) {
    return ExteriaThemeIsApple() ? ExteriaMixedColor(ExteriaColorCard(), ExteriaColorAccent(), 0.08) : ExteriaColorCard();
}

@implementation ExteriaUserAction

- (id)initWithSymbol:(ExteriaSymbol)symbol title:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    BOOL classic = ExteriaThemeIsClassic();
    ExteriaAttachBounce(self, 0.06);
    if (classic) {
        /* the classic card is a glossy metal key: the slate plate of the app's buttons under a white symbol and word */
        _plate = [[UIImageView alloc] initWithImage:ExteriaClassicGlossButtonImage(ExteriaClassicGlossSlate, NO)];
        _plate.userInteractionEnabled = NO;
        [self addSubview:_plate];
    } else if (ExteriaThemeIsApple()) {
        _circle = [[UIView alloc] init];
        _circle.userInteractionEnabled = NO;
        _circle.clipsToBounds = YES;
        _circle.layer.cornerRadius = EXTERIA_PROFILE_CIRCLE / 2;
        _circle.layer.borderWidth = 1 / ExteriaScreenScale();
        _circle.layer.borderColor = [ExteriaColorTitle() colorWithAlphaComponent:0.08].CGColor;
        _circle.backgroundColor = ExteriaProfileActionPlate();
        [self addSubview:_circle];
    } else {
        self.backgroundColor = ExteriaColorCard();
        self.layer.cornerRadius = 14;
    }
    _symbol = symbol;
    _icon = [[UIImageView alloc] initWithImage:ExteriaProfileActionImage(symbol, classic ? [UIColor whiteColor] : ExteriaColorAccent())];
    _icon.contentMode = UIViewContentModeCenter;
    [self addSubview:_icon];
    _caption = [[UILabel alloc] init];
    _caption.backgroundColor = [UIColor clearColor];
    _caption.textAlignment = ExteriaTextAlignmentCenter;
    _caption.font = classic ? [UIFont boldSystemFontOfSize:12] : (ExteriaThemeIsApple() ? ExteriaFontRegular(11) : ExteriaFontMedium(13));
    _caption.textColor = classic ? [UIColor whiteColor] : (ExteriaThemeIsApple() ? ExteriaColorAccent() : ExteriaColorTitle());
    if (classic) {
        _caption.shadowColor = [UIColor colorWithWhite:0 alpha:0.5];
        _caption.shadowOffset = CGSizeMake(0, -1);
    }
    _caption.adjustsFontSizeToFitWidth = YES;
    _caption.text = ExteriaThemeIsApple() ? title.lowercaseString : title;
    [self addSubview:_caption];
    self.accessibilityLabel = title;
    return self;
}

- (ExteriaSymbol)symbol { return _symbol; }
- (NSString *)captionText { return _caption.text; }

- (void)setSymbol:(ExteriaSymbol)symbol title:(NSString *)title {
    BOOL toggle = _circle && ((_symbol == ExteriaSymbolProfileMute && symbol == ExteriaSymbolProfileUnmute) ||
                              (_symbol == ExteriaSymbolProfileUnmute && symbol == ExteriaSymbolProfileMute));
    _symbol = symbol;
    _icon.image = ExteriaProfileActionImage(symbol, _plate ? [UIColor whiteColor] : (_ink ? _ink : ExteriaColorAccent()));
    if (toggle) ExteriaAnimateEnter(_icon, CGAffineTransformMakeScale(0.65, 0.65), 0, EXTERIA_MOTION_APPLE_COMPONENT);
    _caption.text = ExteriaThemeIsApple() ? title.lowercaseString : title;
    self.accessibilityLabel = title;
}

- (UIImage *)plateImagePressed:(BOOL)pressed {
    return _ground ? ExteriaClassicGroundKeyImage(_ground, pressed) : ExteriaClassicGlossButtonImage(ExteriaClassicGlossSlate, pressed);
}

- (void)setGround:(UIColor *)ground {
    if (!_plate || ground == _ground) return;
    [_ground release];
    _ground = [ground retain];
    _plate.image = [self plateImagePressed:NO];
}

- (void)setInk:(UIColor *)ink {
    /* the metal key keeps its own colors on any ground */
    if (_plate || ink == _ink) return;
    [_ink release];
    _ink = [ink retain];
    [self applyPlate];
    _icon.image = ExteriaProfileActionImage(_symbol, ink ? ink : ExteriaColorAccent());
    _caption.textColor = ink ?: (ExteriaThemeIsApple() ? ExteriaColorAccent() : ExteriaColorTitle());
}

/* the plate under the symbol: the card color, a dark veil on a colored ground, and almost clear over a blur */
- (void)applyPlate {
    if (_plate) return;
    UIView *plate = _circle ?: self;
    if (_blurred) {
        plate.backgroundColor = [UIColor colorWithWhite:0 alpha:_blur ? 0.06f : 0.42f];
        return;
    }
    plate.backgroundColor = _ink ? [UIColor colorWithWhite:0 alpha:0.18f] : ExteriaProfileActionPlate();
}

- (void)setBlurred:(BOOL)blurred {
    if (_plate) {
        /* over the wide photo the metal key lets it show: the plate and its symbol fade as the avatar grows, and come back as it closes; the caller runs this inside its animation */
        _blurred = blurred;
        _plate.alpha = blurred ? 0.3 : 1;
        _icon.alpha = _caption.alpha = blurred ? 0.7 : 1;
        return;
    }
    if (blurred == _blurred) return;
    _blurred = blurred;
    if (blurred && !_blur) {
        Class effectClass = NSClassFromString(@"UIBlurEffect");
        Class viewClass = NSClassFromString(@"UIVisualEffectView");
        /* UIBlurEffectStyleDark */
        id effect = effectClass ? ((id (*)(Class, SEL, NSInteger))objc_msgSend)(effectClass, NSSelectorFromString(@"effectWithStyle:"), 2) : nil;
        if (effect && viewClass) {
            UIView *view = [[viewClass alloc] performSelector:NSSelectorFromString(@"initWithEffect:") withObject:effect];
            UIView *plate = _circle ?: self;
            view.frame = plate.bounds;
            view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            view.userInteractionEnabled = NO;
            view.clipsToBounds = YES;
            view.layer.cornerRadius = plate.layer.cornerRadius;
            view.alpha = 0;
            [plate insertSubview:view atIndex:0];
            _blur = view;
        }
    }
    [self applyPlate];
    _blur.alpha = blurred ? 1 : 0;
}

- (void)dealloc {
    [_circle release];
    [_blur release];
    [_plate release];
    [_ground release];
    [_ink release];
    [_icon release];
    [_caption release];
    [super dealloc];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    _plate.frame = self.bounds;
    if (_circle) {
        _circle.frame = CGRectMake((size.width - EXTERIA_PROFILE_CIRCLE) / 2, 0, EXTERIA_PROFILE_CIRCLE, EXTERIA_PROFILE_CIRCLE);
        _icon.frame = _circle.frame;
        _caption.frame = CGRectMake(1, EXTERIA_PROFILE_CIRCLE + 6, MAX(0, size.width - 2), 13);
    } else {
        _icon.frame = CGRectMake(0, 8, size.width, 28);
        _caption.frame = CGRectMake(6, 38, MAX(0, size.width - 12), 18);
    }
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.alpha = enabled ? 1 : 0.45;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (_plate) {
        _plate.image = [self plateImagePressed:highlighted];
        return;
    }
    if (self.enabled) self.alpha = highlighted ? 0.6 : 1;
}

@end

CGFloat ExteriaLayoutActions(NSArray *actions, CGFloat x, CGFloat y, CGFloat width, CGFloat height, CGFloat gap) {
    NSUInteger count = actions.count;
    if (!count) return 0;
    if (ExteriaThemeIsApple() && width >= EXTERIA_PROFILE_CIRCLE) {
        NSUInteger capacity = (NSUInteger)floor(width / EXTERIA_PROFILE_CIRCLE);
        NSUInteger rows = (count + capacity - 1) / capacity;
        NSUInteger perRow = (count + rows - 1) / rows;
        for (NSUInteger row = 0; row < rows; ++row) {
            NSUInteger start = row * perRow;
            NSUInteger length = MIN(perRow, count - start);
            exteria_profile_buttons layout = exteria_profile_button_row(width, length);
            for (NSUInteger i = 0; i < length; ++i) {
                UIView *action = [actions objectAtIndex:start + i];
                action.frame = CGRectMake(x + layout.left + i * layout.pitch, y + row * (height + gap), layout.column, height);
            }
        }
        return rows * height + (rows - 1) * gap;
    }
    NSUInteger rows = (count + 3) / 4;
    NSUInteger perRow = (count + rows - 1) / rows;
    for (NSUInteger i = 0; i < count; ++i) {
        NSUInteger row = i / perRow;
        NSUInteger inRow = MIN(perRow, count - row * perRow);
        CGFloat each = (width - gap * (CGFloat)(inRow - 1)) / (CGFloat)inRow;
        ((UIView *)[actions objectAtIndex:i]).frame = CGRectMake(x + (CGFloat)(i - row * perRow) * (each + gap), y + (CGFloat)row * (height + gap), each, height);
    }
    return (CGFloat)rows * height + (CGFloat)(rows - 1) * gap;
}
