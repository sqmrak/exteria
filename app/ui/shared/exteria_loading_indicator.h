#import <UIKit/UIKit.h>

@interface ExteriaLoadingIndicator : UIView
@property (nonatomic, assign, getter=isContained) BOOL contained;
@end

@interface ExteriaActivityIndicator : UIView
- (id)initWithActivityIndicatorStyle:(UIActivityIndicatorViewStyle)style;
@property (nonatomic, assign) BOOL hidesWhenStopped;
@property (nonatomic, readonly, getter=isAnimating) BOOL animating;
- (void)startAnimating;
- (void)stopAnimating;
@end
