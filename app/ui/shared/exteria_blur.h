#import <UIKit/UIKit.h>

/* nil before ios 8, where the system blur classes are absent */
UIView *ExteriaSystemBlur(BOOL dark);

/* before ios 8 Apple menus use dimming alone, other themes keep a static blurred snapshot */
UIView *ExteriaBlurBackdrop(UIView *host, CGRect bounds);

/* the image blurred by a box filter of radius r run passes times; the image itself when the memory for the work is not there */
UIImage *ExteriaBoxBlurredImage(UIImage *image, int r, int passes);
