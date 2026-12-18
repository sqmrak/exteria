#import "exteria_gift_screen.h"
#import "exteria_session_profile.h"

@interface ExteriaProfileDetails : UIView
- (id)initWithSession:(ExteriaSession *)session own:(BOOL)own;
- (void)configure:(ExteriaFullUser *)user balanceLoaded:(void (^)(void))loaded;
- (CGFloat)layoutMusic:(UIControl *)music x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width;
- (void)insertHoursInRows:(NSMutableArray *)rows inlineRange:(BOOL)inlineRange;
- (void)schedule:(UIView *)source;
@end

@interface ExteriaHoursController : ExteriaGiftScreen
@property (nonatomic, assign) exteria_work_hours hours;
@property (nonatomic, copy) void (^saved)(void);
@end
