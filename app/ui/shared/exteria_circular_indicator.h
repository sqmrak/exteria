#import <UIKit/UIKit.h>

#define ExteriaCircularIndicatorDiameter 40.0

@interface ExteriaCircularIndicator : UIView

@property (nonatomic, assign) float progress;
@property (nonatomic, assign, getter=isIndeterminate) BOOL indeterminate;
@property (nonatomic, assign) CGFloat strokeWidth;
@property (nonatomic, assign) CGFloat gapSize;
@property (nonatomic, assign) CGLineCap strokeCap;
/* Nil selects the current theme's Primary and SecondaryContainer roles. The
   default indeterminate track is transparent. */
@property (nonatomic, retain) UIColor *indicatorColor;
@property (nonatomic, retain) UIColor *trackColor;
- (void)setProgress:(float)progress animated:(BOOL)animated;

@end
