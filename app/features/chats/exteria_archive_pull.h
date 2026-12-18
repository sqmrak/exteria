#import <UIKit/UIKit.h>
#include "exteria_scroll.h"

@interface ExteriaArchivePull : UIView

- (void)beginInTable:(UITableView *)table allowArchive:(BOOL)allow;
- (void)updateInTable:(UITableView *)table;
- (exteria_chat_pull)finishInTable:(UITableView *)table allowArchive:(BOOL)allow;

@end
