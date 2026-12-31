#import "exteria_toggle.h"
#import "exteria_platform.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_animation.h"
#import "exteria_theme.h"
#include "exteria_control_track.h"

#define APPLE_WIDTH 51.0
#define APPLE_HEIGHT 31.0
#define APPLE_THUMB 27.0
#define APPLE_TRAVEL (APPLE_WIDTH - APPLE_HEIGHT)

#define TOGGLE_WIDTH 52.0
#define TOGGLE_HEIGHT 32.0
#define TOGGLE_THUMB 24.0
#define TOGGLE_INSET 4.0

@interface ExteriaToggle () {
    UIView *_track;
    UIView *_thumb;
    UIView *_hoverLayer;
    BOOL _hovered;
    /* the classic theme shows the switch of the system and the two views above stay hidden */
    UISwitch *_system;
    BOOL _on;
    BOOL _pressed;
    CGFloat _startX;
}
@end

@implementation ExteriaToggle

+ (CGSize)controlSize {
    if (ExteriaThemeIsApple()) return CGSizeMake(APPLE_WIDTH, APPLE_HEIGHT);
    if (!ExteriaThemeIsClassic()) return CGSizeMake(TOGGLE_WIDTH, TOGGLE_HEIGHT);
    /* 94 points wide before ios 7 and 51 from it, so the size is asked of the system */
    UISwitch *probe = [[UISwitch alloc] init];
    CGSize size = probe.frame.size;
    [probe release];
    return size;
}

- (id)initWithFrame:(CGRect)frame {
    (void)frame;
    self = [super initWithFrame:CGRectMake(0, 0, TOGGLE_WIDTH, TOGGLE_HEIGHT)];
    if (!self) return nil;
    _track = [[UIView alloc] initWithFrame:CGRectMake(0, 0, TOGGLE_WIDTH, TOGGLE_HEIGHT)];
    _track.userInteractionEnabled = NO;
    _track.layer.cornerRadius = TOGGLE_HEIGHT / 2;
    [self addSubview:_track];
    Class hoverClass = NSClassFromString(@"UIHoverGestureRecognizer");
    _hoverLayer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
    _hoverLayer.userInteractionEnabled = NO;
    _hoverLayer.layer.cornerRadius = 20;
    _hoverLayer.alpha = 0;
    [self addSubview:_hoverLayer];
    if (hoverClass) {
        UIGestureRecognizer *hover = [[[hoverClass alloc] initWithTarget:self action:@selector(hoverChanged:)] autorelease];
        [self addGestureRecognizer:hover];
    }
    _thumb = [[UIView alloc] initWithFrame:CGRectMake(0, 0, TOGGLE_THUMB, TOGGLE_THUMB)];
    _thumb.userInteractionEnabled = NO;
    _thumb.layer.cornerRadius = TOGGLE_THUMB / 2;
    _thumb.center = CGPointMake(TOGGLE_INSET + TOGGLE_THUMB / 2, TOGGLE_HEIGHT / 2);
    [self addSubview:_thumb];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged) name:ExteriaThemeDidChangeNotification object:nil];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_track release];
    [_thumb release];
    [_hoverLayer release];
    [_system release];
    [super dealloc];
}

- (CGSize)sizeThatFits:(CGSize)size {
    (void)size;
    return [ExteriaToggle controlSize];
}

- (BOOL)classic {
    return ExteriaThemeIsClassic();
}

/* the thumb stands at the left and is moved by its transform: small when off, full size and 20 points to the right when on */
- (CGAffineTransform)thumbTransform {
    CGFloat side = _pressed ? 28 : (_on ? TOGGLE_THUMB : 16);
    CGFloat scale = side / TOGGLE_THUMB;
    return CGAffineTransformMake(scale, 0, 0, scale, _on ? TOGGLE_WIDTH - TOGGLE_HEIGHT : 0, 0);
}

- (CGPoint)hoverCenter {
    return CGPointMake(TOGGLE_HEIGHT / 2 + (_on ? TOGGLE_WIDTH - TOGGLE_HEIGHT : 0), TOGGLE_HEIGHT / 2);
}

- (void)refreshHoverAnimated:(BOOL)animated {
    if (!_hoverLayer) return;
    BOOL material = ![self classic] && !ExteriaThemeIsApple() && self.enabled;
    _hoverLayer.backgroundColor = _on ? ExteriaColorAccent() : ExteriaColorMessage();
    NSTimeInterval duration = animated && !ExteriaReduceMotionEnabled() ? 0.15 : 0;
    [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ _hoverLayer.alpha = material ? (_pressed ? 0.12 : _hovered ? 0.08 : 0) : 0; } completion:nil];
}

- (void)hoverChanged:(UIGestureRecognizer *)hover {
    BOOL hovering = hover.state == UIGestureRecognizerStateBegan || hover.state == UIGestureRecognizerStateChanged;
    if (_hovered == hovering) return;
    _hovered = hovering;
    [self refreshHoverAnimated:YES];
}

/* the colors of the track and the thumb for the state; read again whenever the palette changes */
- (void)paintParts {
    BOOL classic = [self classic];
    _track.hidden = classic;
    _thumb.hidden = classic;
    _system.hidden = !classic;
    if (classic) {
        if (!_system) {
            _system = [[UISwitch alloc] init];
            _system.enabled = self.enabled;
            [_system addTarget:self action:@selector(systemChanged) forControlEvents:UIControlEventValueChanged];
            [self addSubview:_system];
        }
        /* ios 5 and 6 tint the lit track, ios 7 does it through onTintColor */
        if ([_system respondsToSelector:@selector(setOnTintColor:)]) _system.onTintColor = ExteriaColorAccent();
        _system.on = _on;
        return;
    }
    if (ExteriaThemeIsApple()) {
        UIColor *off = [UIColor colorWithWhite:ExteriaThemeIsDark() ? 0.24 : 0.89 alpha:1];
        _track.backgroundColor = _on ? [UIColor colorWithRed:0.204 green:0.78 blue:0.349 alpha:1] : off;
        _track.layer.borderWidth = 0;
        _thumb.backgroundColor = [UIColor whiteColor];
        return;
    }
    _track.backgroundColor = _on ? ExteriaColorAccent() : ExteriaColorField();
    _track.layer.borderWidth = _on ? 0 : 2;
    _track.layer.borderColor = ExteriaColorSecondary().CGColor;
    _thumb.backgroundColor = _on ? ExteriaMaterialOnPrimary() : ExteriaColorSecondary();
}

- (void)placeAppleThumb:(CGFloat)progress {
    /* a material translation on a reused thumb would move it past the right cap */
    [_thumb.layer removeAnimationForKey:@"exteria.motion"];
    _thumb.transform = CGAffineTransformIdentity;
    CGRect track = _track.frame;
    CGFloat inset = (track.size.height - APPLE_THUMB) / 2;
    CGFloat width = APPLE_THUMB + (_pressed ? 5 : 0);
    CGFloat left = exteria_switch_thumb_left(track.size.width, width, inset, progress);
    _thumb.frame = CGRectMake(track.origin.x + left, track.origin.y + inset, width, APPLE_THUMB);
}

- (void)settleAppleThumb:(BOOL)animated {
    NSTimeInterval duration = animated && self.window && !ExteriaReduceMotionEnabled() ? 0.22 : 0;
    if (!duration) {
        [self placeAppleThumb:_on ? 1 : 0];
        [self paintParts];
        return;
    }
    [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut animations:^{
        [self placeAppleThumb:_on ? 1 : 0];
        [self paintParts];
    } completion:nil];
}

- (void)applyTheme {
    CGSize size = [ExteriaToggle controlSize];
    if (!CGSizeEqualToSize(self.bounds.size, size)) self.bounds = CGRectMake(0, 0, size.width, size.height);
    BOOL apple = ExteriaThemeIsApple();
    _track.frame = self.bounds;
    _track.layer.cornerRadius = size.height / 2;
    _thumb.layer.cornerRadius = apple ? APPLE_THUMB / 2 : TOGGLE_THUMB / 2;
    _thumb.layer.shadowOpacity = apple ? 0.22 : 0;
    _thumb.layer.shadowOffset = CGSizeMake(0, 2);
    _thumb.layer.shadowRadius = 2;
    if (apple) {
        [self placeAppleThumb:_on ? 1 : 0];
    } else {
        _thumb.bounds = CGRectMake(0, 0, TOGGLE_THUMB, TOGGLE_THUMB);
        _thumb.center = CGPointMake(TOGGLE_INSET + TOGGLE_THUMB / 2, TOGGLE_HEIGHT / 2);
    }
    [self paintParts];
    self.accessibilityValue = _on ? @"1" : @"0";
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!apple && !_thumb.layer.animationKeys.count) _thumb.transform = [self thumbTransform];
    [_hoverLayer.layer removeAnimationForKey:@"exteria.position"];
    _hoverLayer.center = [self hoverCenter];
    [CATransaction commit];
    [self refreshHoverAnimated:NO];
}

- (void)themeChanged {
    _pressed = NO;
    [_thumb.layer removeAllAnimations];
    [_track.layer removeAllAnimations];
    [self applyTheme];
}

/* the system switch takes its own touches, so this control takes none while it shows */
- (void)layoutSubviews {
    [super layoutSubviews];
    _system.frame = CGRectMake(0, 0, _system.frame.size.width, _system.frame.size.height);
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    _system.enabled = enabled;
    if (ExteriaThemeIsApple()) _track.alpha = _thumb.alpha = enabled ? 1 : 0.45;
    [self refreshHoverAnimated:NO];
}

- (BOOL)isOn {
    return _on;
}

- (void)setOn:(BOOL)on {
    [self setOn:on animated:NO];
}

- (void)setOn:(BOOL)on animated:(BOOL)animated {
    if (ExteriaThemeIsApple()) {
        _on = on;
        _pressed = NO;
        self.accessibilityValue = on ? @"1" : @"0";
        if (!animated) {
            [_thumb.layer removeAllAnimations];
            [_track.layer removeAllAnimations];
        }
        [self settleAppleThumb:animated];
        return;
    }
    if (on == _on && !animated) {
        [self applyTheme];
        return;
    }
    _on = on;
    self.accessibilityValue = on ? @"1" : @"0";
    if ([self classic]) {
        [_system setOn:on animated:animated && self.window != nil];
        return;
    }
    if (animated && self.window) {
        ExteriaAnimateView(_thumb, [self thumbTransform], 1, EXTERIA_MOTION_WOBBLE, nil);
        if (_hoverLayer) ExteriaAnimatePosition(_hoverLayer, [self hoverCenter], EXTERIA_MOTION_WOBBLE);
        [self refreshHoverAnimated:NO];
        [UIView animateWithDuration:0.2 animations:^{ [self paintParts]; }];
    } else {
        [self applyTheme];
    }
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if ([self classic]) return [super pointInside:point withEvent:event];
    CGFloat height = ExteriaThemeIsApple() ? 44 : 48;
    return CGRectContainsPoint(CGRectInset(self.bounds, 0, MIN(0, (self.bounds.size.height - height) / 2)), point);
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if ([self classic]) return [super beginTrackingWithTouch:touch withEvent:event];
    _startX = [touch locationInView:self].x;
    _pressed = YES;
    if (ExteriaThemeIsApple()) {
        [self settleAppleThumb:YES];
    } else {
        ExteriaAnimateView(_thumb, [self thumbTransform], 1, EXTERIA_MOTION_WOBBLE, nil);
        [self refreshHoverAnimated:YES];
    }
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if ([self classic]) return [super continueTrackingWithTouch:touch withEvent:event];
    if (!_pressed) return NO;
    CGFloat delta = [touch locationInView:self].x - _startX;
    if (ExteriaThemeIsMaterial()) {
        if (fabs(delta) < 4 && [_thumb.layer animationForKey:@"exteria.motion"]) return YES;
        [_thumb.layer removeAnimationForKey:@"exteria.motion"];
        [_hoverLayer.layer removeAnimationForKey:@"exteria.position"];
        CGAffineTransform transform = [self thumbTransform];
        transform.tx = MAX(0, MIN(TOGGLE_WIDTH - TOGGLE_HEIGHT, transform.tx + delta));
        _thumb.transform = transform;
        _hoverLayer.center = CGPointMake(TOGGLE_HEIGHT / 2 + transform.tx, TOGGLE_HEIGHT / 2);
        return YES;
    }
    if (fabs(delta) >= 4) [_thumb.layer removeAllAnimations];
    [self placeAppleThumb:(_on ? 1 : 0) + delta / APPLE_TRAVEL];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if ([self classic]) {
        [super endTrackingWithTouch:touch withEvent:event];
        return;
    }
    if (!_pressed) return;
    CGPoint point = [touch locationInView:self];
    BOOL next = _on;
    CGFloat travel = ExteriaThemeIsApple() ? APPLE_TRAVEL : TOGGLE_WIDTH - TOGGLE_HEIGHT;
    if (touch && fabs(point.y - CGRectGetMidY(self.bounds)) <= 32) next = exteria_switch_target(_on, point.x - _startX, travel);
    _pressed = NO;
    BOOL changed = next != _on;
    [self setOn:next animated:YES];
    if (changed) [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    [super cancelTrackingWithEvent:event];
    if (!_pressed) return;
    _pressed = NO;
    [self setOn:_on animated:YES];
}

- (BOOL)accessibilityActivate {
    if (!self.enabled || !self.userInteractionEnabled) return NO;
    [self setOn:!_on animated:YES];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    return YES;
}

- (void)systemChanged {
    _on = _system.on;
    self.accessibilityValue = _on ? @"1" : @"0";
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

@end
