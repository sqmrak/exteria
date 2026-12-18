#import "exteria_gift_screen.h"

@interface ExteriaChatCalendar : ExteriaGiftScreen
- (void)openDialog:(ExteriaDialog *)dialog date:(int32_t)date selected:(void (^)(int32_t messageId))selected;
@end
