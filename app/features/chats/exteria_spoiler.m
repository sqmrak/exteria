#import "exteria_spoiler.h"

#import "exteria_lite_mode.h"
#import "exteria_platform.h"
#include "exteria_motion.h"

BOOL ExteriaSpoilerAnimates(void) {
    return ExteriaLiteEnabled(EXTERIA_LITE_CHAT_SPOILER) && !ExteriaReduceMotionEnabled();
}

static UIImage *ExteriaDustDot(void) {
    static UIImage *dot;
    if (!dot) {
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(6, 6), NO, 1);
        [[UIColor whiteColor] setFill];
        CGContextFillEllipseInRect(UIGraphicsGetCurrentContext(), CGRectMake(0, 0, 6, 6));
        dot = [UIGraphicsGetImageFromCurrentImageContext() retain];
        UIGraphicsEndImageContext();
    }
    return dot;
}

CALayer *ExteriaSpoilerDust(NSArray *rects, UIColor *color, BOOL media) {
    if (!rects.count || !ExteriaSpoilerAnimates()) return nil;
    CALayer *dust = [CALayer layer];
    /* long articles can have hundreds of runs, keep both layer and particle counts bounded */
    CGFloat budget = media ? 950 : 1400;
    for (NSValue *box in rects) {
        CGRect rect = box.CGRectValue;
        if (CGRectIsEmpty(rect)) continue;
        if (budget <= 0 || dust.sublayers.count >= 32) break;
        CAEmitterCell *dot = [CAEmitterCell emitterCell];
        dot.contents = (id)ExteriaDustDot().CGImage;
        dot.color = color.CGColor;
        dot.scale = media ? 0.28 : 0.19;
        dot.scaleRange = 0.08;
        dot.lifetime = 1;
        dot.birthRate = MIN(budget, rect.size.width * rect.size.height * (media ? 0.025 : 0.35));
        budget -= dot.birthRate;
        dot.velocity = 9;
        dot.velocityRange = 8;
        dot.emissionRange = 2 * M_PI;
        dot.alphaRange = 0.45;
        dot.alphaSpeed = -0.85;
        CAEmitterLayer *cloud = [CAEmitterLayer layer];
        cloud.frame = rect;
        cloud.masksToBounds = YES;
        cloud.cornerRadius = media ? 0 : 4;
        cloud.emitterShape = kCAEmitterLayerRectangle;
        cloud.emitterMode = kCAEmitterLayerSurface;
        cloud.emitterSize = rect.size;
        cloud.emitterPosition = CGPointMake(rect.size.width / 2, rect.size.height / 2);
        cloud.emitterCells = [NSArray arrayWithObject:dot];
        cloud.beginTime = CACurrentMediaTime() - 1;
        [dust addSublayer:cloud];
    }
    return dust;
}

/* the gradient fills the rim of the hole, leaving the rest of the mask opaque */
static UIImage *ExteriaSpoilerRim(void) {
    static UIImage *rim;
    if (!rim) {
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(128, 128), NO, 1);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat colors[] = {0, 0, 0, 0, 0, 0, 0, 1};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
        CGPoint center = CGPointMake(64, 64);
        CGContextDrawRadialGradient(UIGraphicsGetCurrentContext(), gradient, center, 48, center, 63, kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        rim = [UIGraphicsGetImageFromCurrentImageContext() retain];
        UIGraphicsEndImageContext();
    }
    return rim;
}

static UIBezierPath *ExteriaSpoilerCutout(CGRect bounds, CGPoint point, CGFloat radius) {
    UIBezierPath *path = [UIBezierPath bezierPathWithRect:bounds];
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(point.x - radius, point.y - radius, 2 * radius, 2 * radius)]];
    return path;
}

void ExteriaRevealSpoiler(CALayer *cover, CGPoint point, void (^done)(void)) {
    CGSize size = cover.bounds.size;
    point.x -= cover.bounds.origin.x;
    point.y -= cover.bounds.origin.y;
    CGFloat reach = exteria_spoiler_reach(size.width, size.height, point.x, point.y);
    CFTimeInterval duration = exteria_spoiler_duration(reach);
    if (!duration || !ExteriaSpoilerAnimates()) {
        done();
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:done];
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = cover.bounds;
    mask.fillRule = kCAFillRuleEvenOdd;
    mask.masksToBounds = YES;
    CGFloat radius = reach / 0.75;
    mask.path = ExteriaSpoilerCutout(mask.bounds, point, radius).CGPath;
    CALayer *rim = [CALayer layer];
    rim.contents = (id)ExteriaSpoilerRim().CGImage;
    rim.bounds = CGRectMake(0, 0, 128, 128);
    rim.position = point;
    rim.transform = CATransform3DMakeScale(radius / 64, radius / 64, 1);
    [mask addSublayer:rim];
    cover.mask = mask;
    CABasicAnimation *hole = [CABasicAnimation animationWithKeyPath:@"path"];
    hole.fromValue = (id)ExteriaSpoilerCutout(mask.bounds, point, 1).CGPath;
    hole.toValue = (id)mask.path;
    CABasicAnimation *spread = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    spread.fromValue = [NSNumber numberWithDouble:1.0 / 64];
    spread.toValue = [NSNumber numberWithDouble:radius / 64];
    hole.duration = spread.duration = duration;
    hole.timingFunction = spread.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.22 :0.65 :0.32 :1];
    [mask addAnimation:hole forKey:@"spoiler.cutout"];
    [rim addAnimation:spread forKey:@"spoiler.rim"];
    [CATransaction commit];
}
