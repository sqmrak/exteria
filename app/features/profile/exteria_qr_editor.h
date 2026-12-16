#import <UIKit/UIKit.h>

@class ExteriaSession, ExteriaMediaCache, ExteriaStarGift;

@interface ExteriaQrEditor : UIControl

- (id)initWithSession:(ExteriaSession *)session media:(ExteriaMediaCache *)media;
@property (nonatomic, readonly) BOOL expanded;
@property (nonatomic, readonly) UIColor *ink;
@property (nonatomic, readonly) UIColor *pattern;
@property (nonatomic, readonly) uint32_t centerColor;
@property (nonatomic, readonly) uint32_t edgeColor;
@property (nonatomic, readonly) ExteriaStarGift *gift;
- (void)applyWallpaper:(UIImageView *)view;
- (void)collapse;

@end
