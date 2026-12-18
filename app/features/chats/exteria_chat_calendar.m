#import "exteria_chat_calendar.h"

#import <QuartzCore/QuartzCore.h>
#import "exteria_alert.h"
#import "exteria_language.h"
#import "exteria_platform.h"
#import "exteria_session_calendar.h"
#import "exteria_theme.h"
#import "exteria_time.h"
#import "exteria_weak_reference.h"

@interface ExteriaCalendarMonth : UITableViewCell {
@public
    UILabel *title;
    UILabel *week[7];
    UIButton *days[31];
    UIImageView *pictures[31];
    NSMutableDictionary *files;
    NSInteger month, first, count;
    BOOL requested;
}
@end

@implementation ExteriaCalendarMonth

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    self = [super initWithStyle:style reuseIdentifier:identifier];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    files = [[NSMutableDictionary alloc] init];
    for (NSInteger i = 0; i < 8; ++i) {
        UILabel *label = [[[UILabel alloc] init] autorelease];
        label.backgroundColor = [UIColor clearColor];
        label.textColor = i ? ExteriaColorSecondary() : ExteriaColorTitle();
        label.font = i ? ExteriaFontRegular(12) : ExteriaFontBold(17);
        label.textAlignment = ExteriaTextAlignmentCenter;
        [self.contentView addSubview:label];
        if (i) week[i - 1] = label;
        else title = label;
    }
    for (NSInteger i = 0; i < 31; ++i) {
        UIButton *button = ExteriaButton();
        button.titleLabel.font = ExteriaFontSemibold(15);
        button.clipsToBounds = YES;
        [button setTitle:[NSString stringWithFormat:@"%ld", (long)i + 1] forState:UIControlStateNormal];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateSelected];
        UIImageView *picture = [[[UIImageView alloc] init] autorelease];
        picture.contentMode = UIViewContentModeScaleAspectFill;
        picture.alpha = 0.65;
        [button insertSubview:picture atIndex:0];
        pictures[i] = picture;
        [self.contentView addSubview:button];
        days[i] = button;
    }
    return self;
}

- (void)dealloc {
    [files release];
    [super dealloc];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    CGFloat step = floor(MIN(448, width - 12) / 7);
    CGFloat left = floor((width - step * 7) / 2);
    CGFloat side = MAX(0, step - 5);
    title.frame = CGRectMake(0, 4, width, 34);
    for (NSInteger i = 0; i < 7; ++i) week[i].frame = CGRectMake(left + i * step, 38, step, 24);
    for (NSInteger i = 0; i < count; ++i) {
        NSInteger slot = first + i;
        days[i].frame = CGRectMake(left + slot % 7 * step + 2, 64 + slot / 7 * step, side, side);
        days[i].layer.cornerRadius = side / 2;
        pictures[i].frame = days[i].bounds;
    }
}

@end

@interface ExteriaChatCalendar () <UITableViewDataSource, UITableViewDelegate> {
    UITableView *_table;
    NSCalendar *_calendar;
    NSDateFormatter *_formatter;
    NSDateFormatter *_dayFormatter;
    NSDate *_origin;
    NSInteger _months, _initial, _initialDay;
    NSUInteger _pendingPictures;
    ExteriaDialog *_dialog;
    ExteriaWeakReference *_weak;
    void (^_selected)(int32_t);
    BOOL _positioned, _loading, _choosing, _schedulingPictures;
}
@end

@implementation ExteriaChatCalendar

- (void)openDialog:(ExteriaDialog *)dialog date:(int32_t)date selected:(void (^)(int32_t))selected {
    _dialog = [dialog retain];
    _selected = [selected copy];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.screenTitle = NSLocalizedString(@"chat.calendar", nil);
    _calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
    _calendar.timeZone = ExteriaDisplayCalendar().timeZone;
    _formatter = [[NSDateFormatter alloc] init];
    _formatter.locale = ExteriaFormattingLocale();
    _formatter.calendar = _calendar;
    _formatter.timeZone = _calendar.timeZone;
    _formatter.dateFormat = @"LLLL yyyy";
    _dayFormatter = [_formatter copy];
    _dayFormatter.dateFormat = @"d MMMM yyyy";
    NSDateComponents *base = [[[NSDateComponents alloc] init] autorelease];
    base.year = 2013;
    base.month = 8;
    base.day = 1;
    _origin = [[_calendar dateFromComponents:base] retain];
    _months = [_calendar components:NSMonthCalendarUnit fromDate:_origin toDate:[NSDate date] options:0].month + 1;
    NSDate *selectedDate = [NSDate dateWithTimeIntervalSince1970:date];
    _initial = [_calendar components:NSMonthCalendarUnit fromDate:_origin toDate:selectedDate options:0].month;
    _initialDay = [_calendar components:NSDayCalendarUnit fromDate:selectedDate].day;
    _initial = MAX(0, MIN(_months - 1, _initial));
}

- (void)dealloc {
    [_weak clear];
    [_weak release];
    _table.delegate = nil;
    _table.dataSource = nil;
    [_table release];
    [_calendar release];
    [_dayFormatter release];
    [_formatter release];
    [_origin release];
    [_dialog release];
    [_selected release];
    [super dealloc];
}

- (NSDate *)monthAt:(NSInteger)row {
    NSDateComponents *offset = [[[NSDateComponents alloc] init] autorelease];
    offset.month = row;
    return [_calendar dateByAddingComponents:offset toDate:_origin options:0];
}

- (void)buildBodyInView:(UIView *)root {
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    ExteriaScrollViewOwnsInsets(_table);
    ExteriaTableUsesExactHeights(_table);
    _table.backgroundColor = ExteriaColorScreen();
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.allowsSelection = NO;
    _table.delegate = self;
    _table.dataSource = self;
    [root addSubview:_table];
}

- (void)layoutBody:(CGRect)body {
    if (body.size.width < 100 || body.size.height <= 0 || !_months) return;
    BOOL changed = _table.bounds.size.width != body.size.width;
    NSIndexPath *top = [_table indexPathForRowAtPoint:_table.contentOffset];
    _table.frame = body;
    if (changed) [_table reloadData];
    if (!_positioned || changed) {
        NSIndexPath *path = _positioned && top ? top : [NSIndexPath indexPathForRow:_initial inSection:0];
        [_table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionTop animated:NO];
        _positioned = YES;
        [self loadVisibleMonths];
    }
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _months;
}

- (NSInteger)firstColumn:(NSDate *)date {
    return ([_calendar components:NSWeekdayCalendarUnit fromDate:date].weekday + 5) % 7;
}

- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    NSDate *date = [self monthAt:path.row];
    NSInteger count = [_calendar rangeOfUnit:NSDayCalendarUnit inUnit:NSMonthCalendarUnit forDate:date].length;
    return 74 + (([self firstColumn:date] + count + 6) / 7) * floor(MIN(448, MAX(7, table.bounds.size.width - 12)) / 7);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    ExteriaCalendarMonth *cell = [table dequeueReusableCellWithIdentifier:@"month"];
    if (!cell) {
        cell = [[[ExteriaCalendarMonth alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"month"] autorelease];
        for (NSInteger i = 0; i < 31; ++i) [cell->days[i] addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
    }
    NSDate *date = [self monthAt:path.row];
    cell->month = path.row;
    cell->requested = NO;
    [cell->files removeAllObjects];
    cell->first = [self firstColumn:date];
    cell->count = [_calendar rangeOfUnit:NSDayCalendarUnit inUnit:NSMonthCalendarUnit forDate:date].length;
    cell->title.text = [[_formatter stringFromDate:date] capitalizedString];
    NSArray *symbols = _formatter.veryShortStandaloneWeekdaySymbols;
    for (NSInteger i = 0; i < 7; ++i) cell->week[i].text = [symbols objectAtIndex:(i + 1) % 7];
    NSDateComponents *offset = [[[NSDateComponents alloc] init] autorelease];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    for (NSInteger i = 0; i < 31; ++i) {
        UIButton *button = cell->days[i];
        button.hidden = i >= cell->count;
        if (button.hidden) continue;
        offset.day = i;
        NSDate *day = [_calendar dateByAddingComponents:offset toDate:date options:0];
        button.tag = (NSInteger)day.timeIntervalSince1970;
        button.enabled = button.tag <= now;
        button.selected = NO;
        cell->pictures[i].image = nil;
        BOOL selected = path.row == _initial && i + 1 == _initialDay;
        button.layer.borderWidth = selected ? 2 : 0;
        button.layer.borderColor = ExteriaColorAccent().CGColor;
        [button setTitleColor:button.enabled ? ExteriaColorTitle() : ExteriaColorSecondary() forState:UIControlStateNormal];
        button.backgroundColor = selected ? ExteriaColorCard() : [UIColor clearColor];
        button.accessibilityLabel = [_dayFormatter stringFromDate:day];
    }
    [cell setNeedsLayout];
    return cell;
}

- (void)loadVisiblePictures {
    if (_schedulingPictures || _table.dragging || _table.decelerating || !_table.window) return;
    /* a memory hit calls back before loadImageForFile returns */
    _schedulingPictures = YES;
    ExteriaWeakReference *weak = _weak;
    for (ExteriaCalendarMonth *cell in _table.visibleCells) {
        while (cell->files.count && _pendingPictures < 3) {
            NSNumber *key = [cell->files.allKeys lastObject];
            ExteriaRemoteFile *file = [[[cell->files objectForKey:key] retain] autorelease];
            [cell->files removeObjectForKey:key];
            NSInteger row = cell->month, index = key.integerValue;
            ++_pendingPictures;
            [_media loadImageForFile:file maxSide:120 completion:^(UIImage *image) {
                ExteriaChatCalendar *page = weak.target;
                if (!page) return;
                --page->_pendingPictures;
                ExteriaCalendarMonth *shown = (id)[page->_table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
                if (image && shown) {
                    shown->pictures[index].image = image;
                    shown->days[index].backgroundColor = [UIColor blackColor];
                    shown->days[index].selected = YES;
                }
                [page loadVisiblePictures];
            }];
        }
    }
    _schedulingPictures = NO;
}

- (void)showMessages:(NSArray *)messages row:(NSInteger)row {
    ExteriaCalendarMonth *cell = (id)[_table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
    if (!cell) return;
    [_media noteMessages:messages ofDialog:_dialog];
    for (ExteriaMessage *message in messages) {
        NSInteger index = [_calendar components:NSDayCalendarUnit fromDate:[NSDate dateWithTimeIntervalSince1970:message.date]].day - 1;
        ExteriaRemoteFile *file = message.media.previewFile;
        if (!file && message.media.kind == EXTERIA_PREVIEW_PHOTO) file = message.media.file;
        if (!file || index < 0 || index >= cell->count) continue;
        [cell->files setObject:file forKey:[NSNumber numberWithInteger:index]];
    }
}

- (void)loadVisibleMonths {
    if (!_positioned || !_table.window || _table.dragging || _table.decelerating) return;
    [self loadVisiblePictures];
    if (_loading) return;
    for (ExteriaCalendarMonth *cell in _table.visibleCells) {
        if (cell->requested) continue;
        cell->requested = YES;
        _loading = YES;
        NSInteger row = cell->month;
        int32_t start = (int32_t)[self monthAt:row].timeIntervalSince1970;
        int32_t end = (int32_t)[self monthAt:row + 1].timeIntervalSince1970;
        ExteriaWeakReference *weak = _weak;
        [_session calendarOfDialog:_dialog from:start until:end completion:^(NSArray *messages, NSString *error) {
            ExteriaChatCalendar *page = weak.target;
            if (!page) return;
            page->_loading = NO;
            if (error) NSLog(@"exteria: calendar pictures did not load: %@", error);
            [page showMessages:messages row:row];
            [page loadVisibleMonths];
        }];
        break;
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self loadVisibleMonths];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView { [self loadVisibleMonths]; }
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) [self loadVisibleMonths];
}

- (void)choose:(UIButton *)button {
    if (_choosing) return;
    _choosing = YES;
    self.screenTitle = NSLocalizedString(@"profile.loading", nil);
    ExteriaWeakReference *weak = _weak;
    [_session messageOfDialog:_dialog atDay:(int32_t)button.tag completion:^(int32_t mid, NSString *error) {
        ExteriaChatCalendar *page = weak.target;
        if (!page) return;
        page->_choosing = NO;
        page.screenTitle = NSLocalizedString(@"chat.calendar", nil);
        if (page.navigationController.topViewController != page) return;
        if (error || !mid) {
            if (error) NSLog(@"exteria: calendar day did not load: %@", error);
            ExteriaShowNotice(nil, NSLocalizedString(@"chat.reply.unavailable", nil));
            return;
        }
        page->_selected(mid);
        [page goBack];
    }];
}

@end
