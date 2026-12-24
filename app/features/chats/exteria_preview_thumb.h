#import <UIKit/UIKit.h>

#import "exteria_media_cache.h"
@class ExteriaDialog;

/* the small rounded picture before the preview text of a chat list row whose last message is a photo or a video */
@interface ExteriaPreviewThumb : UIImageView

/* points on a side, and the room the picture takes with the gap before the text */
+ (CGFloat)side;
+ (CGFloat)room;

- (void)showDialog:(ExteriaDialog *)dialog cache:(ExteriaMediaCache *)cache;

@end
