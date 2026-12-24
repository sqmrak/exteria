#import "exteria_archive_pull.h"

#import "exteria_platform.h"
#import "exteria_chat_settings.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"

@interface ExteriaArchivePull () {
    UILabel *_label;
    UIImageView *_icon;
    CGFloat _start;
    BOOL _tracking;
    BOOL _allowArchive;
    BOOL _ready;
    exteria_archive_state _state;
}
@end

@implementation ExteriaArchivePull

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.hidden = YES;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    _label = [[UILabel alloc] init];
    _label.font = ExteriaFontSemibold(13);
    _label.backgroundColor = [UIColor clearColor];
    [self addSubview:_label];
    _icon = [[UIImageView alloc] init];
    [self addSubview:_icon];
    return self;
}

- (void)dealloc {
    [_label release];
    [_icon release];
    [super dealloc];
}

- (BOOL)revealed {
    return _state == EXTERIA_ARCHIVE_REVEALED;
}

- (void)reset {
    _state = EXTERIA_ARCHIVE_HIDDEN;
    _tracking = NO;
    self.hidden = YES;
}

- (void)beginInTable:(UITableView *)table allowArchive:(BOOL)allow {
    _start = table.contentOffset.y + table.contentInset.top;
    _tracking = YES;
    _allowArchive = allow;
    [self updateInTable:table];
}

- (void)updateInTable:(UITableView *)table {
    if (!_tracking) return;
    CGFloat end = table.contentOffset.y + table.contentInset.top;
    CGFloat pull = -end;
    if (!_allowArchive || _start > 1 || pull < 16) {
        self.hidden = YES;
        return;
    }
    BOOL ready = exteria_chat_pull_action(_start, end, 0, 1) == EXTERIA_PULL_ARCHIVE;
    BOOL changed = self.hidden || ready != _ready;
    self.hidden = NO;
    _ready = ready;
    CGFloat width = table.bounds.size.width;
    self.frame = CGRectMake(0, -pull, width, pull);
    if (changed) {
        UIColor *ink = ready ? ExteriaColorAccent() : ExteriaColorSecondary();
        _icon.image = ExteriaSymbolImage(ExteriaSymbolArchive, 20, ink);
        _label.textColor = ink;
        NSString *key = ready ? @"chats.archive.release" : @"chats.archive.pull";
        if (ExteriaArchiveHidden() && !self.revealed) {
            if (_state == EXTERIA_ARCHIVE_HIDDEN) key = @"chats.archive.twice";
            else if (ready) key = @"chats.archive.reveal";
        }
        _label.text = NSLocalizedString(key, nil);
        [_label sizeToFit];
    }
    CGFloat text = MIN(_label.bounds.size.width, MAX(0, width - 48));
    CGFloat x = floor((width - text - 28) / 2);
    _icon.bounds = CGRectMake(0, 0, 20, 20);
    _icon.center = CGPointMake(x + 10, floor(pull / 2));
    _label.frame = CGRectMake(x + 28, floor(pull / 2) - 10, text, 20);
    self.alpha = MIN(1, (pull - 16) / 24);
    if (changed) {
        CGFloat scale = ready ? 1 : 0.8;
        [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.16 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState animations:^{
            _icon.transform = CGAffineTransformMakeScale(scale, scale);
        } completion:nil];
    }
}

- (exteria_chat_pull)finishInTable:(UITableView *)table allowArchive:(BOOL)allow {
    if (!_tracking) return EXTERIA_PULL_NONE;
    _tracking = NO;
    self.hidden = YES;
    UIGestureRecognizerState state = table.panGestureRecognizer.state;
    BOOL cancelled = state == UIGestureRecognizerStateCancelled || state == UIGestureRecognizerStateFailed;
    exteria_chat_pull action = exteria_chat_pull_action(_start, table.contentOffset.y + table.contentInset.top, cancelled, allow && _allowArchive);
    if (cancelled || !allow || !_allowArchive || !ExteriaArchiveHidden()) return action;
    BOOL shown = self.revealed;
    CGFloat finger = [table.panGestureRecognizer translationInView:table].y;
    _state = exteria_archive_after_drag(_state, action, finger);
    if (shown != self.revealed) return EXTERIA_PULL_UPDATE_ARCHIVE;
    if (!shown && action == EXTERIA_PULL_ARCHIVE) return EXTERIA_PULL_SEARCH;
    return action;
}

@end
