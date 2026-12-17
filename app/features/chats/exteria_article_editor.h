#import <UIKit/UIKit.h>

@interface ExteriaArticleEditor : UIViewController
- (id)initWithDraftPath:(NSString *)path send:(BOOL (^)(NSString *markdown))send;
@end
