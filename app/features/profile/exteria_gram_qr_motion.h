#import <UIKit/UIKit.h>

@interface ExteriaGramQrMotion : UIView
- (id)initWithAddress:(NSString *)address;
- (void)setRunning:(BOOL)running;
- (void)layoutAroundPaper:(CGRect)paper code:(CGRect)code;
@end
