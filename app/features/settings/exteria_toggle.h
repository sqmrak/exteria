#import <UIKit/UIKit.h>

/* Apple and Modern draw their own tracks, Classic keeps the system switch */
@interface ExteriaToggle : UIControl

@property (nonatomic, assign, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
/* the size of the switch in the theme of the moment, what a row lays its text out beside */
+ (CGSize)controlSize;

@end
