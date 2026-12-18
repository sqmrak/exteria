#import "exteria_wavy_indicator.h"

#import <QuartzCore/QuartzCore.h>
#import "exteria_platform.h"
#import "exteria_theme.h"

#include <math.h>

#define WAVE_STROKE 4.0
#define WAVE_LENGTH 40.0
#define TRACK_GAP 4.0
#define AMPLITUDE_DURATION 0.5

@interface ExteriaWavyIndicator () {
    CADisplayLink *_clock;
    UIColor *_indicatorColor;
    CFTimeInterval _amplitudeStart;
    CGFloat _amplitudeFrom;
    CGFloat _amplitudeTo;
    float _progress;
    BOOL _circular;
    BOOL _flat;
    CGFloat _wavelength;
    CGFloat _amplitude;
    CGFloat _gap;
    CGFloat _stopSize;
}
@end

@implementation ExteriaWavyIndicator

@synthesize indicatorColor = _indicatorColor;
@synthesize progress = _progress;
@synthesize circular = _circular;
@synthesize flat = _flat;
@synthesize wavelength = _wavelength;
@synthesize amplitude = _amplitude;
@synthesize gap = _gap;
@synthesize stopSize = _stopSize;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _wavelength = WAVE_LENGTH;
    _amplitude = -1;
    _gap = TRACK_GAP;
    _stopSize = WAVE_STROKE;
    self.opaque = NO;
    self.backgroundColor = [UIColor clearColor];
    self.contentMode = UIViewContentModeRedraw;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityValue = @"0%";
    return self;
}

- (void)dealloc {
    [_indicatorColor release];
    [super dealloc];
}

- (void)setIndicatorColor:(UIColor *)color {
    if (_indicatorColor == color) return;
    [_indicatorColor release];
    _indicatorColor = [color retain];
    [self setNeedsDisplay];
}

static CGFloat cubic(CGFloat t, CGFloat first, CGFloat second) {
    CGFloat inverse = 1 - t;
    return 3 * inverse * inverse * t * first + 3 * inverse * t * t * second + t * t * t;
}

- (CGFloat)amplitudeAt:(CFTimeInterval)now {
    CGFloat fraction = (CGFloat)((now - _amplitudeStart) / AMPLITUDE_DURATION);
    if (fraction >= 1 || ExteriaReduceMotionEnabled()) return _amplitudeTo;
    BOOL rising = _amplitudeTo > _amplitudeFrom;
    CGFloat lower = 0, upper = 1;
    for (int i = 0; i < 12; ++i) {
        CGFloat t = (lower + upper) / 2;
        if (cubic(t, rising ? 0.2 : 0.3, rising ? 0 : 0.8) < fraction) lower = t;
        else upper = t;
    }
    CGFloat eased = cubic((lower + upper) / 2, 0, rising ? 1 : 0.15);
    return _amplitudeFrom + (_amplitudeTo - _amplitudeFrom) * eased;
}

- (void)updateClock {
    BOOL moving = self.window && !self.hidden && !ExteriaReduceMotionEnabled() &&
        (_amplitudeTo > 0 || (_amplitudeFrom != _amplitudeTo && CACurrentMediaTime() < _amplitudeStart + AMPLITUDE_DURATION));
    if (moving && !_clock) {
        _clock = [[CADisplayLink displayLinkWithTarget:self selector:@selector(tick)] retain];
        [_clock addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    } else if (!moving && _clock) {
        [_clock invalidate];
        [_clock release];
        _clock = nil;
    }
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self updateClock];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updateClock];
    [self setNeedsDisplay];
}

- (void)tick {
    [self updateClock];
    [self setNeedsDisplay];
}

- (void)setProgress:(float)progress {
    _progress = MAX(0, MIN(1, progress));
    BOOL complete = _progress >= 1;
    CGFloat target = 0;
    if (!_flat && !complete && _progress > 0) {
        target = _amplitude >= 0 ? _amplitude : (_progress > 0.1f && _progress < 0.95f ? 1 : 0);
    }
    if (target != _amplitudeTo) {
        CFTimeInterval now = CACurrentMediaTime();
        BOOL animate = self.window && !self.hidden && !_flat && (_amplitude < 0 || complete);
        _amplitudeFrom = animate ? [self amplitudeAt:now] : target;
        _amplitudeStart = now;
        _amplitudeTo = target;
    }
    self.accessibilityValue = [NSString stringWithFormat:@"%.0f%%", (double)_progress * 100];
    [self updateClock];
    [self setNeedsDisplay];
}

- (void)setCircular:(BOOL)circular {
    _circular = circular;
    [self setNeedsDisplay];
}

- (void)setFlat:(BOOL)flat {
    _flat = flat;
    self.progress = _progress;
}

- (void)setWavelength:(CGFloat)wavelength {
    _wavelength = MAX(1, wavelength);
    [self setNeedsDisplay];
}

- (void)setAmplitude:(CGFloat)amplitude {
    _amplitude = MIN(1, amplitude);
    self.progress = _progress;
}

- (void)setGap:(CGFloat)gap {
    _gap = MAX(0, gap);
    [self setNeedsDisplay];
}

- (void)setStopSize:(CGFloat)stopSize {
    _stopSize = MAX(0, stopSize);
    [self setNeedsDisplay];
}

- (void)drawCircular {
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    CGFloat outerRadius = MIN(center.x, center.y);
    CGFloat radius = outerRadius - WAVE_STROKE / 2 - (_flat ? 0 : 3);
    if (radius <= 0) return;
    CGFloat full = 2 * M_PI;
    CGFloat sweep = full * _progress;
    CGFloat gapAngle = MIN(sweep, (_gap + WAVE_STROKE) / (_flat ? outerRadius : radius));
    CGFloat start = -M_PI_2;
    UIColor *active = _indicatorColor ?: ExteriaColorAccent();
    if (sweep + 2 * gapAngle < full) {
        UIBezierPath *rest = [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:start + sweep + gapAngle
                                                        endAngle:start + full - gapAngle clockwise:YES];
        rest.lineCapStyle = kCGLineCapRound;
        rest.lineWidth = WAVE_STROKE;
        [ExteriaColorField() setStroke];
        [rest stroke];
    }
    if (_progress <= 0) return;
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat amplitude = 3 * [self amplitudeAt:now];
    if (_flat || amplitude <= 0) {
        UIBezierPath *arc = _progress >= 1 ?
            [UIBezierPath bezierPathWithOvalInRect:CGRectMake(center.x - radius, center.y - radius, 2 * radius, 2 * radius)] :
            [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:start endAngle:start + sweep clockwise:YES];
        arc.lineWidth = WAVE_STROKE;
        arc.lineCapStyle = kCGLineCapRound;
        [active setStroke];
        [arc stroke];
        return;
    }
    CGFloat waves = MAX(3, round(full * radius / _wavelength));
    CGFloat taperAngle = MIN(sweep / 2, (full / waves) / 4);
    CGFloat phase = ExteriaReduceMotionEnabled() ? 0 : full * (CGFloat)fmod(now, 1);
    UIBezierPath *path = [UIBezierPath bezierPath];
    NSUInteger steps = (NSUInteger)MAX(1, ceil(sweep * radius));
    for (NSUInteger step = 0; step <= steps; ++step) {
        CGFloat angle = sweep * step / steps;
        CGFloat edge = MIN(angle, sweep - angle);
        CGFloat taper = taperAngle > 0 ? MIN(1, MAX(0, edge / taperAngle)) : 0;
        taper = taper * taper * (3 - 2 * taper);
        CGFloat distance = radius + amplitude * taper * sin(angle * waves + phase);
        CGPoint point = CGPointMake(center.x + distance * cos(start + angle), center.y + distance * sin(start + angle));
        if (step == 0) [path moveToPoint:point];
        else [path addLineToPoint:point];
    }
    if (_progress >= 1) [path closePath];
    path.lineWidth = WAVE_STROKE;
    path.lineCapStyle = kCGLineCapRound;
    path.lineJoinStyle = kCGLineJoinRound;
    [active setStroke];
    [path stroke];
}

static CGFloat wave_y(CGFloat t, CGFloat peak) { return 4 * peak * t * (1 - t); }

- (void)drawRect:(CGRect)rect {
    (void)rect;
    if (_circular) {
        [self drawCircular];
        return;
    }
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat cap = WAVE_STROKE / 2;
    if (width <= WAVE_STROKE) return;
    CGFloat mid = CGRectGetMidY(self.bounds);
    CGFloat head = width * _progress;
    CGFloat end = MIN(width - cap, MAX(cap, head));
    CGFloat trackStart = _flat ? MAX(cap, head + MIN(head, _gap + WAVE_STROKE)) :
        (head < cap ? cap : end + MIN(_gap, head - cap) + WAVE_STROKE);
    UIColor *active = _indicatorColor ?: ExteriaColorAccent();
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineWidth(context, WAVE_STROKE);

    if (trackStart < width - cap) {
        [ExteriaColorField() setStroke];
        CGContextMoveToPoint(context, trackStart, mid);
        CGContextAddLineToPoint(context, width - cap, mid);
        CGContextStrokePath(context);
    }

    if (end > cap) {
        CFTimeInterval now = CACurrentMediaTime();
        CGFloat amplitude = [self amplitudeAt:now] * (ExteriaWavyIndicatorHeight - WAVE_STROKE) / 2;
        CGFloat phase = ExteriaReduceMotionEnabled() ? 0 : (CGFloat)fmod(now, 1) * _wavelength;
        CGFloat half = _wavelength / 2;
        CGFloat x = cap;
        [active setStroke];
        CGFloat segment = floor((x + phase) / half);
        for (; x < end; ++segment) {
            CGFloat startX = segment * half - phase;
            CGFloat next = MIN(end, (segment + 1) * half - phase);
            if (next <= x) continue;
            CGFloat a = (x - startX) / half, b = (next - startX) / half;
            CGFloat peak = (fmod(segment, 2) == 0 ? 1 : -1) * amplitude;
            CGFloat y = mid + wave_y(a, peak);
            if (x == cap) CGContextMoveToPoint(context, x, y);
            CGFloat controlY = y + 2 * peak * (1 - 2 * a) * (b - a);
            CGContextAddQuadCurveToPoint(context, (x + next) / 2, controlY, next, mid + wave_y(b, peak));
            x = next;
        }
        CGContextStrokePath(context);
    }

    CGFloat nominalDot = MIN(width, _stopSize);
    CGFloat dotEnd = width - MAX(0, WAVE_STROKE - nominalDot) / 2;
    CGFloat dotX = _flat ? dotEnd - nominalDot : MAX(dotEnd - nominalDot, head + cap);
    CGFloat dot = dotEnd - dotX;
    if (dot > 0) {
        [active setFill];
        CGContextFillEllipseInRect(context, CGRectMake(dotX, mid - dot / 2, dot, dot));
    }
}

@end
