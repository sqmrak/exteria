#import <UIKit/UIKit.h>

#define ExteriaWavyIndicatorHeight 10.0

@interface ExteriaWavyIndicator : UIView
@property (nonatomic, retain) UIColor *indicatorColor;
@property (nonatomic, assign) float progress;
@property (nonatomic, assign, getter=isCircular) BOOL circular;
@property (nonatomic, assign, getter=isFlat) BOOL flat;
@property (nonatomic, assign) CGFloat wavelength;
/* a negative amplitude follows the progress of the bar */
@property (nonatomic, assign) CGFloat amplitude;
@property (nonatomic, assign) CGFloat gap;
@property (nonatomic, assign) CGFloat stopSize;
@end
