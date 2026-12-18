#import "exteria_circular_indicator.h"
#import "exteria_loading_indicator.h"

#import <QuartzCore/QuartzCore.h>
#import "exteria_platform.h"
#import "exteria_theme.h"

#include <math.h>

#define SHAPE_COUNT 7
#define SHAPE_SAMPLES 96
#define MORPH_INTERVAL 0.65
#define ROTATION_DURATION 4.666

@interface ExteriaLoadingIndicator () {
    CADisplayLink *_clock;
    CFTimeInterval _started;
    BOOL _contained;
}
@end

@implementation ExteriaLoadingIndicator

@synthesize contained = _contained;

- (void)setContained:(BOOL)contained {
    _contained = contained;
    [self setNeedsDisplay];
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.opaque = NO;
    self.backgroundColor = [UIColor clearColor];
    self.contentMode = UIViewContentModeRedraw;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && !_clock && !ExteriaReduceMotionEnabled()) {
        _started = CACurrentMediaTime();
        _clock = [[CADisplayLink displayLinkWithTarget:self selector:@selector(tick)] retain];
        [_clock addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    } else if (!self.window && _clock) {
        [_clock invalidate];
        [_clock release];
        _clock = nil;
    }
    [self setNeedsDisplay];
}

- (void)tick {
    [self setNeedsDisplay];
}

typedef struct {
    CGFloat x, y, radius;
} MaterialVertex;

static CGPoint vertex_point(MaterialVertex vertex) { return CGPointMake(vertex.x, vertex.y); }

static CGPoint direction(CGPoint from, CGPoint to) {
    CGFloat x = to.x - from.x, y = to.y - from.y;
    CGFloat length = hypot(x, y);
    return length > 0 ? CGPointMake(x / length, y / length) : CGPointZero;
}

static UIBezierPath *rounded_polygon(const MaterialVertex *vertices, NSUInteger count) {
    CGFloat cuts[20], cosines[20];
    for (NSUInteger i = 0; i < count; ++i) {
        CGPoint point = vertex_point(vertices[i]);
        CGPoint previous = direction(point, vertex_point(vertices[(i + count - 1) % count]));
        CGPoint next = direction(point, vertex_point(vertices[(i + 1) % count]));
        CGFloat cosine = MAX(-1, MIN(1, previous.x * next.x + previous.y * next.y));
        CGFloat sine = sqrt(1 - cosine * cosine);
        cosines[i] = cosine;
        cuts[i] = sine > 0.001 ? vertices[i].radius * (1 + cosine) / sine : 0;
    }
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (NSUInteger i = 0; i < count; ++i) {
        NSUInteger before = (i + count - 1) % count, after = (i + 1) % count;
        CGPoint point = vertex_point(vertices[i]), a = vertex_point(vertices[before]), b = vertex_point(vertices[after]);
        CGFloat cut = cuts[i];
        if (cut <= 0) {
            if (i == 0) [path moveToPoint:point];
            else [path addLineToPoint:point];
            continue;
        }
        CGFloat left = cut * MIN(1, hypot(a.x - point.x, a.y - point.y) / (cut + cuts[before]));
        CGFloat right = cut * MIN(1, hypot(b.x - point.x, b.y - point.y) / (cut + cuts[after]));
        CGFloat length = MIN(left, right);
        CGFloat radius = vertices[i].radius * length / cut;
        CGPoint u = direction(point, a), v = direction(point, b);
        CGPoint from = CGPointMake(point.x + u.x * length, point.y + u.y * length);
        CGPoint to = CGPointMake(point.x + v.x * length, point.y + v.y * length);
        if (i == 0) [path moveToPoint:from];
        else [path addLineToPoint:from];
        CGFloat distance = hypot(radius, length);
        CGFloat bisector = sqrt(2 + 2 * cosines[i]);
        if (bisector <= 0.001) {
            [path addLineToPoint:to];
            continue;
        }
        CGPoint center = CGPointMake(point.x + (u.x + v.x) / bisector * distance,
                                     point.y + (u.y + v.y) / bisector * distance);
        CGFloat first = atan2(from.y - center.y, from.x - center.x);
        CGFloat last = atan2(to.y - center.y, to.x - center.x);
        CGFloat sweep = remainder(last - first, 2 * M_PI);
        CGFloat tangent = 4.0 / 3.0 * radius * tan(sweep / 4);
        [path addCurveToPoint:to
                controlPoint1:CGPointMake(from.x - tangent * sin(first), from.y + tangent * cos(first))
                controlPoint2:CGPointMake(to.x + tangent * sin(last), to.y - tangent * cos(last))];
    }
    [path closePath];
    return path;
}

static UIBezierPath *repeated_polygon(const MaterialVertex *seed, NSUInteger count, NSUInteger repeats, BOOL mirrored) {
    MaterialVertex vertices[20];
    NSUInteger used = 0;
    NSUInteger sections = mirrored ? repeats * 2 : repeats;
    CGFloat section = 2 * M_PI / sections;
    CGFloat anchor = atan2(seed[0].y - 0.5, seed[0].x - 0.5);
    for (NSUInteger copy = 0; copy < sections; ++copy) {
        BOOL reverse = mirrored && copy % 2;
        for (NSUInteger n = 0; n < count; ++n) {
            NSUInteger index = reverse ? count - 1 - n : n;
            if (reverse && index == 0) continue;
            MaterialVertex vertex = seed[index];
            CGFloat x = vertex.x - 0.5, y = vertex.y - 0.5;
            CGFloat angle = atan2(y, x), radius = hypot(x, y);
            angle = copy * section + (reverse ? section - angle + 2 * anchor : angle);
            vertices[used++] = (MaterialVertex){cos(angle) * radius, sin(angle) * radius, vertex.radius};
        }
    }
    return rounded_polygon(vertices, used);
}

static UIBezierPath *rounded_star(NSUInteger lobes, CGFloat rounding, CGFloat rotation) {
    MaterialVertex vertices[20];
    for (NSUInteger i = 0; i < lobes * 2; ++i) {
        CGFloat angle = rotation + M_PI * i / lobes;
        CGFloat radius = i % 2 ? 0.8 : 1;
        vertices[i] = (MaterialVertex){radius * cos(angle), radius * sin(angle), rounding};
    }
    return rounded_polygon(vertices, lobes * 2);
}

/* the seven outlines use the vertices and corner radii from MaterialShapes.kt */
static NSArray *loading_shapes(void) {
    const MaterialVertex softBurst[] = {{0.193, 0.277, 0.053}, {0.176, 0.055, 0.053}};
    const MaterialVertex pentagon[] = {{0.500, -0.009, 0.172}, {1.030, 0.365, 0.164}, {0.828, 0.970, 0.169}};
    const MaterialVertex pill[] = {{0.961, 0.039, 0.426}, {1.001, 0.428, 0}, {1, 0.609, 1}};
    const MaterialVertex cookie[] = {{1.237, 1.236, 0.258}, {0.500, 0.918, 0.233}};
    UIBezierPath *oval = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-1, -0.64, 2, 1.28)];
    [oval applyTransform:CGAffineTransformMakeRotation(-M_PI_4)];
    return @[
        repeated_polygon(softBurst, 2, 10, NO), rounded_star(9, 0.5, -M_PI_2),
        repeated_polygon(pentagon, 3, 1, YES), repeated_polygon(pill, 3, 2, YES),
        rounded_star(8, 0.15, 0), repeated_polygon(cookie, 2, 4, NO), oval
    ];
}

static const CGFloat (*shape_radii(void))[SHAPE_SAMPLES] {
    static CGFloat radii[SHAPE_COUNT][SHAPE_SAMPLES];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *shapes = loading_shapes();
        for (NSUInteger shape = 0; shape < shapes.count; ++shape) {
            UIBezierPath *path = [shapes objectAtIndex:shape];
            CGRect bounds = CGPathGetPathBoundingBox(path.CGPath);
            CGFloat scale = 2 / MAX(CGRectGetWidth(bounds), CGRectGetHeight(bounds));
            [path applyTransform:CGAffineTransformMake(scale, 0, 0, scale, -CGRectGetMidX(bounds) * scale, -CGRectGetMidY(bounds) * scale)];
            for (NSUInteger sample = 0; sample < SHAPE_SAMPLES; ++sample) {
                CGFloat angle = 2 * M_PI * sample / SHAPE_SAMPLES;
                CGFloat dx = cos(angle), dy = sin(angle);
                CGFloat low = 0, high = 1.42;
                for (NSUInteger pass = 0; pass < 10; ++pass) {
                    CGFloat radius = (low + high) / 2;
                    if ([path containsPoint:CGPointMake(radius * dx, radius * dy)]) low = radius;
                    else high = radius;
                }
                radii[shape][sample] = low;
            }
        }
    });
    return radii;
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CFTimeInterval elapsed = _clock && !ExteriaReduceMotionEnabled() ? CACurrentMediaTime() - _started : 0;
    NSUInteger step = (NSUInteger)(elapsed / MORPH_INTERVAL);
    NSUInteger from = step % SHAPE_COUNT, to = (from + 1) % SHAPE_COUNT;
    double time = fmod(elapsed, MORPH_INTERVAL);
    /* the loading shapes use the Material spring with damping ratio 0.6 and stiffness 200 */
    double omega = sqrt(200.0);
    double spring = 1 - exp(-0.6 * omega * time) * (cos(0.8 * omega * time) + 0.75 * sin(0.8 * omega * time));
    CGFloat blend = (CGFloat)MIN(1, MAX(0, spring));
    CGFloat rotation = (CGFloat)((step + 1 + blend) * M_PI_2 + elapsed / ROTATION_DURATION * 2 * M_PI);
    CGFloat side = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    CGFloat scale = side * (_contained ? 0.32f : 0.40f);
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    if (_contained) {
        [[ExteriaColorAccent() colorWithAlphaComponent:0.16] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(center.x - side / 2, center.y - side / 2, side, side)] fill];
    }
    const CGFloat (*radii)[SHAPE_SAMPLES] = shape_radii();
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (NSUInteger sample = 0; sample < SHAPE_SAMPLES; ++sample) {
        CGFloat angle = rotation + 2 * M_PI * sample / SHAPE_SAMPLES;
        CGFloat radius = scale * (radii[from][sample] + (radii[to][sample] - radii[from][sample]) * blend);
        CGPoint point = CGPointMake(center.x + cos(angle) * radius, center.y + sin(angle) * radius);
        if (sample == 0) [path moveToPoint:point];
        else [path addLineToPoint:point];
    }
    [path closePath];
    [ExteriaColorAccent() setFill];
    [path fill];
}

@end

@implementation ExteriaActivityIndicator {
    UIView *_indicator;
    UIActivityIndicatorView *_system;
    BOOL _animating;
    BOOL _hidesWhenStopped;
}

@synthesize animating = _animating;
@synthesize hidesWhenStopped = _hidesWhenStopped;

- (id)initWithActivityIndicatorStyle:(UIActivityIndicatorViewStyle)style {
    BOOL large = style == UIActivityIndicatorViewStyleWhiteLarge;
    CGFloat side = large ? 37 : 20;
    self = [super initWithFrame:CGRectMake(0, 0, side, side)];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    if (ExteriaThemeIsClassic() || ExteriaThemeIsApple()) {
        _system = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:style];
        _system.hidesWhenStopped = NO;
        _indicator = _system;
    } else if (large) {
        ExteriaLoadingIndicator *loading = [[ExteriaLoadingIndicator alloc] initWithFrame:self.bounds];
        loading.contained = YES;
        _indicator = loading;
    } else {
        ExteriaCircularIndicator *circle = [[ExteriaCircularIndicator alloc] initWithFrame:self.bounds];
        circle.strokeWidth = 2.5;
        circle.indeterminate = YES;
        if (style == UIActivityIndicatorViewStyleWhite) circle.indicatorColor = [UIColor whiteColor];
        _indicator = circle;
    }
    _indicator.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.hidesWhenStopped = YES;
    return self;
}

- (void)dealloc {
    [_indicator release];
    [super dealloc];
}

- (void)setHidesWhenStopped:(BOOL)hide {
    _hidesWhenStopped = hide;
    if (!_animating) self.hidden = hide;
}

- (void)startAnimating {
    self.hidden = NO;
    if (_animating) return;
    _animating = YES;
    _indicator.frame = self.bounds;
    [self addSubview:_indicator];
    [_system startAnimating];
}

- (void)stopAnimating {
    _animating = NO;
    [_system stopAnimating];
    /* a hidden parent still leaves the child's display link on the run loop */
    [_indicator removeFromSuperview];
    self.hidden = _hidesWhenStopped;
}

@end
