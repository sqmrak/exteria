#import "exteria_telegram_bubble.h"

#import "exteria_chat_settings.h"
#import "exteria_theme.h"

void ExteriaDrawTelegramBubble(CGContextRef context, CGRect rect, BOOL outgoing,
                               BOOL joinsPrevious, BOOL joinsNext, CGFloat tail) {
    CGFloat width = rect.size.width - tail, height = rect.size.height;
    if (!context || !(width > 0 && height > 0) || !isfinite(width) || !isfinite(height)) return;
    /* iOS 7 can fault in Draw3PartSlice when stretching the apple bubble bitmap */
    BOOL apple = ExteriaThemeIsApple();
    CGFloat radius = MIN((CGFloat)ExteriaChatBubbleRadius(), MIN(width, height) / 2);
    if (apple) radius = MIN(16, radius);
    CGFloat joined = MIN(apple ? 8 : 5, radius);
    CGFloat top = joinsPrevious ? joined : radius;
    CGFloat bottom = joinsNext ? joined : radius;

    /* draw the tail as part of the bubble so there is no seam where the curves meet */
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, outgoing ? CGRectGetMinX(rect) : CGRectGetMaxX(rect), CGRectGetMinY(rect));
    if (!outgoing) CGContextScaleCTM(context, -1, 1);
    CGContextBeginPath(context);
    CGContextMoveToPoint(context, radius, 0);
    CGContextAddArcToPoint(context, width, 0, width, top, top);
    if (apple && tail > 0) {
        CGFloat rise = MIN(8.5, height / 2);
        CGFloat inset = MIN(6, bottom * 0.5);
        CGContextAddLineToPoint(context, width, height - rise);
        CGContextAddQuadCurveToPoint(context, width + tail * 0.18, height - rise * 0.3, width + tail, height);
        CGContextAddQuadCurveToPoint(context, width, height, width - inset, height - rise * 0.34);
        CGContextAddQuadCurveToPoint(context, width - bottom * 0.65, height, width - bottom, height);
    } else if (tail > 0) {
        CGFloat rise = MIN(10, height / 2);
        CGContextAddLineToPoint(context, width, height - rise);
        CGContextAddCurveToPoint(context, width, height - rise * 0.45, width + tail * 0.35, height - 2,
                                 width + tail, height - 1);
        CGContextAddQuadCurveToPoint(context, width + tail * 0.55, height, width - MIN(radius, 4), height);
    } else {
        CGContextAddArcToPoint(context, width, height, width - bottom, height, bottom);
    }
    CGContextAddArcToPoint(context, 0, height, 0, height - radius, radius);
    CGContextAddArcToPoint(context, 0, 0, radius, 0, radius);
    CGContextClosePath(context);
    [(outgoing ? ExteriaColorBubbleOut() : ExteriaColorBubbleIn()) setFill];
    CGContextFillPath(context);
    CGContextRestoreGState(context);
}
