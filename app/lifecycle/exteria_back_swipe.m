#import "exteria_back_swipe.h"

#import <QuartzCore/QuartzCore.h>
#import "exteria_platform.h"
#import "exteria_theme.h"
#import "exteria_animation.h"
#import "exteria_wave_progress.h"

#include "exteria_motion.h"

/* a finger that starts inside this width always pulls the screen back; further in, only where nothing under it takes a rightward drag itself */
#define EDGE_WIDTH 24.0
#define PARALLAX 0.3

@interface ExteriaBackSwipe () <UIGestureRecognizerDelegate> {
    UINavigationController *_navigation;
    UIPanGestureRecognizer *_pan;
    UIView *_top;
    UIView *_below;
    UIView *_dim;
    UIView *_belowHost;
    NSUInteger _belowIndex;
    CGRect _belowBounds;
    CGPoint _belowCenter;
    CGAffineTransform _belowTransform;
    CGAffineTransform _topTransform;
    CGColorRef _shadowColor;
    CGPathRef _shadowPath;
    float _shadowOpacity;
    CGFloat _shadowRadius;
    CGSize _shadowOffset;
    UIGestureRecognizer *_systemPan;
    BOOL _systemPanEnabled;
    CGFloat _width;
    BOOL _active;
}
@end

/* the armv7 sdk predates transition contexts, only ios 7 and later request an animator */
#if __IPHONE_OS_VERSION_MAX_ALLOWED < 70000
@protocol ExteriaNavigationContext <NSObject>
- (UIView *)containerView;
- (CGRect)finalFrameForViewController:(UIViewController *)controller;
- (BOOL)transitionWasCancelled;
- (void)completeTransition:(BOOL)completed;
@end
typedef id<ExteriaNavigationContext> ExteriaTransitionContext;
@interface ExteriaNavigationAnimator : NSObject
#else
typedef id<UIViewControllerContextTransitioning> ExteriaTransitionContext;
@interface ExteriaNavigationAnimator : NSObject <UIViewControllerAnimatedTransitioning>
#endif
@property (nonatomic, retain) UIViewController *from;
@property (nonatomic, retain) UIViewController *to;
@property (nonatomic, assign) BOOL popping;
@end

@implementation ExteriaNavigationAnimator

- (void)dealloc {
    [_from release];
    [_to release];
    [super dealloc];
}

- (NSTimeInterval)transitionDuration:(ExteriaTransitionContext)context {
    (void)context;
    return exteria_motion_duration(EXTERIA_MOTION_APPLE_NAVIGATION);
}

- (void)animateTransition:(ExteriaTransitionContext)context {
    UIView *host = [context containerView];
    UIView *front = _popping ? _from.view : _to.view;
    UIView *back = _popping ? _to.view : _from.view;
    CGRect frame = [context finalFrameForViewController:_to];
    _to.view.frame = CGRectIsEmpty(frame) ? host.bounds : frame;
    if (_popping) [host insertSubview:back belowSubview:front];
    else [host addSubview:front];
    UIView *dim = [[[UIView alloc] initWithFrame:host.bounds] autorelease];
    dim.backgroundColor = [UIColor blackColor];
    dim.alpha = _popping ? 0.1 : 0;
    dim.userInteractionEnabled = NO;
    [host insertSubview:dim belowSubview:front];
    CGFloat width = host.bounds.size.width;
    CGAffineTransform originalFront = front.transform;
    CGAffineTransform originalBack = back.transform;
    CGAffineTransform outside = CGAffineTransformTranslate(originalFront, width, 0);
    CGAffineTransform behind = CGAffineTransformTranslate(originalBack, -PARALLAX * width, 0);
    if (_popping) back.transform = behind;
    else front.transform = outside;
    exteria_motion_curve curve = EXTERIA_MOTION_APPLE_NAVIGATION;
    ExteriaAnimateView(dim, CGAffineTransformIdentity, _popping ? 0 : 0.1, curve, nil);
    ExteriaAnimateView(back, _popping ? originalBack : behind, back.alpha, curve, nil);
    ExteriaAnimateView(front, _popping ? outside : originalFront, front.alpha, curve, ^(BOOL finished) {
        (void)finished;
        BOOL completed = ![context transitionWasCancelled];
        [dim removeFromSuperview];
        [context completeTransition:completed];
        front.transform = originalFront;
        back.transform = originalBack;
    });
}

@end

@implementation ExteriaBackSwipe

+ (id)animationFrom:(UIViewController *)from to:(UIViewController *)to popping:(BOOL)popping {
    if (!ExteriaThemeIsApple() || ExteriaReduceMotionEnabled() || ![UIView areAnimationsEnabled]) return nil;
    ExteriaNavigationAnimator *animator = [[[ExteriaNavigationAnimator alloc] init] autorelease];
    animator.from = from;
    animator.to = to;
    animator.popping = popping;
    return animator;
}

- (id)initWithNavigationController:(UINavigationController *)navigation {
    self = [super init];
    if (!self) return nil;
    _navigation = navigation;
    /* ios 7's recognizer must not move the same screens alongside this ios 5 transition */
    if ([navigation respondsToSelector:NSSelectorFromString(@"interactivePopGestureRecognizer")]) {
        _systemPan = [[navigation valueForKey:@"interactivePopGestureRecognizer"] retain];
        _systemPanEnabled = _systemPan.enabled;
        _systemPan.enabled = NO;
    }
    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panned:)];
    _pan.delegate = self;
    _pan.maximumNumberOfTouches = 1;
    [navigation.view addGestureRecognizer:_pan];
    return self;
}

- (void)dealloc {
    _pan.delegate = nil;
    [_pan.view removeGestureRecognizer:_pan];
    [_pan release];
    if (_active) [self finishPopping:NO];
    _systemPan.enabled = _systemPanEnabled;
    [_systemPan release];
    [super dealloc];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (gesture != _pan || _active || _navigation.viewControllers.count < 2 || _navigation.presentedViewController) return NO;
    UIViewController *top = _navigation.topViewController;
    if (!top.isViewLoaded || !top.view.window) return NO;
    if ([top respondsToSelector:@selector(blocksBackSwipe)] && [(id<ExteriaBackSwipeBlocking>)top blocksBackSwipe]) return NO;
    /* a push still moving its content container must finish before a drag takes ownership */
    for (UIView *view = top.view; view; view = view.superview) {
        if (view.layer.animationKeys.count) return NO;
        if (view == _navigation.view) break;
    }
    CGPoint velocity = [_pan velocityInView:_navigation.view];
    return velocity.x > 0 && fabs(velocity.x) > fabs(velocity.y);
}

/* whether the view takes a rightward drag for itself: a slider, a swipe to the right (emoji pages, photo paging), or a horizontal scroll view that is not at its left end */
static BOOL ExteriaViewTakesRightwardDrag(UIView *view) {
    if ([view isKindOfClass:[UISlider class]]) return YES;
    for (UIGestureRecognizer *recognizer in view.gestureRecognizers) {
        if (!recognizer.enabled || ![recognizer isKindOfClass:[UISwipeGestureRecognizer class]]) continue;
        if (((UISwipeGestureRecognizer *)recognizer).direction & UISwipeGestureRecognizerDirectionRight) return YES;
    }
    if (![view isKindOfClass:[UIScrollView class]]) return NO;
    UIScrollView *scroll = (UIScrollView *)view;
    return scroll.scrollEnabled && scroll.contentSize.width > scroll.bounds.size.width + 1 && scroll.contentOffset.x > -scroll.contentInset.left + 1;
}

/* the place of the touch is judged where it lands, since by the first movement the finger has left it */
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    (void)gesture;
    /* a seek bar that begins inside the edge strip (the wave bar of the profile player starts a few points in) is dragged, never a swipe back */
    if ([touch.view isKindOfClass:[UISlider class]] || [touch.view isKindOfClass:[ExteriaWaveProgress class]]) return NO;
    if ([touch locationInView:_navigation.view].x < EDGE_WIDTH) return YES;
    for (UIView *view = touch.view; view && view != _navigation.view; view = view.superview) {
        if (ExteriaViewTakesRightwardDrag(view)) return NO;
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)gesture;
    (void)other;
    return NO;
}

- (void)begin {
    NSArray *stack = _navigation.viewControllers;
    if (stack.count < 2) return;
    UIViewController *top = [stack objectAtIndex:stack.count - 1];
    UIViewController *below = [stack objectAtIndex:stack.count - 2];
    if (!top.isViewLoaded || !top.view.superview || !below.view) return;
    UIView *host = top.view.superview;
    _width = top.view.bounds.size.width;
    if (_width <= 0) return;
    _active = YES;
    _top = [top.view retain];
    _below = [below.view retain];
    _topTransform = _top.transform;
    _belowHost = [_below.superview retain];
    _belowIndex = [_belowHost.subviews indexOfObjectIdenticalTo:_below];
    _belowBounds = _below.bounds;
    _belowCenter = _below.center;
    _belowTransform = _below.transform;
    /* use the content container's size without resetting a table controller's scroll offset */
    _below.transform = CGAffineTransformIdentity;
    CGRect bounds = _belowBounds;
    bounds.size = _top.bounds.size;
    _below.bounds = bounds;
    _below.center = _top.center;
    [host insertSubview:_below belowSubview:_top];
    [_below setNeedsLayout];
    [_below layoutIfNeeded];
    _below.transform = CGAffineTransformMakeTranslation(-_width * PARALLAX, 0);
    _dim = [[UIView alloc] initWithFrame:_top.frame];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:ExteriaThemeIsApple() ? 0.1 : 0.25];
    _dim.userInteractionEnabled = NO;
    [host insertSubview:_dim aboveSubview:_below];
    if (_top.layer.shadowColor) _shadowColor = CGColorRetain(_top.layer.shadowColor);
    if (_top.layer.shadowPath) _shadowPath = CGPathRetain(_top.layer.shadowPath);
    _shadowOpacity = _top.layer.shadowOpacity;
    _shadowRadius = _top.layer.shadowRadius;
    _shadowOffset = _top.layer.shadowOffset;
    _top.layer.shadowColor = [UIColor blackColor].CGColor;
    _top.layer.shadowOpacity = 0.3f;
    _top.layer.shadowRadius = 6;
    _top.layer.shadowOffset = CGSizeZero;
    /* a fixed outline avoids rendering the whole screen into an offscreen shadow on every drag frame */
    _top.layer.shadowPath = [UIBezierPath bezierPathWithRect:_top.bounds].CGPath;
}

- (void)moveTo:(CGFloat)x {
    CGFloat progress = MAX(0, MIN(1, x / _width));
    _top.transform = CGAffineTransformTranslate(_topTransform, progress * _width, 0);
    _below.transform = CGAffineTransformMakeTranslation(-_width * PARALLAX * (1 - progress), 0);
    _dim.alpha = 1 - progress;
}

/* puts every view back as the navigation controller expects to find it, whichever way the swipe ended */
- (void)finishPopping:(BOOL)pops {
    /* detach the outgoing screen before restoring it, so a completed swipe never flashes back to its start */
    BOOL popped = pops && _navigation.topViewController.view == _top;
    if (popped) [_navigation popViewControllerAnimated:NO];
    _top.transform = _topTransform;
    _top.layer.shadowColor = _shadowColor;
    _top.layer.shadowPath = _shadowPath;
    _top.layer.shadowOpacity = _shadowOpacity;
    _top.layer.shadowRadius = _shadowRadius;
    _top.layer.shadowOffset = _shadowOffset;
    if (_shadowColor) CGColorRelease(_shadowColor);
    if (_shadowPath) CGPathRelease(_shadowPath);
    _shadowColor = NULL;
    _shadowPath = NULL;
    [_dim removeFromSuperview];
    if (!popped && _navigation.topViewController.view != _below) {
        [_below removeFromSuperview];
        _below.transform = CGAffineTransformIdentity;
        _below.bounds = _belowBounds;
        _below.center = _belowCenter;
        _below.transform = _belowTransform;
        if (_belowHost) [_belowHost insertSubview:_below atIndex:MIN(_belowIndex, _belowHost.subviews.count)];
    } else if (!popped) {
        _below.transform = CGAffineTransformIdentity;
    }
    [_belowHost release];
    _belowHost = nil;
    [_dim release];
    _dim = nil;
    [_top release];
    _top = nil;
    [_below release];
    _below = nil;
    _active = NO;
}

- (void)releaseSwipe:(exteria_motion_swipe)plan velocity:(CGFloat)velocity {
    double target = plan.completes ? 1 : 0;
    NSMutableArray *front = [NSMutableArray arrayWithCapacity:49];
    NSMutableArray *back = [NSMutableArray arrayWithCapacity:49];
    NSMutableArray *shade = [NSMutableArray arrayWithCapacity:49];
    for (int i = 0; i <= 48; ++i) {
        CGFloat progress = exteria_motion_apple_release(plan.progress, target, velocity / _width, i / 120.0);
        CGAffineTransform top = CGAffineTransformTranslate(_topTransform, progress * _width, 0);
        [front addObject:[NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(top)]];
        [back addObject:[NSNumber numberWithDouble:-_width * PARALLAX * (1 - progress)]];
        [shade addObject:[NSNumber numberWithDouble:1 - progress]];
    }
    CAKeyframeAnimation *outgoing = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    CAKeyframeAnimation *incoming = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    CAKeyframeAnimation *dim = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    outgoing.values = front;
    incoming.values = back;
    dim.values = shade;
    outgoing.duration = incoming.duration = dim.duration = 0.4;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{ [self finishPopping:plan.completes]; }];
    [self moveTo:target * _width];
    [_top.layer addAnimation:outgoing forKey:@"exteria.back"];
    [_below.layer addAnimation:incoming forKey:@"exteria.back"];
    [_dim.layer addAnimation:dim forKey:@"exteria.back"];
    [CATransaction commit];
}

- (void)panned:(UIPanGestureRecognizer *)pan {
    switch (pan.state) {
    case UIGestureRecognizerStateBegan:
        [self begin];
        if (_active) [self moveTo:[pan translationInView:_navigation.view].x];
        break;
    case UIGestureRecognizerStateChanged:
        if (_active) [self moveTo:[pan translationInView:_navigation.view].x];
        break;
    case UIGestureRecognizerStateEnded:
    case UIGestureRecognizerStateCancelled:
    case UIGestureRecognizerStateFailed: {
        if (!_active) break;
        CGFloat x = [pan translationInView:_navigation.view].x;
        CGFloat velocity = [pan velocityInView:_navigation.view].x;
        exteria_motion_swipe plan = exteria_motion_back_swipe(_width, x, velocity, pan.state == UIGestureRecognizerStateEnded);
        [self moveTo:(CGFloat)plan.progress * _width];
        if (plan.duration == 0 || ExteriaReduceMotionEnabled()) {
            [self moveTo:plan.completes ? _width : 0];
            [self finishPopping:plan.completes];
            break;
        }
        if (ExteriaThemeIsApple() && [UIView areAnimationsEnabled]) {
            [self releaseSwipe:plan velocity:pan.state == UIGestureRecognizerStateEnded ? velocity : 0];
            break;
        }
        [UIView animateWithDuration:plan.duration delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            [self moveTo:plan.completes ? _width : 0];
        } completion:^(BOOL finished) {
            (void)finished;
            [self finishPopping:plan.completes];
        }];
        break;
    }
    default:
        break;
    }
}

@end
