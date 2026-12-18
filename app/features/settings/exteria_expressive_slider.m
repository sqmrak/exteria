#import "exteria_expressive_slider.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_chat_settings.h"
#import "exteria_platform.h"
#import "exteria_theme.h"
#include "exteria_control_track.h"

#define APPLE_HANDLE 28.0

#define TRACK_HEIGHT 16.0
#define HANDLE_WIDTH 4.0
#define HANDLE_PRESSED_WIDTH (HANDLE_WIDTH / 2)
#define HANDLE_GAP 6.0
#define SIDE_INSET (HANDLE_WIDTH / 2)
#define STOP_SIZE 4.0
#define STATE_LAYER_SIZE 40.0

@interface ExteriaExpressiveSlider () {
    CAShapeLayer *_inactive;
    CAShapeLayer *_active;
    CALayer *_endStop;
    CALayer *_stateLayer;
    BOOL _pressed;
    BOOL _hovered;
    BOOL _released;
    CALayer *_handle;
    CGFloat _grabOffset;
    UIColor *_trackColor;
    float _minimum;
    float _maximum;
    float _value;
}
@end

@implementation ExteriaExpressiveSlider

static CGFloat size_handle(CGFloat height) { return MIN(height, 44); }

@synthesize minimumValue = _minimum;
@synthesize maximumValue = _maximum;
@synthesize value = _value;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    _maximum = 1;
    self.isAccessibilityElement = YES;
    /* UIAccessibilityTraitAdjustable is 1 << 12; the constant is not exported by every runtime this app starts on */
    self.accessibilityTraits = (UIAccessibilityTraits)(1 << 12);
    UIColor *accent = ExteriaColorAccent();
    _inactive = [[CAShapeLayer alloc] init];
    [self.layer addSublayer:_inactive];
    _active = [[CAShapeLayer alloc] init];
    [self.layer addSublayer:_active];
    _endStop = [[CALayer alloc] init];
    _endStop.cornerRadius = STOP_SIZE / 2;
    [self.layer addSublayer:_endStop];
    _stateLayer = [[CALayer alloc] init];
    _stateLayer.cornerRadius = STATE_LAYER_SIZE / 2;
    _stateLayer.bounds = CGRectMake(0, 0, STATE_LAYER_SIZE, STATE_LAYER_SIZE);
    _stateLayer.opacity = 0;
    [self.layer addSublayer:_stateLayer];
    _handle = [[CALayer alloc] init];
    _handle.backgroundColor = accent.CGColor;
    [self.layer addSublayer:_handle];

    Class hoverClass = NSClassFromString(@"UIHoverGestureRecognizer");
    if (hoverClass) {
        UIGestureRecognizer *hover = [[[hoverClass alloc] initWithTarget:self action:@selector(hoverChanged:)] autorelease];
        [self addGestureRecognizer:hover];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:)
                                                 name:ExteriaThemeDidChangeNotification object:nil];
    return self;
}

- (void)themeChanged:(NSNotification *)notification {
    (void)notification;
    [self setNeedsLayout];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_trackColor release];
    [_inactive release];
    [_active release];
    [_endStop release];
    [_stateLayer release];
    [_handle release];
    [super dealloc];
}

- (CGFloat)inset {
    return ExteriaThemeIsApple() ? MIN(APPLE_HANDLE, MIN(self.bounds.size.width, self.bounds.size.height)) / 2 : SIDE_INSET;
}

- (CGFloat)travel {
    return MAX(0, self.bounds.size.width - 2 * [self inset]);
}

- (float)fraction {
    return _maximum > _minimum ? (_value - _minimum) / (_maximum - _minimum) : 0;
}

static CGPathRef track_path(CGRect rect, CGFloat outerRadius, BOOL isActive) {
    if (CGRectIsEmpty(rect)) return NULL;
    CGFloat innerRadius = MIN(2, MIN(rect.size.width / 2, rect.size.height / 2));
    outerRadius = MIN(outerRadius, rect.size.width / 2);
    CGFloat left = isActive ? outerRadius : innerRadius;
    CGFloat right = isActive ? innerRadius : outerRadius;
    CGFloat x = CGRectGetMinX(rect), end = CGRectGetMaxX(rect);
    CGFloat y = CGRectGetMinY(rect), bottom = CGRectGetMaxY(rect);
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(x + left, y)];
    [path addLineToPoint:CGPointMake(end - right, y)];
    [path addArcWithCenter:CGPointMake(end - right, y + right) radius:right startAngle:-M_PI_2 endAngle:0 clockwise:YES];
    [path addLineToPoint:CGPointMake(end, bottom - right)];
    [path addArcWithCenter:CGPointMake(end - right, bottom - right) radius:right startAngle:0 endAngle:M_PI_2 clockwise:YES];
    [path addLineToPoint:CGPointMake(x + left, bottom)];
    [path addArcWithCenter:CGPointMake(x + left, bottom - left) radius:left startAngle:M_PI_2 endAngle:M_PI clockwise:YES];
    [path addLineToPoint:CGPointMake(x, y + left)];
    [path addArcWithCenter:CGPointMake(x + left, y + left) radius:left startAngle:M_PI endAngle:3 * M_PI_2 clockwise:YES];
    [path closePath];
    return path.CGPath;
}

- (void)place {
    CGSize size = self.bounds.size;
    BOOL apple = ExteriaThemeIsApple();
    CGFloat track = MIN(apple ? 4 : TRACK_HEIGHT, size.height);
    CGFloat cap = track / 2;
    CGFloat top = floor((size.height - track) / 2);
    CGFloat mid = top + cap;
    CGFloat x = [self inset] + MAX(0, MIN(1, [self fraction])) * [self travel];
    CGFloat handleGap = HANDLE_GAP + (_pressed ? HANDLE_PRESSED_WIDTH : HANDLE_WIDTH) / 2;
    CGFloat right = size.width - SIDE_INSET;
    CGFloat restStart = x + handleGap;
    CGFloat activeWidth = x - handleGap - SIDE_INSET;
    CGFloat restWidth = right - restStart;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (apple) {
        _active.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, top, x, track) cornerRadius:cap].CGPath;
        _inactive.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, top, size.width, track) cornerRadius:cap].CGPath;
    } else {
        _active.path = activeWidth > cap ? track_path(CGRectMake(SIDE_INSET, top, activeWidth, track), cap, YES) : NULL;
        _inactive.path = restWidth > cap ? track_path(CGRectMake(restStart, top, restWidth, track), cap, NO) : NULL;
    }
    _endStop.hidden = apple || restWidth < cap + STOP_SIZE / 2;
    _endStop.frame = CGRectMake(right - cap - STOP_SIZE / 2, mid - STOP_SIZE / 2, STOP_SIZE, STOP_SIZE);
    _handle.position = _stateLayer.position = CGPointMake(x, size.height / 2);
    BOOL engaged = !apple && self.enabled && (_pressed || _hovered || _released);
    _stateLayer.opacity = engaged ? (_pressed ? 0.18f : 0.12f) : 0;
    [CATransaction commit];
}

- (void)hoverChanged:(UIGestureRecognizer *)hover {
    BOOL inside = hover.state == UIGestureRecognizerStateBegan || hover.state == UIGestureRecognizerStateChanged;
    BOOL hovered = inside && CGRectContainsPoint(self.bounds, [hover locationInView:self]);
    if (_hovered == hovered) return;
    _hovered = hovered;
    [self place];
}

- (void)setTrackColor:(UIColor *)color {
    if (_trackColor == color) return;
    [_trackColor release];
    _trackColor = [color retain];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL apple = ExteriaThemeIsApple();
    CGFloat side = [self inset] * 2;
    _inactive.fillColor = (apple ? [UIColor colorWithWhite:ExteriaThemeIsDark() ? 0.3 : 0.84 alpha:1] : ExteriaMaterialSecondaryContainer()).CGColor;
    UIColor *primary = _trackColor ?: ExteriaColorAccent();
    if (_trackColor) _inactive.fillColor = [_trackColor colorWithAlphaComponent:0.28].CGColor;
    UIColor *onSurface = ExteriaColorTitle();
    _handle.backgroundColor = (apple ? [UIColor whiteColor] : self.enabled ? primary :
        ExteriaMixedColor(ExteriaColorCard(), onSurface, 0.38)).CGColor;
    _active.fillColor = (self.enabled || apple ? primary : [onSurface colorWithAlphaComponent:0.38]).CGColor;
    if (!self.enabled && !apple) _inactive.fillColor = [onSurface colorWithAlphaComponent:0.12].CGColor;
    _endStop.backgroundColor = _active.fillColor;
    _stateLayer.backgroundColor = primary.CGColor;
    _handle.borderWidth = 0;
    _handle.bounds = apple ? CGRectMake(0, 0, side, side) : CGRectMake(0, 0, _pressed ? HANDLE_PRESSED_WIDTH : HANDLE_WIDTH, size_handle(self.bounds.size.height));
    _handle.cornerRadius = apple ? side / 2 : HANDLE_WIDTH / 2;
    _handle.shadowOffset = CGSizeMake(0, 2);
    _handle.shadowOpacity = apple ? 0.24 : 0;
    _handle.shadowRadius = 2;
    [CATransaction commit];
    [self place];
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [self setNeedsLayout];
}

- (void)setValue:(float)value {
    value = value < _minimum ? _minimum : (value > _maximum ? _maximum : value);
    if (value == _value) return;
    _value = value;
    [self place];
}

- (void)setMinimumValue:(float)minimum {
    _minimum = minimum;
    [self place];
}

- (void)setMaximumValue:(float)maximum {
    _maximum = maximum;
    [self place];
}

#pragma mark touch

- (void)squeeze:(BOOL)squeezed {
    _pressed = squeezed;
    CGFloat width = squeezed ? HANDLE_PRESSED_WIDTH : HANDLE_WIDTH;
    [CATransaction begin];
    if (ExteriaReduceMotionEnabled()) {
        [CATransaction setDisableActions:YES];
    } else {
        [CATransaction setAnimationDuration:0.25];
        [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithControlPoints:0.34f:1.45f:0.64f:1.0f]];
    }
    if (ExteriaThemeIsApple()) {
        _handle.shadowRadius = squeezed ? 4 : 2;
        _handle.shadowOpacity = squeezed ? 0.32 : 0.24;
    } else {
        _handle.bounds = CGRectMake(0, 0, width, size_handle(self.bounds.size.height));
    }
    [CATransaction commit];
    [self place];
}

- (void)setValueForTouch:(UITouch *)touch {
    CGFloat x = [touch locationInView:self].x;
    if ([self travel] <= 0) return;
    float fraction = (float)exteria_track_fraction(x - _grabOffset, self.bounds.size.width, [self inset]);
    float before = _value;
    self.value = _minimum + fraction * (_maximum - _minimum);
    if (_value != before) [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    (void)event;
    CGFloat delta = [touch locationInView:self].x - _handle.position.x;
    _grabOffset = ExteriaThemeIsApple() && fabs(delta) <= [self inset] ? delta : 0;
    [self squeeze:YES];
    [self setValueForTouch:touch];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    (void)event;
    [self setValueForTouch:touch];
    return YES;
}

- (void)finishReleaseFeedback {
    _released = NO;
    [self place];
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    (void)touch;
    (void)event;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(finishReleaseFeedback) object:nil];
    _released = YES;
    [self squeeze:NO];
    [self performSelector:@selector(finishReleaseFeedback) withObject:nil afterDelay:0.15];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    (void)event;
    _released = NO;
    [self squeeze:NO];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    (void)event;
    return CGRectContainsPoint(CGRectInset(self.bounds, -6, -MAX(0, (44 - self.bounds.size.height) / 2)), point);
}

#pragma mark accessibility

- (NSString *)accessibilityValue {
    return [NSString stringWithFormat:@"%g", (double)_value];
}

- (void)stepBy:(float)step {
    if (!self.enabled) return;
    float next = MAX(_minimum, MIN(_maximum, _value + step));
    if (next == _value) return;
    /* media players pause on touch down and seek on release */
    [self sendActionsForControlEvents:UIControlEventTouchDown];
    self.value = next;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
}

- (void)accessibilityIncrement { [self stepBy:exteria_track_step(_minimum, _maximum)]; }
- (void)accessibilityDecrement { [self stepBy:-exteria_track_step(_minimum, _maximum)]; }

@end
