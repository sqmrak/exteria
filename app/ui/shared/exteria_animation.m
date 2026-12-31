#import "exteria_animation.h"

#import "exteria_theme.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

#import "exteria_platform.h"

/* a sample every 8 ms or less at the longest motion, so the spring is smooth on a 120 Hz screen too */
#define MOTION_SAMPLES 121

@interface ExteriaMotionCompletion : NSObject {
    void (^_completion)(BOOL);
}
- (id)initWithCompletion:(void (^)(BOOL))completion;
@end

@implementation ExteriaMotionCompletion
- (id)initWithCompletion:(void (^)(BOOL))completion {
    self = [super init];
    if (self) _completion = [completion copy];
    return self;
}
- (void)dealloc {
    [_completion release];
    [super dealloc];
}
- (void)animationDidStop:(CAAnimation *)animation finished:(BOOL)finished {
    (void)animation;
    if (_completion) _completion(finished);
}
@end

/* the round mask and its border turn together after the swap, so a slow camera never leaves the disc edge-on */
void ExteriaAnimateRoundCameraFlip(CALayer *disc, UIView *icon) {
    if (!disc || ExteriaReduceMotionEnabled() || ![UIView areAnimationsEnabled]) return;
    CATransform3D perspective = CATransform3DIdentity;
    perspective.m34 = -1.0 / MAX(600, disc.bounds.size.width * 2);
    NSValue *face = [NSValue valueWithCATransform3D:disc.transform];
    NSValue *outgoing = [NSValue valueWithCATransform3D:CATransform3DRotate(perspective, M_PI_2, 0, 1, 0)];
    NSValue *incoming = [NSValue valueWithCATransform3D:CATransform3DRotate(perspective, -M_PI_2, 0, 1, 0)];
    CAKeyframeAnimation *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    turn.values = [NSArray arrayWithObjects:face, outgoing, incoming, face, nil];
    turn.keyTimes = [NSArray arrayWithObjects:@0, @0.499, @0.501, @1, nil];
    turn.duration = 0.38;
    turn.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [disc addAnimation:turn forKey:@"exteria.camera.turn"];
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = [NSNumber numberWithDouble:-M_PI];
    spin.toValue = @0;
    spin.duration = turn.duration;
    spin.timingFunction = turn.timingFunction;
    [icon.layer addAnimation:spin forKey:@"exteria.camera.spin"];
}

/* leave the preview geometry intact when capture reconfigures its connection */
static void ExteriaCameraTurn(CALayer *preview, UIView *icon, BOOL entering, BOOL switched, void (^done)(BOOL)) {
    CATransform3D edge = CATransform3DIdentity;
    edge.m34 = -1.0 / MAX(600, preview.bounds.size.width * 2);
    edge = CATransform3DRotate(edge, (entering && switched ? -1 : 1) * M_PI_2, 0, 1, 0);
    NSValue *side = [NSValue valueWithCATransform3D:edge];
    NSValue *face = [NSValue valueWithCATransform3D:preview.transform];
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform"];
    turn.fromValue = entering ? side : face;
    turn.toValue = entering ? face : side;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = [NSNumber numberWithFloat:entering ? 0 : 1];
    fade.toValue = [NSNumber numberWithFloat:entering ? 1 : 0];
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.duration = turn.duration = fade.duration = entering ? 0.21 : 0.16;
    group.timingFunction = [CAMediaTimingFunction functionWithName:entering ? kCAMediaTimingFunctionEaseOut : kCAMediaTimingFunctionEaseIn];
    group.animations = [NSArray arrayWithObjects:turn, fade, nil];
    group.delegate = (id)[[[ExteriaMotionCompletion alloc] initWithCompletion:done] autorelease];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    preview.opacity = entering ? 1 : 0;
    [preview addAnimation:group forKey:@"exteria.camera.turn"];
    if (icon) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue = [NSNumber numberWithDouble:entering ? M_PI_2 : 0];
        spin.toValue = [NSNumber numberWithDouble:entering ? (switched ? M_PI : 0) : M_PI_2];
        spin.duration = group.duration;
        spin.timingFunction = group.timingFunction;
        icon.layer.transform = CATransform3DMakeRotation(entering ? 0 : M_PI_2, 0, 0, 1);
        [icon.layer addAnimation:spin forKey:@"exteria.camera.spin"];
    }
    [CATransaction commit];
}

void ExteriaAnimateCameraFlip(CALayer *preview, UIView *icon, void (^swap)(void (^resume)(BOOL)), void (^finished)(void)) {
    if (!preview || ExteriaReduceMotionEnabled()) {
        swap(^(BOOL switched) { (void)switched; finished(); });
        return;
    }
    ExteriaCameraTurn(preview, icon, NO, NO, ^(BOOL completed) {
        void (^resume)(BOOL) = ^(BOOL switched) {
            ExteriaCameraTurn(preview, icon, YES, switched, ^(BOOL ended) {
                (void)ended;
                finished();
            });
        };
        if (completed) swap(resume);
        else resume(NO);
    });
}

static exteria_motion_curve ExteriaThemeCurve(exteria_motion_curve curve) {
    if (!ExteriaThemeIsApple()) return curve;
    switch (curve) {
    case EXTERIA_MOTION_SPRING:
    case EXTERIA_MOTION_WOBBLE:
    case EXTERIA_MOTION_ENTER:
        return EXTERIA_MOTION_APPLE_COMPONENT;
    case EXTERIA_MOTION_DISMISS:
    case EXTERIA_MOTION_EXIT:
        return EXTERIA_MOTION_POPUP_APPLE_FADE;
    default:
        return curve;
    }
}

static CGFloat ExteriaOpacityProgress(exteria_motion_curve curve, double time, CGFloat progress) {
    if (curve == EXTERIA_MOTION_APPLE_ALERT) return MIN(1, time * 2);
    if (curve == EXTERIA_MOTION_CONTEXT_APPLE_ENTER || curve == EXTERIA_MOTION_APPLE_EXTRACT ||
        curve == EXTERIA_MOTION_APPLE_PEEK || curve == EXTERIA_MOTION_APPLE_PEEK_EXIT ||
        curve == EXTERIA_MOTION_APPLE_COMPONENT) {
        double duration = curve == EXTERIA_MOTION_APPLE_PEEK ? 0.15 : (curve == EXTERIA_MOTION_APPLE_PEEK_EXIT ? 0.25 : 0.2);
        return exteria_motion_progress(EXTERIA_MOTION_POPUP_APPLE_FADE, time * exteria_motion_duration(curve) / duration);
    }
    return MIN(1, MAX(0, progress));
}

void ExteriaAnimateView(UIView *view, CGAffineTransform transform, CGFloat alpha,
                        exteria_motion_curve curve, void (^completion)(BOOL finished)) {
    ExteriaAnimateViewAfter(view, transform, alpha, curve, 0, completion);
}

void ExteriaAnimateViewAfter(UIView *view, CGAffineTransform transform, CGFloat alpha,
                             exteria_motion_curve curve, NSTimeInterval delay, void (^completion)(BOOL finished)) {
    curve = ExteriaThemeCurve(curve);
    CALayer *layer = view.layer;
    CALayer *visible = [layer animationForKey:@"exteria.motion"] ? [layer presentationLayer] : nil;
    CGAffineTransform from = visible ? CATransform3DGetAffineTransform(visible.transform) : view.transform;
    CGFloat fromAlpha = visible ? visible.opacity : view.alpha;
    [layer removeAnimationForKey:@"exteria.motion"];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    view.transform = transform;
    view.alpha = alpha;
    [CATransaction commit];
    BOOL reduced = ExteriaReduceMotionEnabled();
    if (!view.window || ![UIView areAnimationsEnabled] || (reduced && !(delay > 0 && alpha < fromAlpha))) {
        if (completion) completion(YES);
        return;
    }
    if (reduced) {
        /* keep delayed notices readable when reduce motion disables their fade */
        CABasicAnimation *hold = [CABasicAnimation animationWithKeyPath:@"opacity"];
        hold.fromValue = hold.toValue = [NSNumber numberWithDouble:fromAlpha];
        hold.duration = delay;
        if (completion) hold.delegate = (id)[[[ExteriaMotionCompletion alloc] initWithCompletion:completion] autorelease];
        [layer addAnimation:hold forKey:@"exteria.motion"];
        return;
    }
    NSMutableArray *transforms = [NSMutableArray arrayWithCapacity:MOTION_SAMPLES];
    NSMutableArray *opacities = [NSMutableArray arrayWithCapacity:MOTION_SAMPLES];
    for (NSUInteger i = 0; i < MOTION_SAMPLES; ++i) {
        CGFloat progress = (CGFloat)exteria_motion_progress(curve, (double)i / (MOTION_SAMPLES - 1));
        CGAffineTransform value = CGAffineTransformMake(
            from.a + (transform.a - from.a) * progress, from.b + (transform.b - from.b) * progress,
            from.c + (transform.c - from.c) * progress, from.d + (transform.d - from.d) * progress,
            from.tx + (transform.tx - from.tx) * progress, from.ty + (transform.ty - from.ty) * progress);
        [transforms addObject:[NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(value)]];
        CGFloat fadeProgress = ExteriaOpacityProgress(curve, (double)i / (MOTION_SAMPLES - 1), progress);
        CGFloat opacity = fromAlpha + (alpha - fromAlpha) * fadeProgress;
        [opacities addObject:[NSNumber numberWithDouble:opacity]];
    }
    /* sampled springs keep the same motion on ios 5, where CASpringAnimation is absent */
    CAKeyframeAnimation *movement = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    movement.values = transforms;
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = opacities;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.duration = exteria_motion_duration(curve);
    movement.duration = fade.duration = group.duration;
    group.animations = [NSArray arrayWithObjects:movement, fade, nil];
    group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    if (delay > 0) {
        group.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] + delay;
        group.fillMode = kCAFillModeBackwards;
    }
    if (completion) group.delegate = (id)[[[ExteriaMotionCompletion alloc] initWithCompletion:completion] autorelease];
    [layer addAnimation:group forKey:@"exteria.motion"];
}

void ExteriaCacheForMotion(UIView *view) {
    /* rasterizing the popup freezes its backdrop while it moves */
    if (ExteriaThemeIsApple() || ExteriaReduceMotionEnabled()) return;
    view.layer.rasterizationScale = ExteriaScreenScale();
    view.layer.shouldRasterize = YES;
}

void ExteriaUncacheAfterMotion(UIView *view) {
    view.layer.shouldRasterize = NO;
}

void ExteriaPlaceView(UIView *view, CGRect frame) {
    CGPoint anchor = view.layer.anchorPoint;
    view.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
    view.center = CGPointMake(frame.origin.x + frame.size.width * anchor.x, frame.origin.y + frame.size.height * anchor.y);
}

void ExteriaSetShadowPath(UIView *card, CGFloat radius) {
    card.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:card.bounds cornerRadius:radius].CGPath;
}

void ExteriaAnimatePosition(UIView *view, CGPoint position, exteria_motion_curve curve) {
    curve = ExteriaThemeCurve(curve);
    CALayer *layer = view.layer;
    CALayer *visible = [layer animationForKey:@"exteria.position"] ? [layer presentationLayer] : nil;
    CGPoint from = visible ? visible.position : layer.position;
    [layer removeAnimationForKey:@"exteria.position"];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.position = position;
    [CATransaction commit];
    if (ExteriaReduceMotionEnabled() || !view.window || ![UIView areAnimationsEnabled]) return;
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:MOTION_SAMPLES];
    for (NSUInteger i = 0; i < MOTION_SAMPLES; ++i) {
        CGFloat progress = (CGFloat)exteria_motion_progress(curve, (double)i / (MOTION_SAMPLES - 1));
        [values addObject:[NSValue valueWithCGPoint:CGPointMake(from.x + (position.x - from.x) * progress,
                                                               from.y + (position.y - from.y) * progress)]];
    }
    CAKeyframeAnimation *movement = [CAKeyframeAnimation animationWithKeyPath:@"position"];
    movement.values = values;
    movement.duration = exteria_motion_duration(curve);
    movement.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [layer addAnimation:movement forKey:@"exteria.position"];
}

void ExteriaAnimateEnter(UIView *view, CGAffineTransform from, CGFloat fromAlpha, exteria_motion_curve curve) {
    curve = ExteriaThemeCurve(curve);
    CALayer *layer = view.layer;
    CGAffineTransform to = view.transform;
    CGFloat toAlpha = view.alpha;
    [layer removeAnimationForKey:@"exteria.enter"];
    if (!(view.window || view.superview) || ![UIView areAnimationsEnabled] || ExteriaReduceMotionEnabled()) return;
    NSMutableArray *transforms = [NSMutableArray arrayWithCapacity:MOTION_SAMPLES];
    NSMutableArray *opacities = [NSMutableArray arrayWithCapacity:MOTION_SAMPLES];
    for (NSUInteger i = 0; i < MOTION_SAMPLES; ++i) {
        CGFloat progress = (CGFloat)exteria_motion_progress(curve, (double)i / (MOTION_SAMPLES - 1));
        CGAffineTransform value = CGAffineTransformMake(
            from.a + (to.a - from.a) * progress, from.b + (to.b - from.b) * progress,
            from.c + (to.c - from.c) * progress, from.d + (to.d - from.d) * progress,
            from.tx + (to.tx - from.tx) * progress, from.ty + (to.ty - from.ty) * progress);
        [transforms addObject:[NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(value)]];
        CGFloat fadeProgress = ExteriaOpacityProgress(curve, (double)i / (MOTION_SAMPLES - 1), progress);
        [opacities addObject:[NSNumber numberWithDouble:fromAlpha + (toAlpha - fromAlpha) * fadeProgress]];
    }
    CAKeyframeAnimation *movement = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    movement.values = transforms;
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = opacities;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.duration = exteria_motion_duration(curve);
    movement.duration = fade.duration = group.duration;
    group.animations = [NSArray arrayWithObjects:movement, fade, nil];
    group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [layer addAnimation:group forKey:@"exteria.enter"];
}

void ExteriaCancelEnter(UIView *view) {
    [view.layer removeAnimationForKey:@"exteria.enter"];
}

#define BOUNCE_PRESS_SECONDS 0.06
#define BOUNCE_RELEASE_SECONDS 0.35
#define BOUNCE_OVERSHOOT 5.0
static NSString *const ExteriaBounceKey = @"exteria.bounce";

@interface ExteriaBounceTarget : NSObject
+ (ExteriaBounceTarget *)shared;
- (void)press:(UIControl *)control;
- (void)lift:(UIControl *)control;
@end

/* the scale the layer shows at this moment, which is where a new bounce starts from */
static CGFloat ExteriaBounceShownScale(CALayer *layer) {
    CALayer *shown = [layer animationForKey:ExteriaBounceKey] ? [layer presentationLayer] : nil;
    NSNumber *scale = shown ? [shown valueForKeyPath:@"transform.scale"] : nil;
    return scale ? (CGFloat)scale.doubleValue : 1;
}

void ExteriaMaterialRipple(UIControl *control, CGPoint point, UIColor *ink) {
    CGRect bounds = control.bounds;
    if (CGRectIsEmpty(bounds) || !control.window || ![UIView areAnimationsEnabled]) return;
    CGFloat x = MAX(point.x, bounds.size.width - point.x);
    CGFloat y = MAX(point.y, bounds.size.height - point.y);
    CGFloat radius = hypot(x, y);
    /* clip the ink alone so the shadow of a floating button stays outside its outline */
    CALayer *clip = [CALayer layer];
    clip.frame = bounds;
    CGFloat corner = control.layer.cornerRadius;
    if (corner <= 0 && [control isKindOfClass:[UIButton class]])
        corner = MIN(bounds.size.width, bounds.size.height) / 2;
    clip.cornerRadius = corner;
    clip.masksToBounds = YES;
    CALayer *ripple = [CALayer layer];
    ripple.bounds = CGRectMake(0, 0, 2 * radius, 2 * radius);
    ripple.position = point;
    ripple.cornerRadius = radius;
    ripple.backgroundColor = ink.CGColor;
    ripple.opacity = 0;
    [clip addSublayer:ripple];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{ [clip removeFromSuperlayer]; }];
    [control.layer addSublayer:clip];
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[@0.0, @0.12, @0.10, @0.0];
    fade.keyTimes = @[@0.0, @0.12, @0.55, @1.0];
    fade.duration = 0.45;
    [ripple addAnimation:fade forKey:@"ripple.opacity"];
    if (!ExteriaReduceMotionEnabled()) {
        CABasicAnimation *expand = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        expand.fromValue = @0.08;
        expand.toValue = @1.0;
        expand.duration = 0.45;
        expand.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2f:0:0:1];
        [ripple addAnimation:expand forKey:@"ripple.scale"];
    }
    [CATransaction commit];
}

@interface ExteriaMaterialButton : UIButton
@end

@implementation ExteriaMaterialButton

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (![super beginTrackingWithTouch:touch withEvent:event]) return NO;
    if (ExteriaThemeIsMaterial()) {
        UIColor *ink = self.currentTitle.length ? self.currentTitleColor : ExteriaColorTitle();
        ExteriaMaterialRipple(self, [touch locationInView:self], ink);
    }
    return YES;
}

@end

UIButton *ExteriaButton(void) {
    if (!ExteriaThemeIsMaterial()) return [UIButton buttonWithType:UIButtonTypeCustom];
    return [[[ExteriaMaterialButton alloc] initWithFrame:CGRectZero] autorelease];
}

@implementation ExteriaBounceTarget

+ (ExteriaBounceTarget *)shared {
    static ExteriaBounceTarget *target;
    if (!target) target = [[ExteriaBounceTarget alloc] init];
    return target;
}

- (BOOL)animates:(UIControl *)control {
    return control.window && [UIView areAnimationsEnabled] && !ExteriaReduceMotionEnabled();
}

- (void)press:(UIControl *)control {
    if (![self animates:control]) return;
    if (ExteriaThemeIsMaterial() && ![control isKindOfClass:[UIButton class]]) {
        ExteriaMaterialRipple(control, CGPointMake(CGRectGetMidX(control.bounds), CGRectGetMidY(control.bounds)), ExteriaColorTitle());
    }
    CALayer *layer = control.layer;
    CGFloat depth = [objc_getAssociatedObject(control, &ExteriaBounceKey) doubleValue];
    CABasicAnimation *press = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    press.fromValue = [NSNumber numberWithDouble:ExteriaBounceShownScale(layer)];
    press.toValue = [NSNumber numberWithDouble:1 - depth];
    press.duration = ExteriaThemeIsApple() || depth < 0 ? 0.16 : BOUNCE_PRESS_SECONDS;
    press.fillMode = kCAFillModeForwards;
    press.removedOnCompletion = NO;
    /* CubicBezierInterpolator.DEFAULT */
    press.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.25f:0.1f:0.25f:1];
    [layer addAnimation:press forKey:ExteriaBounceKey];
}

- (void)lift:(UIControl *)control {
    CALayer *layer = control.layer;
    if (![layer animationForKey:ExteriaBounceKey]) return;
    CGFloat from = ExteriaBounceShownScale(layer);
    if (![self animates:control]) {
        [layer removeAnimationForKey:ExteriaBounceKey];
        return;
    }
    BOOL appleLift = ExteriaThemeIsApple() || [objc_getAssociatedObject(control, &ExteriaBounceKey) doubleValue] < 0;
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:MOTION_SAMPLES];
    for (NSUInteger i = 0; i < MOTION_SAMPLES; ++i) {
        double time = (double)i / (MOTION_SAMPLES - 1);
        double t = time - 1;
        double progress = appleLift ? exteria_motion_progress(EXTERIA_MOTION_APPLE_COMPONENT, time)
                                    : t * t * ((BOUNCE_OVERSHOOT + 1) * t + BOUNCE_OVERSHOOT) + 1;
        [values addObject:[NSNumber numberWithDouble:from + (1 - from) * progress]];
    }
    CAKeyframeAnimation *spring = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    spring.values = values;
    spring.duration = appleLift ? exteria_motion_duration(EXTERIA_MOTION_APPLE_COMPONENT) : BOUNCE_RELEASE_SECONDS;
    spring.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [layer addAnimation:spring forKey:ExteriaBounceKey];
}

@end

void ExteriaAttachBounce(UIControl *control, CGFloat depth) {
    ExteriaBounceTarget *target = [ExteriaBounceTarget shared];
    BOOL attached = objc_getAssociatedObject(control, &ExteriaBounceKey) != nil;
    objc_setAssociatedObject(control, &ExteriaBounceKey, [NSNumber numberWithDouble:depth], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (attached) return;
    [control addTarget:target action:@selector(press:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [control addTarget:target action:@selector(lift:)
      forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
}

void ExteriaSetFrameRate(CADisplayLink *link, NSInteger framesPerSecond) {
    if (!link || framesPerSecond <= 0) return;
    SEL preferred = NSSelectorFromString(@"setPreferredFramesPerSecond:");
    if ([link respondsToSelector:preferred]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(link, preferred, framesPerSecond);
        return;
    }
    if ([link respondsToSelector:@selector(setFrameInterval:)]) link.frameInterval = (NSUInteger)MAX(1, 60 / framesPerSecond);
}

exteria_motion_curve ExteriaPopupCurve(BOOL entering) {
    if (ExteriaThemeIsApple()) return EXTERIA_MOTION_POPUP_APPLE_FADE;
    if (ExteriaThemeIsClassic()) return entering ? EXTERIA_MOTION_POPUP_CLASSIC_ENTER : EXTERIA_MOTION_POPUP_CLASSIC_EXIT;
    return entering ? EXTERIA_MOTION_POPUP_MODERN_ENTER : EXTERIA_MOTION_POPUP_MODERN_EXIT;
}

exteria_motion_curve ExteriaSheetCurve(BOOL entering) {
    if (!ExteriaThemeIsApple()) return ExteriaPopupCurve(entering);
    return entering ? EXTERIA_MOTION_APPLE_COMPONENT : EXTERIA_MOTION_APPLE_SHEET_EXIT;
}

exteria_motion_curve ExteriaSheetDimCurve(BOOL entering) {
    return ExteriaThemeIsApple() && entering ? EXTERIA_MOTION_APPLE_DIM : ExteriaPopupCurve(entering);
}

CGAffineTransform ExteriaAlertTransform(BOOL entering) {
    CGFloat scale = ExteriaThemeIsApple() ? (entering ? 1.15 : 1) : ExteriaPopupScale();
    return CGAffineTransformMakeScale(scale, scale);
}

exteria_motion_curve ExteriaAlertCurve(BOOL entering) {
    if (!ExteriaThemeIsApple()) return ExteriaPopupCurve(entering);
    return entering ? EXTERIA_MOTION_APPLE_ALERT : EXTERIA_MOTION_APPLE_LINEAR;
}

CGFloat ExteriaPopupScale(void) {
    return ExteriaThemeIsClassic() || ExteriaThemeIsApple() ? 0.95 : 0.9;
}
