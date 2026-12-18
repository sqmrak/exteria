#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

BOOL ExteriaSpoilerAnimates(void);
CALayer *ExteriaSpoilerDust(NSArray *rects, UIColor *color, BOOL media);
void ExteriaRevealSpoiler(CALayer *cover, CGPoint point, void (^done)(void));
