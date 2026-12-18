#import <UIKit/UIKit.h>

@protocol ExteriaSliderValues
@property (nonatomic, assign) float minimumValue;
@property (nonatomic, assign) float maximumValue;
@property (nonatomic, assign) float value;
- (void)setTrackColor:(UIColor *)color;
@end

UIControl<ExteriaSliderValues> *ExteriaMediaSlider(void);
