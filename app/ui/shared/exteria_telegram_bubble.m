#import "exteria_telegram_bubble.h"

#import "exteria_chat_settings.h"
#import "exteria_theme.h"

static UIImage *ExteriaAppleBubble(BOOL outgoing, BOOL joinsPrevious, BOOL joinsNext, BOOL tail) {
    static NSCache *images;
    if (!images) {
        images = [[NSCache alloc] init];
        images.countLimit = 32;
    }
    NSUInteger shape = (outgoing << 3) | (joinsPrevious << 2) | (joinsNext << 1) | tail;
    NSInteger radius = MIN(16, ExteriaChatBubbleRadius());
    NSNumber *key = [NSNumber numberWithUnsignedInteger:(ExteriaThemeRevision() * 17 + radius) * 16 + shape];
    UIImage *image = [images objectForKey:key];
    if (image) return image;

    CGFloat width = tail ? 39 : 33;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, 33), NO, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!outgoing) {
        CGContextTranslateCTM(context, width, 0);
        CGContextScaleCTM(context, -1, 1);
    }
    CGFloat top = joinsPrevious ? MIN(8, radius) : radius;
    CGFloat bottom = joinsNext ? MIN(8, radius) : radius;
    [(outgoing ? ExteriaColorBubbleOut() : ExteriaColorBubbleIn()) setFill];
    CGContextMoveToPoint(context, 16, 0);
    CGContextAddArcToPoint(context, 33, 0, 33, 16, top);
    CGContextAddArcToPoint(context, 33, 33, 16, 33, bottom);
    CGContextAddArcToPoint(context, 0, 33, 0, 16, radius);
    CGContextAddArcToPoint(context, 0, 0, 16, 0, radius);
    CGContextClosePath(context);
    CGContextFillPath(context);

    if (tail) {
        CGContextFillRect(context, CGRectMake(16.5, 16, 16.5, 9));
        CGContextMoveToPoint(context, 24, 24.5);
        CGContextAddQuadCurveToPoint(context, 24, 33, 37.5, 33);
        CGContextAddQuadCurveToPoint(context, 51, 33, 51, 24.5);
        CGContextClosePath(context);
        CGContextFillPath(context);
        CGContextSetBlendMode(context, kCGBlendModeClear);
        CGContextFillEllipseInRect(context, CGRectMake(33, 14, 23, 21));
    }
    image = [UIGraphicsGetImageFromCurrentImageContext() stretchableImageWithLeftCapWidth:(!outgoing && tail ? 22 : 16)
                                                                           topCapHeight:16];
    UIGraphicsEndImageContext();
    if (image) [images setObject:image forKey:key];
    return image;
}

void ExteriaDrawTelegramBubble(CGContextRef context, CGRect rect, BOOL outgoing,
                               BOOL joinsPrevious, BOOL joinsNext, CGFloat tail) {
    CGFloat width = rect.size.width - tail, height = rect.size.height;
    if (width <= 0 || height <= 0) return;
    if (ExteriaThemeIsApple()) {
        UIImage *image = ExteriaAppleBubble(outgoing, joinsPrevious, joinsNext, tail > 0);
        UIGraphicsPushContext(context);
        [image drawInRect:rect];
        UIGraphicsPopContext();
        return;
    }
    CGFloat radius = MIN((CGFloat)ExteriaChatBubbleRadius(), MIN(width, height) / 2);
    CGFloat top = joinsPrevious ? MIN(5, radius) : radius;
    CGFloat bottom = joinsNext ? MIN(5, radius) : radius;

    /* draw the tail as part of the bubble so there is no seam where the curves meet */
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, outgoing ? CGRectGetMinX(rect) : CGRectGetMaxX(rect), CGRectGetMinY(rect));
    if (!outgoing) CGContextScaleCTM(context, -1, 1);
    CGContextBeginPath(context);
    CGContextMoveToPoint(context, radius, 0);
    CGContextAddArcToPoint(context, width, 0, width, top, top);
    if (tail > 0) {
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
