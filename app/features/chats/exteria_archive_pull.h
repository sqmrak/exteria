#import <UIKit/UIKit.h>
#include "exteria_scroll.h"

@interface ExteriaArchivePull : UIView

@property (nonatomic, readonly) BOOL revealed;
- (void)reset;
- (void)beginInTable:(UITableView *)table allowArchive:(BOOL)allow;
- (void)updateInTable:(UITableView *)table;
- (exteria_chat_pull)finishInTable:(UITableView *)table allowArchive:(BOOL)allow;

@end
