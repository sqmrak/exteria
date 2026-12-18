#import "exteria_circular_indicator.h"

#import <QuartzCore/QuartzCore.h>
#import "exteria_platform.h"
#import "exteria_theme.h"

#include <math.h>

static const CFTimeInterval ExteriaCircularCycle = 6.0;
static const CFTimeInterval ExteriaCircularRotationInterval = 1.5;
static const CFTimeInterval ExteriaCircularRotationDuration = 0.3;
static const CGFloat ExteriaCircularMinimum = 0.10;
static const CGFloat ExteriaCircularMaximum = 0.87;

@interface ExteriaCircularIndicator () {
    CADisplayLink *_clock;
    CFTimeInterval _cycleStart;
    CFTimeInterval _progressStart;
    CGFloat _progressFrom;
    float _progress;
    BOOL _animatingProgress;
    BOOL _indeterminate;
    CGFloat _strokeWidth;
    CGFloat _gapSize;
    CGLineCap _strokeCap;
    UIColor *_indicatorColor;
    UIColor *_trackColor;
}
@end

@implementation ExteriaCircularIndicator

@synthesize progress = _progress;
@synthesize indeterminate = _indeterminate;
@synthesize strokeWidth = _strokeWidth;
@synthesize gapSize = _gapSize;
@synthesize strokeCap = _strokeCap;
@synthesize indicatorColor = _indicatorColor;
@synthesize trackColor = _trackColor;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _strokeWidth = 4;
    _gapSize = 4;
    _strokeCap = kCGLineCapRound;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityValue = @"0%";
    self.backgroundColor = [UIColor clearColor];
    self.contentMode = UIViewContentModeRedraw;
    return self;
}

- (void)dealloc {
    [_indicatorColor release];
    [_trackColor release];
    [super dealloc];
}

- (CGSize)sizeThatFits:(CGSize)size {
    (void)size;
    return CGSizeMake(ExteriaCircularIndicatorDiameter, ExteriaCircularIndicatorDiameter);
}

- (void)syncClock {
    BOOL active = self.window && !self.hidden && !ExteriaReduceMotionEnabled() && (_indeterminate || _animatingProgress);
    if (active && !_clock) {
        _clock = [[CADisplayLink displayLinkWithTarget:self selector:@selector(tick)] retain];
        [_clock addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    } else if (!active && _clock) {
        [_clock invalidate];
        [_clock release];
        _clock = nil;
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) _cycleStart = CACurrentMediaTime();
    else _animatingProgress = NO;
    [self syncClock];
    [self setNeedsDisplay];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self syncClock];
}

- (void)tick {
    [self setNeedsDisplay];
    [self syncClock];
}

- (CGFloat)displayProgressAt:(CFTimeInterval)now {
    if (!_animatingProgress || ExteriaReduceMotionEnabled()) return _progress;
    // Compose's critically damped progress spring uses unit mass and stiffness 50.
    double phase = sqrt(50.0) * MAX(0, now - _progressStart);
    CGFloat remainder = (_progressFrom - _progress) * (1 + phase) * exp(-phase);
    if (fabs(remainder) <= 0.001) {
        _animatingProgress = NO;
        return _progress;
    }
    return _progress + remainder;
}

- (void)setProgress:(float)progress {
    [self setProgress:progress animated:NO];
}

- (void)setProgress:(float)progress animated:(BOOL)animated {
    float target = isnan(progress) ? 0 : MIN(1, MAX(0, progress));
    if (animated && target == _progress) return;
    CFTimeInterval now = CACurrentMediaTime();
    _progressFrom = [self displayProgressAt:now];
    _progress = target;
    _progressStart = now;
    _animatingProgress = animated && self.window && !_indeterminate && _progressFrom != _progress && !ExteriaReduceMotionEnabled();
    if (!_indeterminate) self.accessibilityValue = [NSString stringWithFormat:@"%.0f%%", 100.0 * _progress];
    [self syncClock];
    [self setNeedsDisplay];
}

- (void)setIndeterminate:(BOOL)indeterminate {
    if (_indeterminate == indeterminate) return;
    _indeterminate = indeterminate;
    _animatingProgress = NO;
    _cycleStart = CACurrentMediaTime();
    self.accessibilityValue = indeterminate ? nil : [NSString stringWithFormat:@"%.0f%%", 100.0 * _progress];
    [self syncClock];
    [self setNeedsDisplay];
}

- (void)setStrokeWidth:(CGFloat)strokeWidth {
    _strokeWidth = MAX(0, strokeWidth);
    [self setNeedsDisplay];
}

- (void)setGapSize:(CGFloat)gapSize {
    _gapSize = MAX(0, gapSize);
    [self setNeedsDisplay];
}

- (void)setStrokeCap:(CGLineCap)strokeCap {
    _strokeCap = strokeCap;
    [self setNeedsDisplay];
}

- (void)setIndicatorColor:(UIColor *)indicatorColor {
    if (_indicatorColor == indicatorColor) return;
    [_indicatorColor release];
    _indicatorColor = [indicatorColor retain];
    [self setNeedsDisplay];
}

- (void)setTrackColor:(UIColor *)trackColor {
    if (_trackColor == trackColor) return;
    [_trackColor release];
    _trackColor = [trackColor retain];
    [self setNeedsDisplay];
}

static CGFloat standard_easing(CGFloat x) {
    // Solve the Material standard cubic Bézier (0.2, 0, 0, 1) by its x coordinate.
    CGFloat lo = 0, hi = 1;
    for (NSUInteger i = 0; i < 18; ++i) {
        CGFloat t = (lo + hi) / 2;
        CGFloat u = 1 - t;
        if (0.6 * u * u * t + t * t * t < x) lo = t;
        else hi = t;
    }
    CGFloat t = (lo + hi) / 2;
    return t * t * (3 - 2 * t);
}

static void stroke_arc(CGPoint center, CGFloat radius, CGFloat start, CGFloat sweep, CGFloat width, CGLineCap cap, UIColor *color) {
    if (sweep <= 0 || !color) return;
    UIBezierPath *path = sweep >= 2 * M_PI ?
        [UIBezierPath bezierPathWithOvalInRect:CGRectMake(center.x - radius, center.y - radius, radius * 2, radius * 2)] :
        [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:start endAngle:start + sweep clockwise:YES];
    path.lineWidth = width;
    path.lineCapStyle = cap;
    [color setStroke];
    [path stroke];
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGFloat width = CGRectGetWidth(self.bounds), height = CGRectGetHeight(self.bounds);
    if (_strokeWidth <= 0 || width <= _strokeWidth || height <= 0) return;
    CFTimeInterval now = CACurrentMediaTime();
    const CGFloat fullTurn = 2 * M_PI;
    CGFloat start = -M_PI_2;
    CGFloat fraction = [self displayProgressAt:now];
    if (_indeterminate) {
        CFTimeInterval cycle = ExteriaReduceMotionEnabled() ? 0 : fmod(MAX(0, now - _cycleStart), ExteriaCircularCycle);
        CGFloat step = floor(cycle / ExteriaCircularRotationInterval);
        CGFloat rotation = MIN(1, (cycle - step * ExteriaCircularRotationInterval) / ExteriaCircularRotationDuration);
        start = fullTurn * 3 * (cycle / ExteriaCircularCycle) + (step + rotation) * M_PI_2;
        CGFloat half = ExteriaCircularCycle / 2;
        CGFloat grow = cycle < half ? cycle / half : 1 - standard_easing((cycle - half) / half);
        fraction = ExteriaCircularMinimum + (ExteriaCircularMaximum - ExteriaCircularMinimum) * grow;
    }
    CGFloat sweep = fraction * fullTurn;
    CGFloat gap = _gapSize;
    if (_strokeCap != kCGLineCapButt && height <= width) gap += _strokeWidth;
    CGFloat gapSweep = MIN(sweep, 2 * gap / width);
    CGPoint center = CGPointMake(CGRectGetMinX(self.bounds) + width / 2, CGRectGetMinY(self.bounds) + width / 2);
    CGFloat radius = (width - _strokeWidth) / 2;
    UIColor *track = _trackColor ?: (_indeterminate ? nil : ExteriaMaterialSecondaryContainer());
    stroke_arc(center, radius, start + sweep + gapSweep, fullTurn - sweep - 2 * gapSweep, _strokeWidth, _strokeCap, track);
    stroke_arc(center, radius, start, sweep, _strokeWidth, _strokeCap, _indicatorColor ?: ExteriaColorAccent());
}

@end
