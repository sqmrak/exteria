#import <QuartzCore/QuartzCore.h>

#import "exteria_platform.h"
#import "exteria_theme.h"
#include "exteria_column.h"

void ExteriaPopupSurface(UIView *view, CGFloat radius, UIColor *color);
void ExteriaAppleSurface(UIView *view, CGFloat radius);
void ExteriaAppleSurfaceWithAlpha(UIView *view, CGFloat radius, CGFloat alpha);
void ExteriaAppleSendFill(UIView *view, BOOL active);
void ExteriaAppleSurfaceFill(UIView *view, CGFloat alpha);
void ExteriaAppleSurfaceTintedFill(UIView *view, CGFloat alpha, CGFloat blurTint);
void ExteriaAppleMediaSurface(UIView *view, CGFloat radius);
UIView *ExteriaAppleSurfaceBehindLabel(UILabel *label, CGFloat radius, BOOL media);

/* keep the title centered until a back count or a translated action needs its space */
static inline CGRect ExteriaAppleTitleFrame(CGRect column, CGFloat top, CGFloat leading, CGFloat trailing, CGFloat limit) {
    exteria_column title;
    if (exteria_column_place(column.size.width, leading, trailing, limit, &title) != EXTERIA_OK) return CGRectZero;
    return CGRectMake(column.origin.x + floor(title.x), top, title.width, 40);
}
