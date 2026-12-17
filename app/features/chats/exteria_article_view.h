#import <UIKit/UIKit.h>

@class ExteriaMediaCache, ExteriaRichDocument, ExteriaRichLayout;

@interface ExteriaArticleView : UIView
- (id)initWithDocument:(ExteriaRichDocument *)document cache:(ExteriaMediaCache *)cache;
@property (nonatomic, copy) void (^closeHandler)(void);
@property (nonatomic, copy) void (^openLink)(NSString *url);
@property (nonatomic, copy) void (^openMedia)(ExteriaRichLayout *layout, NSUInteger index);
@property (nonatomic, assign) UIEdgeInsets insets;
- (void)replaceDocument:(ExteriaRichDocument *)document;
@end
