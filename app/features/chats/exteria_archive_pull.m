#import "exteria_archive_pull.h"
#import <QuartzCore/QuartzCore.h>

#import "exteria_platform.h"
#import "exteria_animation.h"
#import "exteria_chat_settings.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"

@interface ExteriaArchivePull () {
    UIView *_rows[2];
    UILabel *_labels[2];
    UIImageView *_icons[2];
    CGFloat _textWidth;
    BOOL _reduceMotion;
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
    for (int i = 0; i < 2; ++i) {
        _rows[i] = [[UIView alloc] init];
        [self addSubview:_rows[i]];
        _labels[i] = [[UILabel alloc] init];
        _labels[i].font = ExteriaFontSemibold(13);
        _labels[i].backgroundColor = [UIColor clearColor];
        [_rows[i] addSubview:_labels[i]];
        _icons[i] = [[UIImageView alloc] init];
        [_rows[i] addSubview:_icons[i]];
    }
    return self;
}

- (void)dealloc {
    for (int i = 0; i < 2; ++i) {
        [_labels[i] release];
        [_icons[i] release];
        [_rows[i] release];
    }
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

- (void)prepareRows {
    BOOL hidden = ExteriaArchiveHidden() && !self.revealed;
    _reduceMotion = ExteriaReduceMotionEnabled();
    _textWidth = 0;
    for (int i = 0; i < 2; ++i) {
        UIColor *ink = i ? ExteriaColorAccent() : ExteriaColorSecondary();
        _icons[i].image = ExteriaSymbolImage(ExteriaSymbolArchive, 20, ink);
        _labels[i].textColor = ink;
        NSString *key = i ? @"chats.archive.release" : @"chats.archive.pull";
        if (hidden && _state == EXTERIA_ARCHIVE_HIDDEN) key = @"chats.archive.twice";
        else if (hidden && i) key = @"chats.archive.reveal";
        _labels[i].text = NSLocalizedString(key, nil);
        [_labels[i] sizeToFit];
        _textWidth = MAX(_textWidth, _labels[i].bounds.size.width);
    }
}

- (void)updateInTable:(UITableView *)table {
    // keep following the table during its return without rearming the gesture
    if (!_tracking && self.hidden) return;
    CGFloat pull = -(table.contentOffset.y + table.contentInset.top);
    CGFloat progress = exteria_archive_progress(pull);
    if (!_allowArchive || _start > 1 || progress <= 0) {
        self.hidden = YES;
        return;
    }
    BOOL entering = self.hidden;
    if (entering) [self prepareRows];
    BOOL ready = _tracking ? progress >= 1 : _ready;
    CGFloat width = table.bounds.size.width;
    CGFloat text = MIN(_textWidth, MAX(0, width - 48));
    CGFloat x = floor((width - text - 28) / 2);
    self.frame = CGRectMake(0, -pull, width, pull);
    self.alpha = MIN(1, progress * 1.6);
    CGFloat scale = _reduceMotion ? 1 : 0.62 + 0.38 * progress;
    for (int i = 0; i < 2; ++i) {
        UIView *row = _rows[i];
        ExteriaPlaceView(row, CGRectMake(x, (pull - 20) / 2, text + 28, 20));
        _icons[i].bounds = CGRectMake(0, 0, 20, 20);
        _icons[i].center = CGPointMake(10, 10);
        _icons[i].transform = CGAffineTransformMakeScale(scale, scale);
        _labels[i].frame = CGRectMake(28, 0, text, 20);
        if (!entering && ready == _ready) continue;
        BOOL visible = i == ready;
        CGFloat offset = visible || _reduceMotion ? 0 : (i ? 10 : -10);
        CGAffineTransform target = CGAffineTransformMakeTranslation(0, offset);
        if (entering || _reduceMotion) {
            [row.layer removeAllAnimations];
            row.transform = target;
            row.alpha = visible ? 1 : 0;
        } else {
            ExteriaAnimateView(row, target, visible ? 1 : 0, ExteriaPopupCurve(visible), nil);
        }
    }
    _ready = ready;
    self.hidden = NO;
}

- (exteria_chat_pull)finishInTable:(UITableView *)table allowArchive:(BOOL)allow {
    if (!_tracking) return EXTERIA_PULL_NONE;
    _tracking = NO;
    [self updateInTable:table];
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
