#import "exteria_chat_peek.h"
#import "exteria_dialog_cell.h"
#import "exteria_apple_surface.h"
#import "exteria_blur.h"
#import "exteria_wallpaper.h"
#import <QuartzCore/QuartzCore.h>
#import "exteria_animation.h"
#import "exteria_avatar_view.h"
#import "exteria_developers.h"
#import "exteria_emoji_label.h"
#import "exteria_name_badge.h"
#import "exteria_ayu.h"
#import "exteria_platform.h"
#import "exteria_plugins.h"
#import "exteria_chat_item.h"
#import "exteria_message_cell.h"
#import "exteria_platform.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"
#import "exteria_weak_reference.h"

#define PEEK_COUNT 12
/* each pull to the top of the list brings one page of older messages, up to a bounded total so a long chat cannot fill the memory of an old device */
#define PEEK_PAGE 30
#define PEEK_TOTAL_MAX 300
/* pages made only of hidden messages add no rows, so the pages asked for are counted too */
#define PEEK_PAGES_MAX 30
#define PEEK_ACTION_HEIGHT 42.0

@interface ExteriaChatPeek : UIView <UITableViewDataSource, UITableViewDelegate> {
    ExteriaDialog *_dialog;
    ExteriaSession *_session;
    ExteriaAvatarCache *_avatars;
    ExteriaMediaCache *_media;
    ExteriaWeakReference *_weak;
    UIView *_dim;
    UIView *_card;
    UIView *_header;
    ExteriaAvatarView *_avatar;
    ExteriaEmojiLabel *_title;
    UILabel *_status;
    UITableView *_table;
    UIScrollView *_menu;
    BOOL _apple;
    CGPoint _source;
    NSArray *_items;
    NSMutableDictionary *_people;
    int32_t _oldestId;
    BOOL _loadingOlder;
    NSUInteger _pages;
    BOOL _reachedStart;
    NSArray *_buttons;
    BOOL _networkFinished;
    CGFloat _layoutWidth;
    BOOL _closing;
    void (^_handler)(ExteriaChatPeekAction);
}
- (id)initWithDialog:(ExteriaDialog *)dialog session:(ExteriaSession *)session avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media
           canSelect:(BOOL)canSelect handler:(void (^)(ExteriaChatPeekAction))handler;
- (void)showInView:(UIView *)host source:(CGRect)source;
@end

@implementation ExteriaChatPeek
- (id)initWithDialog:(ExteriaDialog *)dialog session:(ExteriaSession *)session avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media
           canSelect:(BOOL)canSelect handler:(void (^)(ExteriaChatPeekAction))handler {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _apple = ExteriaThemeIsApple();
    _dialog = [dialog retain]; _session = [session retain]; _avatars = [avatars retain]; _media = [media retain];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    _handler = [handler copy];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _dim = [[UIView alloc] init];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    _dim.alpha = 0;
    [_dim addGestureRecognizer:[[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)] autorelease]];
    [self addSubview:_dim];
    _card = [[UIView alloc] init];
    _card.backgroundColor = ExteriaColorScreen();
    _card.layer.cornerRadius = 18;
    _card.layer.masksToBounds = YES;
    [_card addGestureRecognizer:[[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(open)] autorelease]];
    [self addSubview:_card];
    _header = [[UIView alloc] init];
    _header.backgroundColor = ExteriaColorCard();
    if (_apple) {
        _card.layer.cornerRadius = 24;
        ExteriaDimmedWallpaperView *wallpaper = [[[ExteriaDimmedWallpaperView alloc] init] autorelease];
        wallpaper.frame = _card.bounds;
        wallpaper.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        ExteriaApplyChatWallpaperForChat(wallpaper, ExteriaThemeIsDark(), dialog.peerKind, dialog.peerId);
        [_card addSubview:wallpaper];
        ExteriaAppleSurfaceWithAlpha(_header, 20, ExteriaThemeIsDark() ? 0.64 : 0.74);
    }
    [_card addSubview:_header];
    _avatar = [[ExteriaAvatarView alloc] init];
    _avatar.circular = YES; _avatar.initials = dialog.initials; _avatar.seed = dialog.avatarSeed;
    [_avatar setPhoto:dialog.photo cache:avatars];
    [(_apple ? _card : _header) addSubview:_avatar];
    /* the name is drawn as in the chat header: emoji as pictures, the marks and the status after it */
    _title = [[ExteriaEmojiLabel alloc] init];
    _title.backgroundColor = [UIColor clearColor]; _title.textColor = ExteriaColorTitle();
    _title.font = ExteriaFontSemibold(16); _title.dropsUndrawable = YES;
    NSArray *titleBadges = nil;
    _title.text = ExteriaNameWithBadges(dialog.title, ExteriaDialogBadgeDocument(dialog), ExteriaDialogIsDeveloper(dialog), &titleBadges);
    _title.entities = titleBadges;
    if (_apple) _title.textAlignment = ExteriaTextAlignmentCenter;
    [_header addSubview:_title];
    _status = [[UILabel alloc] init];
    _status.backgroundColor = [UIColor clearColor]; _status.textColor = ExteriaColorSecondary();
    _status.textAlignment = ExteriaTextAlignmentCenter; _status.numberOfLines = 0; _status.font = ExteriaFontRegular(14);
    _status.text = NSLocalizedString(@"peek.loading", nil);
    [_card addSubview:_status];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    ExteriaScrollViewOwnsInsets(_table);
    ExteriaTableUsesExactHeights(_table);
    _table.backgroundColor = [UIColor clearColor]; _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self; _table.delegate = self;
    /* the table scrolls the loaded messages; a tap on it reaches the tap on the card behind it, which opens the chat, as the messages have no delegate here to act on their own */
    if (_apple) {
        [_card insertSubview:_table belowSubview:_header];
        _table.contentInset = UIEdgeInsetsMake(56, 0, 0, 0);
        _table.scrollIndicatorInsets = _table.contentInset;
    } else {
        [_card addSubview:_table];
    }
    _menu = [[UIScrollView alloc] init];
    ExteriaScrollViewOwnsInsets(_menu);
    _menu.delaysContentTouches = NO;
    _menu.backgroundColor = ExteriaColorCard(); _menu.layer.cornerRadius = 14; _menu.clipsToBounds = YES;
    if (_apple) ExteriaAppleSurface(_menu, 18);
    [self addSubview:_menu];
    NSArray *titles = [NSArray arrayWithObjects:NSLocalizedString(dialog.pinned ? @"chats.unpin" : @"chats.pin", nil),
        NSLocalizedString(dialog.muted ? @"chats.unmute" : @"chats.mute", nil),
        NSLocalizedString(dialog.folderId ? @"chats.unarchive.action" : @"chats.archive.action", nil), NSLocalizedString(@"peek.select", nil),
        NSLocalizedString(@"chats.swipe.read", nil), nil];
    ExteriaSymbol symbols[] = {ExteriaSymbolPin, dialog.muted ? ExteriaSymbolBell : ExteriaSymbolBellMuted, ExteriaSymbolArchive, ExteriaSymbolCheck, ExteriaSymbolCheckDouble};
    /* the read button sits above archive and shows only for a chat that has something to mark; the tag of a button is its action */
    NSMutableArray *rows = [NSMutableArray arrayWithObjects:[NSNumber numberWithInt:0], [NSNumber numberWithInt:1], nil];
    if (dialog.unread) [rows addObject:[NSNumber numberWithInt:4]];
    [rows addObject:[NSNumber numberWithInt:2]];
    if (canSelect) [rows addObject:[NSNumber numberWithInt:3]];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSNumber *row in rows) {
        NSUInteger i = (NSUInteger)row.intValue;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(0, 0, 230, PEEK_ACTION_HEIGHT);
        button.tag = i == 4 ? ExteriaChatPeekMarkRead : (NSInteger)i + 1;
        button.accessibilityLabel = [titles objectAtIndex:i];
        [button addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        UIImageView *icon = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(symbols[i], 20, ExteriaColorAccent())] autorelease];
        icon.frame = CGRectMake(14, 11, 20, 20); icon.userInteractionEnabled = NO;
        [button addSubview:icon];
        UILabel *label = [[[UILabel alloc] initWithFrame:CGRectMake(46, 0, 150, PEEK_ACTION_HEIGHT)] autorelease];
        label.backgroundColor = [UIColor clearColor]; label.textColor = ExteriaColorTitle(); label.font = ExteriaFontMedium(15);
        label.text = [titles objectAtIndex:i]; label.autoresizingMask = UIViewAutoresizingFlexibleWidth; label.userInteractionEnabled = NO;
        if (_apple) {
            icon.frame = CGRectMake(194, 11, 20, 20);
            icon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
            label.frame = CGRectMake(16, 0, 170, PEEK_ACTION_HEIGHT);
            label.font = ExteriaFontRegular(17);
            if (buttons.count) {
                UIView *line = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 230, 1.0 / ExteriaScreenScale())] autorelease];
                line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                line.backgroundColor = ExteriaColorHairline();
                line.userInteractionEnabled = NO;
                [button addSubview:line];
            }
        }
        [button addSubview:label];
        [_menu addSubview:button]; [buttons addObject:button];
    }
    _buttons = [buttons copy];
    return self;
}
- (void)dealloc {
    [_weak clear]; [_weak release]; _table.delegate = nil; _table.dataSource = nil;
    [_dialog release]; [_session release]; [_avatars release]; [_media release]; [_handler release];
    [_dim release]; [_card release]; [_header release]; [_avatar release]; [_title release]; [_status release]; [_table release]; [_menu release];
    [_items release]; [_people release]; [_buttons release]; [super dealloc];
}
- (void)showInView:(UIView *)host source:(CGRect)source {
    self.frame = host.bounds;
    _source = CGPointMake(CGRectGetMidX(source), CGRectGetMidY(source));
    if (_apple) {
        UIView *blur = ExteriaBlurBackdrop(host, self.bounds);
        if (blur) {
            blur.userInteractionEnabled = NO;
            blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _dim.frame = self.bounds;
            _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.12];
            [_dim addSubview:blur];
        }
    }
    [host addSubview:self]; [self layoutIfNeeded];
    CGFloat scale = 0.35;
    CGPoint center = _card.center;
    CGAffineTransform start = CGAffineTransformMake(scale, 0, 0, scale, CGRectGetMidX(source) - center.x, CGRectGetMidY(source) - center.y);
    if (ExteriaReduceMotionEnabled()) start = CGAffineTransformIdentity;
    _card.transform = start; _card.alpha = 0;
    _menu.transform = _apple ? CGAffineTransformMake(0.1, 0, 0, 0.1, _source.x - _menu.center.x, _source.y - _menu.center.y)
                             : CGAffineTransformMakeTranslation(0, 12);
    _menu.alpha = 0;
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : (_apple ? 0.3 : 0.2) animations:^{ _dim.alpha = 1; }];
    ExteriaAnimateView(_card, CGAffineTransformIdentity, 1, _apple ? EXTERIA_MOTION_APPLE_PEEK : EXTERIA_MOTION_SPRING, nil);
    ExteriaAnimateViewAfter(_menu, CGAffineTransformIdentity, 1, _apple ? EXTERIA_MOTION_APPLE_PEEK : EXTERIA_MOTION_ENTER, _apple ? 0 : 0.06, nil);
    ExteriaWeakReference *weak = _weak;
    if (_dialog.emojiStatus) {
        ExteriaLoadBadgePictures([NSArray arrayWithObject:[NSNumber numberWithLongLong:_dialog.emojiStatus]], _session, _media, ^{
            ExteriaChatPeek *peek = weak.target;
            if (peek) [peek->_title setNeedsDisplay];
        });
    }
    if (_dialog.forum) {
        [_session loadTopicsOfDialog:_dialog completion:^(NSArray *topics, NSString *error) {
            ExteriaChatPeek *peek = weak.target;
            if (!peek) return;
            if (!topics) NSLog(@"exteria: topic preview failed: %@", error);
            peek->_items = [topics copy];
            peek->_status.text = topics.count ? @"" : NSLocalizedString(topics ? @"topics.empty" : @"peek.error", nil);
            [peek->_table reloadData];
            [peek->_table setContentOffset:CGPointMake(0, -peek->_table.contentInset.top) animated:NO];
        }];
        return;
    }
    [_session loadCachedHistoryOfDialog:_dialog completion:^(NSArray *messages, NSDictionary *people, NSString *error) {
        (void)error;
        ExteriaChatPeek *peek = weak.target;
        if (peek && !peek->_networkFinished && messages.count) [peek showMessages:messages people:people];
    }];
    [_session loadHistoryOfDialog:_dialog beforeId:0 limit:PEEK_COUNT completion:^(NSArray *messages, NSDictionary *people, NSString *error) {
        ExteriaChatPeek *peek = weak.target;
        if (!peek) return;
        if (messages) {
            [peek showMessages:messages people:people];
            peek->_networkFinished = YES;
        } else {
            NSLog(@"exteria: chat preview failed: %@", error);
            if (!peek->_items.count) peek->_status.text = NSLocalizedString(@"peek.error", nil);
        }
    }];
}
static NSArray *ExteriaPeekOrdered(NSArray *messages) {
    return [messages sortedArrayUsingComparator:^NSComparisonResult(ExteriaMessage *a, ExteriaMessage *b) {
        return a.messageId < b.messageId ? NSOrderedAscending : (a.messageId > b.messageId ? NSOrderedDescending : NSOrderedSame);
    }];
}
- (NSArray *)itemsForMessages:(NSArray *)ordered people:(NSDictionary *)people {
    NSMutableArray *items = [NSMutableArray array];
    for (ExteriaMessage *message in ordered) {
        if (!message.outgoing && (ExteriaAyuHidesText(message.text) || ExteriaPluginsHidesMessage(message, _dialog.peerId))) continue;
        ExteriaChatItem *item = [ExteriaChatItem itemForMessage:message group:_dialog.kind == EXTERIA_DIALOG_GROUP people:people];
        if (item) [items addObject:item];
    }
    return items;
}
- (void)showMessages:(NSArray *)messages people:(NSDictionary *)people {
    NSArray *visible = _table.indexPathsForVisibleRows;
    NSIndexPath *first = visible.count ? [visible objectAtIndex:0] : nil;
    BOOL reading = first && (_table.dragging || _table.decelerating || _table.contentOffset.y + _table.bounds.size.height < _table.contentSize.height - 2);
    int32_t anchor = reading ? ((ExteriaChatItem *)[_items objectAtIndex:first.row]).message.messageId : 0;
    CGFloat delta = reading ? _table.contentOffset.y - [_table rectForRowAtIndexPath:first].origin.y : 0;
    NSArray *ordered = ExteriaPeekOrdered(messages);
    NSUInteger start = ordered.count > PEEK_COUNT ? ordered.count - PEEK_COUNT : 0;
    NSArray *shown = [ordered subarrayWithRange:NSMakeRange(start, ordered.count - start)];
    /* keep the cached rows above the first network page while the reader is on one of them */
    int32_t oldest = shown.count ? [(ExteriaMessage *)[shown objectAtIndex:0] messageId] : 0;
    NSMutableArray *prefix = nil;
    if (anchor && anchor < oldest) {
        prefix = [NSMutableArray array];
        for (ExteriaChatItem *item in _items) {
            if (item.message.messageId >= oldest) break;
            [prefix addObject:item];
        }
    }
    [_people release]; _people = people ? [people mutableCopy] : [[NSMutableDictionary alloc] init];
    if (!prefix.count) _oldestId = oldest;
    _reachedStart = NO;
    _pages = 0;
    NSArray *next = [self itemsForMessages:shown people:_people];
    if (prefix.count) next = [prefix arrayByAddingObjectsFromArray:next];
    NSUInteger row = 0;
    if (anchor) {
        for (ExteriaChatItem *item in next) {
            if (item.message.messageId >= anchor) break;
            ++row;
        }
    }
    _layoutWidth = _table.bounds.size.width;
    [_items release]; _items = [next copy];
    BOOL animations = [UIView areAnimationsEnabled];
    [UIView setAnimationsEnabled:NO];
    _status.text = _items.count ? @"" : NSLocalizedString(@"peek.empty", nil);
    [_table reloadData]; [_table layoutIfNeeded];
    CGFloat end = MAX(-_table.contentInset.top, _table.contentSize.height - _table.bounds.size.height);
    if (anchor && row < next.count) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:0];
        end = MIN(end, [_table rectForRowAtIndexPath:path].origin.y + delta);
    }
    [_table setContentOffset:CGPointMake(0, end) animated:NO];
    [UIView setAnimationsEnabled:animations];
}
/* the page that came before what is on the list goes above it, and the list keeps showing the same messages where they were */
- (void)loadOlder {
    if (_loadingOlder || _reachedStart || !_networkFinished || _oldestId <= 0 || _items.count >= PEEK_TOTAL_MAX || _pages >= PEEK_PAGES_MAX) return;
    _loadingOlder = YES;
    ++_pages;
    ExteriaWeakReference *weak = _weak;
    [_session loadHistoryOfDialog:_dialog beforeId:_oldestId limit:PEEK_PAGE completion:^(NSArray *messages, NSDictionary *people, NSString *error) {
        ExteriaChatPeek *peek = weak.target;
        if (!peek) return;
        if (!messages) {
            peek->_loadingOlder = NO;
            NSLog(@"exteria: older messages of the chat preview failed: %@", error);
            return;
        }
        [peek prependMessages:messages people:people];
        peek->_loadingOlder = NO;
    }];
}
- (void)prependMessages:(NSArray *)messages people:(NSDictionary *)people {
    NSMutableArray *older = [NSMutableArray array];
    for (ExteriaMessage *message in ExteriaPeekOrdered(messages)) if (message.messageId < _oldestId) [older addObject:message];
    if (!older.count) {
        _reachedStart = YES;
        return;
    }
    if (people) [_people addEntriesFromDictionary:people];
    _oldestId = [(ExteriaMessage *)[older objectAtIndex:0] messageId];
    NSMutableArray *items = [NSMutableArray arrayWithArray:[self itemsForMessages:older people:_people]];
    [items addObjectsFromArray:_items];
    CGFloat height = _table.contentSize.height, offset = _table.contentOffset.y;
    [_items release]; _items = [items copy];
    [_table reloadData]; [_table layoutIfNeeded];
    [_table setContentOffset:CGPointMake(0, offset + _table.contentSize.height - height) animated:NO];
}
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (scroll == _table && (scroll.dragging || scroll.decelerating) && scroll.contentOffset.y + scroll.contentInset.top < 120) [self loadOlder];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _dim.frame = self.bounds;
    UIEdgeInsets insets = ExteriaSafeInsets(self);
    CGFloat width = MAX(100, MIN(ExteriaIsPad() ? 520 : 350, self.bounds.size.width - insets.left - insets.right - 32));
    CGFloat available = MAX(100, self.bounds.size.height - insets.top - insets.bottom - 32);
    CGFloat actions = _buttons.count * PEEK_ACTION_HEIGHT;
    CGFloat menuHeight = _apple ? MIN(actions, MAX(PEEK_ACTION_HEIGHT, available - 144)) : actions;
    CGFloat cardHeight = MAX(100, MIN(ExteriaIsPad() ? 620 : 440, available - menuHeight - 12));
    CGFloat top = insets.top + MAX(0, floor((available - cardHeight - menuHeight - 12) / 2)) + 16;
    ExteriaPlaceView(_card, CGRectMake(floor((self.bounds.size.width - width) / 2), top, width, cardHeight));
    _header.frame = CGRectMake(0, 0, width, 56); _avatar.frame = CGRectMake(12, 9, 38, 38);
    _title.frame = CGRectMake(60, 0, width - 72, 56);
    if (_apple) {
        _header.frame = CGRectMake(8, 8, width - 62, 40);
        _avatar.frame = CGRectMake(width - 46, 9, 38, 38);
        _title.frame = CGRectInset(_header.bounds, 10, 0);
    }
    CGFloat tableTop = _apple ? 0 : 56;
    _table.frame = CGRectMake(0, tableTop, width, MAX(0, cardHeight - tableTop));
    if (!_dialog.forum && _items.count && _layoutWidth != width) {
        _layoutWidth = width;
        [_table reloadData];
        [_table layoutIfNeeded];
        [_table setContentOffset:CGPointMake(0, MAX(-_table.contentInset.top, _table.contentSize.height - _table.bounds.size.height)) animated:NO];
    }
    _status.frame = CGRectMake(16, 56, width - 32, MAX(0, cardHeight - 56));
    /* the card is scaled while it opens and closes, so its frame is not where it rests; the place is worked out from the numbers above */
    CGRect cardFrame = CGRectMake(floor((self.bounds.size.width - width) / 2), top, width, cardHeight);
    ExteriaPlaceView(_menu, CGRectMake(CGRectGetMaxX(cardFrame) - MIN(width, 230), CGRectGetMaxY(cardFrame) + 12, MIN(width, 230), menuHeight));
    _menu.contentSize = CGSizeMake(_menu.bounds.size.width, actions);
    _menu.scrollEnabled = actions > menuHeight;
    for (NSUInteger i = 0; i < _buttons.count; ++i) ((UIView *)[_buttons objectAtIndex:i]).frame = CGRectMake(0, i * PEEK_ACTION_HEIGHT, _menu.bounds.size.width, PEEK_ACTION_HEIGHT);
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { (void)table; (void)section; return (NSInteger)_items.count; }
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    if (_dialog.forum) return [ExteriaDialogCell rowHeight];
    ExteriaChatItem *item = [_items objectAtIndex:(NSUInteger)path.row]; [item layoutForWidth:table.bounds.size.width]; return item.height;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (_dialog.forum) {
        ExteriaDialogCell *topic = (ExteriaDialogCell *)[table dequeueReusableCellWithIdentifier:@"topic"];
        if (!topic) topic = [[[ExteriaDialogCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"topic"] autorelease];
        [topic configureWithDialog:[_items objectAtIndex:path.row] avatars:_avatars action:ExteriaDialogActionNone];
        return topic;
    }
    ExteriaMessageCell *cell = (ExteriaMessageCell *)[table dequeueReusableCellWithIdentifier:@"peek"];
    if (!cell) cell = [[[ExteriaMessageCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"peek"] autorelease];
    ExteriaChatItem *item = [_items objectAtIndex:(NSUInteger)path.row]; [item layoutForWidth:table.bounds.size.width];
    cell.activationDeferred = YES; [cell configureWithItem:item media:_media avatars:_avatars];
    return cell;
}
- (void)leaveWithAction:(NSInteger)action {
    if (_closing) return;
    _closing = YES; self.userInteractionEnabled = NO;
    void (^handler)(ExteriaChatPeekAction) = [_handler copy];
    /* the card clips a table of message cells with rounded corners, which is drawn off screen on every frame of the way out; a bitmap of it fades and shrinks smoothly */
    ExteriaCacheForMotion(_card);
    ExteriaCacheForMotion(_menu);
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.2 animations:^{ _dim.alpha = 0; }];
    CGAffineTransform cardEnd = CGAffineTransformMakeScale(0.94, 0.94);
    CGAffineTransform menuEnd = CGAffineTransformMakeTranslation(0, 10);
    if (_apple) {
        menuEnd = CGAffineTransformMake(0.1, 0, 0, 0.1, _source.x - _menu.center.x, _source.y - _menu.center.y);
        cardEnd = action == ExteriaChatPeekOpen ? CGAffineTransformMakeScale(1.05, 1.05) :
            CGAffineTransformMake(0.1, 0, 0, 0.1, _source.x - _card.center.x, _source.y - _card.center.y);
    }
    ExteriaAnimateView(_menu, menuEnd, 0, EXTERIA_MOTION_DISMISS, nil);
    ExteriaAnimateView(_card, cardEnd, 0, _apple ? EXTERIA_MOTION_APPLE_PEEK_EXIT : EXTERIA_MOTION_DISMISS, ^(BOOL finished) {
        (void)finished; [self removeFromSuperview]; if (handler && action >= 0) handler((ExteriaChatPeekAction)action); [handler release];
    });
}
- (void)open { [self leaveWithAction:ExteriaChatPeekOpen]; }
- (void)dismiss { [self leaveWithAction:-1]; }
- (void)picked:(UIButton *)button { [self leaveWithAction:button.tag]; }
@end

void ExteriaShowChatPeek(UIView *host, CGRect source, ExteriaDialog *dialog, ExteriaSession *session,
                         ExteriaAvatarCache *avatars, ExteriaMediaCache *media, BOOL canSelect,
                         void (^handler)(ExteriaChatPeekAction)) {
    if (!host || !dialog || !session) return;
    for (UIView *view in host.subviews) if ([view isKindOfClass:[ExteriaChatPeek class]]) return;
    ExteriaChatPeek *peek = [[[ExteriaChatPeek alloc] initWithDialog:dialog session:session avatars:avatars media:media canSelect:canSelect handler:handler] autorelease];
    [peek showInView:host source:source];
}
