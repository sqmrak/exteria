#import "exteria_community_badge.h"

#import "exteria_symbol.h"
#import "exteria_theme.h"

UIImage *ExteriaCommunityBadgeImage(void) {
    static UIImage *badge;
    static UIColor *screen, *accent;
    UIColor *background = ExteriaColorScreen();
    UIColor *fill = ExteriaColorAccent();
    if (badge && [screen isEqual:background] && [accent isEqual:fill]) return badge;
    [screen release];
    screen = [background retain];
    [accent release];
    accent = [fill retain];
    CGFloat side = EXTERIA_COMMUNITY_BADGE_SIDE;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
    /* a ring in the screen color keeps the badge apart from the avatar under it */
    [screen set];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, side, side)] fill];
    [accent set];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(2, 2, side - 4, side - 4)] fill];
    CGFloat arrow = side * 0.7;
    [ExteriaModernSymbolImage(ExteriaSymbolArrowDown, arrow, [UIColor whiteColor]) drawAtPoint:CGPointMake((side - arrow) / 2, (side - arrow) / 2)];
    [badge release];
    badge = [UIGraphicsGetImageFromCurrentImageContext() retain];
    UIGraphicsEndImageContext();
    return badge;
}
