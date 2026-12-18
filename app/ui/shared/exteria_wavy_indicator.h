#import <UIKit/UIKit.h>

#define ExteriaWavyIndicatorHeight 10.0

@interface ExteriaWavyIndicator : UIView
@property (nonatomic, assign) float progress;
@property (nonatomic, assign, getter=isCircular) BOOL circular;
@property (nonatomic, assign, getter=isFlat) BOOL flat;
@property (nonatomic, assign) CGFloat wavelength;
@property (nonatomic, assign) CGFloat amplitude;  // Negative selects the progress-dependent default.
@property (nonatomic, assign) CGFloat gap;
@property (nonatomic, assign) CGFloat stopSize;
@end
