#import "exteria_session.h"

@interface ExteriaSession (Calendar)
- (void)calendarOfDialog:(ExteriaDialog *)dialog from:(int32_t)start until:(int32_t)end completion:(void (^)(NSArray *messages, NSString *error))completion;
- (void)messageOfDialog:(ExteriaDialog *)dialog atDay:(int32_t)date completion:(void (^)(int32_t messageId, NSString *error))completion;
@end
