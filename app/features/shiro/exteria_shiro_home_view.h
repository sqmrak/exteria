#import <UIKit/UIKit.h>

#import "exteria_shiro_power_button.h"

@interface ExteriaShiroHomeView : UIView

@property (nonatomic, readonly) UIControl *power;
@property (nonatomic, readonly) UILabel *stateLabel;
@property (nonatomic, readonly) UILabel *cardTitle;
@property (nonatomic, readonly) UILabel *cardSubtitle;
/* the plate takes taps only when the controller turns them on, such as for the Turn off action after a failure */
@property (nonatomic, readonly) UIControl *card;

- (void)setPowerState:(ExteriaShiroPowerState)state;
- (void)applyTheme;

@end
