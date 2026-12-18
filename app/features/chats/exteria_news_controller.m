#import "exteria_pill_tabs_view.h"
#import "exteria_news_controller.h"
#import "exteria_session_feed.h"
#import "exteria_apple_surface.h"
#import "exteria_lottie_view.h"
#import "exteria_platform.h"
#import "exteria_popup_menu.h"
#import "exteria_chat_controller.h"
#import "exteria_avatar_view.h"
#import "exteria_emoji_label.h"
#import "exteria_person.h"
#import "exteria_string_drawing.h"
#import "exteria_theme.h"
#import "exteria_time.h"
#import "exteria_weak_reference.h"
#import <QuartzCore/QuartzCore.h>

#define NEWS_PREVIEW_SIDE 640
#define NEWS_WINDOW 200
#define NEWS_AHEAD 3

static NSString *const NewsCompactKey = @"ExteriaNewsCompact";
static NSString *const NewsHideMediaKey = @"ExteriaNewsHideMedia";
static NSString *const NewsAddedFirstKey = @"ExteriaNewsAddedFirst";

static ExteriaRemoteFile *preview(ExteriaMessage *message) {
    ExteriaMedia *media = message.media;
    ExteriaRemoteFile *thumbnail = media.previewFile;
    if (thumbnail) return thumbnail;
    return media.kind == EXTERIA_PREVIEW_PHOTO ? media.file : nil;
}

static CGFloat text_height(ExteriaMessage *message, CGFloat width, BOOL image) {
    if (!message.text.length) return image ? 0 : 24;
    CGSize size = ExteriaStringSizeIn(message.text, ExteriaFontRegular(16), CGSizeMake(MAX(1, width - 48), 144));
    return MIN(154, ceil(size.height) + 10);
}

@interface ExteriaNewsCell : UITableViewCell {
    UIView *_card;
    ExteriaAvatarView *_avatar;
    ExteriaEmojiLabel *_name, *_body;
    UILabel *_date;
    UIImageView *_image;
    NSUInteger _generation;
    BOOL _compact;
}
- (void)setCompact:(BOOL)compact;
- (void)showPost:(ExteriaNewsPost *)post screen:(ExteriaNewsController *)screen mediaVisible:(BOOL)visible;
@end

@implementation ExteriaNewsCell
- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    self = [super initWithStyle:style reuseIdentifier:identifier];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _card = [[[UIView alloc] init] autorelease];
    _card.backgroundColor = ExteriaColorCard();
    _card.layer.cornerRadius = ExteriaThemeIsClassic() ? 8 : (ExteriaThemeIsApple() ? 20 : 14);
    _card.clipsToBounds = YES;
    [self.contentView addSubview:_card];
    _avatar = [[[ExteriaAvatarView alloc] init] autorelease];
    [_card addSubview:_avatar];
    _name = [[[ExteriaEmojiLabel alloc] init] autorelease];
    _name.font = ExteriaFontSemibold(16);
    _name.textColor = ExteriaColorTitle();
    [_card addSubview:_name];
    _date = [[[UILabel alloc] init] autorelease];
    _date.backgroundColor = [UIColor clearColor];
    _date.font = ExteriaFontRegular(12);
    _date.textColor = ExteriaColorSecondary();
    [_card addSubview:_date];
    _body = [[[ExteriaEmojiLabel alloc] init] autorelease];
    _body.font = ExteriaFontRegular(16);
    _body.numberOfLines = 8;
    _body.textColor = ExteriaColorTitle();
    [_card addSubview:_body];
    _image = [[[UIImageView alloc] init] autorelease];
    _image.clipsToBounds = YES;
    _image.backgroundColor = ExteriaColorField();
    _image.contentMode = UIViewContentModeScaleAspectFill;
    [_card addSubview:_image];
    return self;
}

- (void)showPost:(ExteriaNewsPost *)post screen:(ExteriaNewsController *)screen mediaVisible:(BOOL)visible {
    _name.text = post.dialog.title;
    _avatar.initials = ExteriaInitialsOfName(post.dialog.title);
    _avatar.seed = (NSUInteger)post.dialog.peerId;
    NSUInteger generation = ++_generation;
    ExteriaPhoto *photo = post.dialog.photo;
    UIImage *cached = [screen.avatars cachedImageForPhoto:photo];
    [_avatar showImage:cached ?: post.avatarThumbnail];
    if (photo && !cached) [screen.avatars loadImageForPhoto:photo completion:^(UIImage *image) {
        if (image && generation == _generation) [_avatar showImage:image];
    }];
    _date.text = ExteriaListTimeText(post.message.date);
    ExteriaRemoteFile *file = visible ? preview(post.message) : nil;
    UIImage *thumbnail = visible ? post.mediaThumbnail : nil;
    _image.hidden = !file && !thumbnail;
    _body.text = post.message.text.length ? post.message.text : (_image.hidden ? NSLocalizedString(@"news.open", nil) : @"");
    _body.entities = post.message.entities;
    cached = [screen.media cachedImageForFile:file maxSide:NEWS_PREVIEW_SIDE];
    _image.image = cached ?: thumbnail;
    if (file && !cached) [screen.media loadImageForFile:file maxSide:NEWS_PREVIEW_SIDE completion:^(UIImage *image) {
        if (image && generation == _generation) _image.image = image;
    }];
    [self setNeedsLayout];
}

- (void)setCompact:(BOOL)compact {
    _compact = compact;
    _body.numberOfLines = compact ? 2 : 8;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _card.frame = CGRectInset(self.contentView.bounds, 10, 5);
    CGFloat width = _card.bounds.size.width;
    if (_compact) {
        CGFloat end = width - (_image.hidden ? 12 : 78);
        _avatar.frame = CGRectMake(12, 10, 22, 22);
        _date.frame = CGRectMake(end - 58, 12, 58, 16);
        _name.frame = CGRectMake(40, 10, MAX(0, end - 102), 22);
        _image.frame = CGRectMake(width - 70, 10, 60, 60);
        _body.frame = CGRectMake(12, 34, MAX(0, end - 12), 40);
        return;
    }
    _avatar.frame = CGRectMake(14, 11, 38, 38);
    _name.frame = CGRectMake(62, 10, width - 76, 22);
    _date.frame = CGRectMake(62, 32, width - 76, 16);
    _image.frame = CGRectMake(0, 60, width, _image.hidden ? 0 : 190);
    CGFloat y = CGRectGetMaxY(_image.frame);
    _body.frame = CGRectMake(14, y + (_image.hidden ? 0 : 6), width - 28, MAX(0, _card.bounds.size.height - y - 8));
}
@end

@interface ExteriaNewsController () {
    ExteriaStickerLibrary *_stickers;
    ExteriaWeakReference *_weak;
    UITableView *_table;
    UISegmentedControl *_tabs;
    ExteriaPillTabsView *_feeds;
    UIButton *_footer;
    UIButton *_modeButton;
    ExteriaLottieView *_arrows;
    BOOL _compact, _hideMedia;
    NSMutableArray *_posts;
    exteria_feed_position _offset;
    NSUInteger _generation;
    BOOL _loading, _retryRefresh, _hasMore;
    NSUInteger _preparingAvatars;
}
@end

@implementation ExteriaNewsController
- (id)initWithSession:(ExteriaSession *)session avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media stickers:(ExteriaStickerLibrary *)stickers {
    self = [super initWithSession:session avatars:avatars media:media];
    if (!self) return nil;
    _stickers = [stickers retain];
    _posts = [[NSMutableArray alloc] init];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.screenTitle = NSLocalizedString(@"tab.news", nil);
    return self;
}

- (void)dealloc {
    [_weak clear];
    [_weak release];
    _table.dataSource = nil;
    _table.delegate = nil;
    [_table release];
    [_footer release];
    [_arrows release];
    [_modeButton release];
    [_tabs release];
    [_feeds release];
    [_posts release];
    [_stickers release];
    [super dealloc];
}

- (void)buildBodyInView:(UIView *)root {
    NSArray *titles = [NSArray arrayWithObjects:NSLocalizedString(@"news.forYou", nil), NSLocalizedString(@"news.added", nil), nil];
    ExteriaWeakReference *weak = _weak;
    if (ExteriaThemeIsMaterial()) {
        _feeds = [[ExteriaPillTabsView alloc] initWithTitles:titles];
        _feeds.changeHandler = ^(NSUInteger index) {
            [(ExteriaNewsController *)weak.target changeFeed];
        };
        [root addSubview:_feeds];
    } else {
        _tabs = [[UISegmentedControl alloc] initWithItems:titles];
        _tabs.tintColor = ExteriaColorAccent();
        [_tabs addTarget:self action:@selector(changeFeed) forControlEvents:UIControlEventValueChanged];
        [root addSubview:_tabs];
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    _compact = [defaults boolForKey:NewsCompactKey];
    _hideMedia = [defaults boolForKey:NewsHideMediaKey];
    _feeds.selectedIndex = _tabs.selectedSegmentIndex = [defaults boolForKey:NewsAddedFirstKey] ? 1 : 0;
    _modeButton = [ExteriaButton() retain];
    _modeButton.bounds = CGRectMake(0, 0, 44, 44);
    if (ExteriaThemeIsApple()) ExteriaAppleSurface(_modeButton, 22);
    [_modeButton addTarget:self action:@selector(toggleMode) forControlEvents:UIControlEventTouchUpInside];
    [root addSubview:_modeButton];
    [self updateArrowsAnimated:NO];
    _table = [[UITableView alloc] init];
    _table.backgroundColor = [UIColor clearColor];
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self;
    _table.delegate = self;
    [self setBottomInset:_bottomInset];
    [root addSubview:_table];
    _footer = [ExteriaButton() retain];
    _footer.frame = CGRectMake(0, 0, 280, 72);
    _footer.titleEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
    [_footer setTitleColor:ExteriaColorAccent() forState:UIControlStateNormal];
    [_footer setTitleColor:ExteriaColorSecondary() forState:UIControlStateDisabled];
    [_footer addTarget:self action:@selector(more) forControlEvents:UIControlEventTouchUpInside];
    [self setActionSymbol:ExteriaSymbolGear label:NSLocalizedString(@"news.settings", nil) handler:^{
        [(ExteriaNewsController *)weak.target showNewsSettings];
    }];
    [self changeFeed];
}

- (void)layoutBody:(CGRect)body {
    _feeds.frame = CGRectMake(body.origin.x + 12, body.origin.y + 6, MAX(0, body.size.width - 72), 40);
    _tabs.frame = CGRectMake(body.origin.x + 12, body.origin.y + 10, MAX(0, body.size.width - 72), 32);
    _modeButton.frame = CGRectMake(CGRectGetMaxX(body) - 52, body.origin.y + 4, 44, 44);
    BOOL resized = _table.bounds.size.width != body.size.width;
    _table.frame = CGRectMake(body.origin.x, body.origin.y + 52, body.size.width, MAX(0, body.size.height - 52));
    if (resized && _posts.count) [_table reloadData];
}

- (void)setBottomInset:(CGFloat)inset {
    _bottomInset = inset;
    _table.contentInset = UIEdgeInsetsMake(0, 0, inset, 0);
    _table.scrollIndicatorInsets = _table.contentInset;
}

- (void)updateArrowsAnimated:(BOOL)animated {
    [_arrows setLoaded:NO];
    [_arrows removeFromSuperview];
    [_arrows release];
    NSString *name = [NSString stringWithFormat:@"news-%@-%@", _compact ? @"collapsetoexpand" : @"expandtocollapse",
                      ExteriaThemeIsDark() ? @"night" : @"day"];
    _arrows = [[ExteriaLottieView alloc] initWithAnimationNamed:name];
    _arrows.frame = CGRectInset(_modeButton.bounds, 8, 8);
    _arrows.userInteractionEnabled = NO;
    [_modeButton addSubview:_arrows];
    _modeButton.accessibilityLabel = NSLocalizedString(_compact ? @"news.expanded" : @"news.compact", nil);
    if (animated) [_arrows playOnce];
    else [_arrows showFrame:20];
}

- (void)toggleMode {
    _compact = !_compact;
    [[NSUserDefaults standardUserDefaults] setBool:_compact forKey:NewsCompactKey];
    ExteriaDefaultsSaveSoon();
    BOOL animate = !ExteriaReduceMotionEnabled() && [UIView areAnimationsEnabled];
    [self updateArrowsAnimated:animate];
    /* changing all the row heights must keep the same post under the reader's eyes */
    NSArray *visible = [_table indexPathsForVisibleRows];
    NSIndexPath *first = visible.count ? [visible objectAtIndex:0] : nil;
    if (animate) {
        [_table beginUpdates];
        for (ExteriaNewsCell *cell in _table.visibleCells) [cell setCompact:_compact];
        [_table endUpdates];
    } else {
        [_table reloadData];
    }
    if (first) [_table scrollToRowAtIndexPath:first atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

- (void)showNewsSettings {
    BOOL added = [[NSUserDefaults standardUserDefaults] boolForKey:NewsAddedFirstKey];
    NSArray *titles = [NSArray arrayWithObjects:NSLocalizedString(@"news.refresh", nil),
        NSLocalizedString(_compact ? @"news.expanded" : @"news.compact", nil),
        NSLocalizedString(_hideMedia ? @"news.showMedia" : @"news.hideMedia", nil),
        NSLocalizedString(added ? @"news.startForYou" : @"news.startAdded", nil), nil];
    ExteriaSymbol symbols[] = {ExteriaSymbolRepeat, ExteriaSymbolNews, ExteriaSymbolGallery, ExteriaSymbolStar};
    ExteriaWeakReference *weak = _weak;
    ExteriaPopupMenu *menu = [[[ExteriaPopupMenu alloc] initWithTitles:titles symbols:symbols handler:^(NSUInteger index) {
        ExteriaNewsController *screen = weak.target;
        if (!screen) return;
        if (index == 0) [screen refreshNews];
        else if (index == 1) [screen toggleMode];
        else if (index == 2) {
            screen->_hideMedia = !screen->_hideMedia;
            [[NSUserDefaults standardUserDefaults] setBool:screen->_hideMedia forKey:NewsHideMediaKey];
            ExteriaDefaultsSaveSoon();
            [screen->_table reloadData];
        } else {
            [[NSUserDefaults standardUserDefaults] setBool:!added forKey:NewsAddedFirstKey];
            ExteriaDefaultsSaveSoon();
            screen->_feeds.selectedIndex = screen->_tabs.selectedSegmentIndex = added ? 0 : 1;
            [screen changeFeed];
        }
    }] autorelease];
    menu.bottomInset = _bottomInset;
    [menu showInView:self.view anchor:[self actionSymbolAnchor]];
}

- (void)loadMore:(BOOL)more refresh:(BOOL)refresh {
    if (_loading) return;
    _loading = YES;
    _hasMore = NO;
    _retryRefresh = NO;
    NSUInteger generation = ++_generation;
    BOOL recommended = _feeds ? _feeds.selectedIndex == 0 : _tabs.selectedSegmentIndex == 0;
    _footer.enabled = NO;
    [_footer setTitle:NSLocalizedString(@"profile.loading", nil) forState:UIControlStateDisabled];
    _table.tableFooterView = _footer;
    ExteriaWeakReference *weak = _weak;
    [self.session loadNewsRecommended:recommended refresh:refresh offset:more ? _offset : (exteria_feed_position){0}
        completion:^(NSArray *items, exteria_feed_position next, NSString *error) {
        ExteriaNewsController *screen = weak.target;
        if (!screen || generation != screen->_generation) return;
        [screen received:items more:more next:next error:error];
    }];
}

- (void)received:(NSArray *)items more:(BOOL)more next:(exteria_feed_position)next error:(NSString *)error {
    _loading = NO;
    if ([error isEqualToString:@"PREMIUM_ACCOUNT_REQUIRED"]) {
        _footer.enabled = NO;
        _footer.titleLabel.numberOfLines = 0;
        _footer.titleLabel.textAlignment = ExteriaTextAlignmentCenter;
        [_footer setTitle:NSLocalizedString(@"news.premium", nil) forState:UIControlStateDisabled];
        return;
    }
    if (error) {
        _retryRefresh = !more && _posts.count > 0;
        _footer.enabled = YES;
        [_footer setTitle:NSLocalizedString(@"list.retry", nil) forState:UIControlStateNormal];
        if (self.view.window) ExteriaGiftAlert(self.screenTitle, ExteriaGiftErrorText(error));
        return;
    }
    NSIndexPath *first = nil;
    CGFloat distance = 0;
    if (!more) [_posts removeAllObjects];
    else if (_posts.count + items.count > NEWS_WINDOW) {
        NSArray *visible = [_table indexPathsForVisibleRows];
        if (visible.count) {
            first = [visible objectAtIndex:0];
            distance = _table.contentOffset.y - [_table rectForRowAtIndexPath:first].origin.y;
        }
    }
    NSUInteger before = _posts.count;
    for (ExteriaNewsPost *post in items) {
        BOOL duplicate = NO;
        for (ExteriaNewsPost *old in _posts) {
            if (old.dialog.peerId == post.dialog.peerId &&
                (old.message.messageId == post.message.messageId || (post.album && old.album == post.album))) {
                duplicate = YES;
                break;
            }
        }
        if (!duplicate) [_posts addObject:post];
    }
    BOOL recommended = _feeds ? _feeds.selectedIndex == 0 : _tabs.selectedSegmentIndex == 0;
    _hasMore = exteria_feed_can_continue(recommended, _posts.count - before, more ? _offset : (exteria_feed_position){0}, next);
    _offset = next;
    /* keep the first visible post fixed when older pages leave the window */
    NSUInteger trim = _posts.count > NEWS_WINDOW ? _posts.count - NEWS_WINDOW : 0;
    if (trim) [_posts removeObjectsInRange:NSMakeRange(0, trim)];
    [_footer setTitle:NSLocalizedString(@"news.empty", nil) forState:UIControlStateDisabled];
    _table.tableFooterView = _posts.count ? nil : _footer;
    if (!more) [self preparePostsFrom:0];
    [_table reloadData];
    if (!more) _table.contentOffset = CGPointZero;
    else if (trim && first && (NSUInteger)first.row >= trim) {
        NSIndexPath *anchor = [NSIndexPath indexPathForRow:first.row - (NSInteger)trim inSection:0];
        _table.contentOffset = CGPointMake(0, [_table rectForRowAtIndexPath:anchor].origin.y + distance);
    }
}

- (void)preparePostsFrom:(NSUInteger)start {
    for (NSUInteger i = start; i < _posts.count && i < start + NEWS_AHEAD; ++i) {
        ExteriaNewsPost *post = [_posts objectAtIndex:i];
        if (!_hideMedia) [self.media prepareImageForFile:preview(post.message) maxSide:NEWS_PREVIEW_SIDE];
        ExteriaPhoto *photo = post.dialog.photo;
        if (!photo || _preparingAvatars >= NEWS_AHEAD || [self.avatars cachedImageForPhoto:photo]) continue;
        ++_preparingAvatars;
        ExteriaWeakReference *weak = _weak;
        [self.avatars loadImageForPhoto:photo completion:^(UIImage *image) {
            (void)image;
            ExteriaNewsController *screen = weak.target;
            if (screen) --screen->_preparingAvatars;
        }];
    }
}

- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    (void)table;
    (void)cell;
    [self preparePostsFrom:(NSUInteger)path.row + 1];
    if (!_hasMore || (NSUInteger)path.row + NEWS_AHEAD < _posts.count) return;
    /* changing the footer during a table layout can reenter willDisplayCell on ios 5 */
    _hasMore = NO;
    NSUInteger generation = _generation;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation != _generation) return;
        /* trimming the window can briefly expose the last row before the offset is restored */
        NSIndexPath *last = [[_table indexPathsForVisibleRows] lastObject];
        if (last && (NSUInteger)last.row + NEWS_AHEAD >= _posts.count) [self loadMore:YES refresh:NO];
        else _hasMore = YES;
    });
}

- (void)changeFeed {
    _loading = NO;
    _hasMore = NO;
    [_posts removeAllObjects];
    [_table reloadData];
    _table.contentOffset = CGPointZero;
    [self loadMore:NO refresh:NO];
}

- (void)more {
    [self loadMore:!_retryRefresh && _posts.count > 0 refresh:_retryRefresh];
}

- (void)refreshNews {
    [self loadMore:NO refresh:YES];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_posts.count;
}

- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    ExteriaNewsPost *post = [_posts objectAtIndex:(NSUInteger)path.row];
    if (_compact) return 90;
    BOOL image = !_hideMedia && (post.mediaThumbnail || preview(post.message));
    return 78 + (image ? 190 : 0) + text_height(post.message, table.bounds.size.width, image);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    ExteriaNewsCell *cell = [table dequeueReusableCellWithIdentifier:@"news"];
    if (!cell) cell = [[[ExteriaNewsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"news"] autorelease];
    [cell setCompact:_compact];
    [cell showPost:[_posts objectAtIndex:(NSUInteger)path.row] screen:self mediaVisible:!_hideMedia];
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    ExteriaNewsPost *post = [_posts objectAtIndex:(NSUInteger)path.row];
    ExteriaChatController *chat = [[[ExteriaChatController alloc] initWithSession:self.session dialog:post.dialog avatars:self.avatars media:self.media stickers:_stickers] autorelease];
    chat.hidesBottomBarWhenPushed = YES;
    chat.startMessageId = post.message.messageId;
    [self.navigationController pushViewController:chat animated:YES];
}
@end
