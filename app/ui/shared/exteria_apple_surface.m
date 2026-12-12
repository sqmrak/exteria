#import "exteria_apple_surface.h"

#import <objc/runtime.h>

#import "exteria_animation.h"
#import "exteria_blur.h"
#import "exteria_platform.h"

static char ExteriaAppleBlurKey;

static void ExteriaApplyAppleFill(UIView *view, UIColor *color, CGFloat alpha, CGFloat blurTint, BOOL dark) {
    if (!view) return;
    BOOL opaque = ExteriaThemeAppleOpaque();
    UIView *blur = objc_getAssociatedObject(view, &ExteriaAppleBlurKey);
    if (opaque && blur) {
        [blur removeFromSuperview];
        objc_setAssociatedObject(view, &ExteriaAppleBlurKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        blur = nil;
    }
    if (!opaque && !blur) {
        blur = ExteriaSystemBlur(dark);
        if (blur) {
            blur.frame = view.bounds;
            blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            blur.userInteractionEnabled = NO;
            blur.clipsToBounds = YES;
            /* UIKit can reorder a button's image and title when its state changes */
            blur.layer.zPosition = -1;
            [view insertSubview:blur atIndex:0];
            objc_setAssociatedObject(view, &ExteriaAppleBlurKey, blur, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (blur) {
        blur.layer.cornerRadius = view.layer.cornerRadius;
        UIView *content = [blur valueForKey:@"contentView"];
        /* fading the blur itself exposes sharp letters from the original layer below */
        content.backgroundColor = [color colorWithAlphaComponent:blurTint];
        view.opaque = NO;
        view.backgroundColor = [UIColor clearColor];
    } else {
        view.opaque = opaque;
        view.backgroundColor = [color colorWithAlphaComponent:opaque ? 1 : alpha];
    }
}

void ExteriaPopupSurface(UIView *view, CGFloat radius, UIColor *color) {
    view.layer.cornerRadius = radius;
    if (ExteriaThemeIsApple()) {
        BOOL dark = ExteriaThemeIsDark();
        ExteriaApplyAppleFill(view, color, dark ? 0.72 : 0.80, 0.40, dark);
    } else {
        view.backgroundColor = color;
    }
}

void ExteriaAppleSendFill(UIView *view, BOOL active) {
    if (active) ExteriaApplyAppleFill(view, ExteriaColorAccent(), 0.96, 0.86, ExteriaThemeIsDark());
    else ExteriaAppleSurfaceFill(view, 0.82);
}

void ExteriaAppleSurfaceFill(UIView *view, CGFloat alpha) {
    ExteriaAppleSurfaceTintedFill(view, alpha, 0.40);
}

void ExteriaAppleSurfaceTintedFill(UIView *view, CGFloat alpha, CGFloat blurTint) {
    ExteriaApplyAppleFill(view, ExteriaColorBar(), alpha, blurTint, ExteriaThemeIsDark());
}

static void ExteriaAppleSurfaceShape(UIView *view, CGFloat radius, CGColorRef border) {
    view.layer.cornerRadius = radius;
    view.layer.borderWidth = 1.0 / ExteriaScreenScale();
    view.layer.borderColor = border;
    if ([view isKindOfClass:[UIControl class]]) {
        view.clipsToBounds = YES;
        ExteriaAttachBounce((UIControl *)view, -0.05);
    }
}

void ExteriaAppleSurfaceWithAlpha(UIView *view, CGFloat radius, CGFloat alpha) {
    BOOL dark = ExteriaThemeIsDark();
    ExteriaAppleSurfaceShape(view, radius, [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.16 : 0.10].CGColor);
    ExteriaAppleSurfaceFill(view, alpha);
}

void ExteriaAppleSurface(UIView *view, CGFloat radius) {
    ExteriaAppleSurfaceWithAlpha(view, radius, ExteriaThemeIsDark() ? 0.84 : 0.90);
}

void ExteriaAppleMediaSurface(UIView *view, CGFloat radius) {
    /* camera and call controls use white glyphs even in the day palette */
    ExteriaAppleSurfaceShape(view, radius, [UIColor colorWithWhite:1 alpha:0.22].CGColor);
    ExteriaApplyAppleFill(view, [UIColor colorWithWhite:0.06 alpha:1], 0.56, 0.40, YES);
}

UIView *ExteriaAppleSurfaceBehindLabel(UILabel *label, CGFloat radius, BOOL media) {
    /* a label draws its text in its own layer, below any blur subview */
    UIView *surface = [[[UIView alloc] init] autorelease];
    if (media) ExteriaAppleMediaSurface(surface, radius);
    else ExteriaAppleSurface(surface, radius);
    surface.userInteractionEnabled = NO;
    label.backgroundColor = [UIColor clearColor];
    label.frame = surface.bounds;
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [surface addSubview:label];
    return surface;
}
