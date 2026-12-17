#import "exteria_gift_screen.h"
#import "exteria_session_profile.h"

@interface ExteriaProfileDetails : UIView
- (id)initWithSession:(ExteriaSession *)session own:(BOOL)own;
- (void)configure:(ExteriaFullUser *)user;
- (CGFloat)layoutMusic:(UIControl *)music x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width;
- (void)insertHoursInRows:(NSMutableArray *)rows inlineRange:(BOOL)inlineRange;
- (void)schedule:(UIView *)source;
@end
