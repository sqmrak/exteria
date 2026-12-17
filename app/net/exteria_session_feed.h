#import "exteria_session.h"
#import "exteria_message.h"
#include "exteria_feed.h"

@interface ExteriaNewsPost : NSObject
@property (nonatomic, retain) ExteriaDialog *dialog;
@property (nonatomic, retain) ExteriaMessage *message;
@property (nonatomic, assign) int64_t album;
@property (nonatomic, retain) UIImage *avatarThumbnail;
@property (nonatomic, retain) UIImage *mediaThumbnail;
@end

@interface ExteriaSession (Feed)
- (void)loadNewsRecommended:(BOOL)recommended refresh:(BOOL)refresh offset:(exteria_feed_position)offset
                 completion:(void (^)(NSArray *, exteria_feed_position, NSString *))completion;
@end
