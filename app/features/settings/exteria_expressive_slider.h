#import <UIKit/UIKit.h>

/* the settings slider for Apple and Modern; main thread only */
@interface ExteriaExpressiveSlider : UIControl

@property (nonatomic, assign) float minimumValue;
@property (nonatomic, assign) float maximumValue;
@property (nonatomic, assign) float value;

@end
