#import <UIKit/UIKit.h>

#define EXTERIA_TELEGRAM_BUBBLE_TAIL 6.0

void ExteriaDrawTelegramBubble(CGContextRef context, CGRect rect, BOOL outgoing,
                               BOOL joinsPrevious, BOOL joinsNext, CGFloat tail);
