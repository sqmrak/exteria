#import "exteria_draft.h"
#import "exteria_alert_view.h"
#import "exteria_dust_effect.h"
#import "exteria_lite_mode.h"
#import "exteria_status_label.h"
#import "exteria_chats_controller.h"
#import "exteria_developers.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_dialog.h"
#import "exteria_session_channels.h"
#import "exteria_folder_tabs.h"
#import "exteria_perf_probe.h"
#import "exteria_table_update.h"
#import "exteria_bookmarks_controller.h"
#import "exteria_chat_controller.h"
#import "exteria_chats_menu.h"
#import "exteria_chat_peek.h"
#import "exteria_force_touch.h"
#import "exteria_quick_actions.h"
#import "exteria_search_controller.h"
#import "exteria_split_controller.h"
#import "exteria_search_field.h"
#import "exteria_dialog_cell.h"
#import "exteria_login_prompt.h"
#import "exteria_developers.h"
#import "exteria_mini_player.h"
#import "exteria_name_badge.h"
#import "exteria_animation.h"
#import "exteria_platform.h"
#import "exteria_popup_menu.h"
#import "exteria_shiro_button.h"
#import "exteria_story_strip.h"
#import "exteria_symbol.h"
#import "exteria_chat_settings.h"
#import "exteria_more_settings_controller.h"
#import "exteria_proxy_settings.h"
#import "exteria_person.h"
#import "exteria_falling_view.h"
#import "exteria_sheet.h"
#import "exteria_theme.h"
#import "exteria_apple_surface.h"
#import "exteria_imported_theme.h"
#import "exteria_community_screen.h"
#import "exteria_topics_screen.h"
#import "exteria_weak_reference.h"
#import "exteria_string_drawing.h"
#include "exteria_clock.h"
#include "exteria_list_state.h"
#include "exteria_scroll.h"

#define SEARCH_HEIGHT (ExteriaThemeIsApple() ? 36.0 : 38.0)
#define HEADER_HEIGHT (SEARCH_HEIGHT + 12)
/* a scan of a custom folder younger than this is not repeated; the kept chats are the folder */
#define FOLDER_KEPT_FRESH_SECONDS 90.0
/* how many new messages of this run are kept to bring a folder copy up to date */
#define LIVE_MESSAGES_MAX 200
/* the room above the folders when the field of search is hidden */
#define HEADER_HEIGHT_NO_SEARCH 6.0

static CGFloat ExteriaChatsHeaderTop(void) {
    return ExteriaChatFlagGet(ExteriaChatFlagHideSearchBar) ? HEADER_HEIGHT_NO_SEARCH : HEADER_HEIGHT;
}

@interface ExteriaChatsController () <ExteriaDialogCellDelegate, UIAlertViewDelegate> {
    ExteriaWeakReference *_badgeWeak;
    int32_t _folderId;
    /* the picture of the old rows that is leaving while a change of folder slides the new ones in */
    UIView *_leavingRows;
    BOOL _archiveHidden;
    CGFloat _archivePullStart;
    /* the channels the feed of unread channels has shown since the person opened one from this list */
    NSMutableSet *_feedSeen;
    BOOL _vpnHidden;
    UIButton *_menuButton;
    ExteriaChatsMenu *_chatsMenu;
    ExteriaDialogCell *_openCell;
    ExteriaChatListStyle _listStyle;
    ExteriaChatSwipe _swipe;
    NSArray *_dialogs;
    NSArray *_mainDialogs;
    /* the chats of the main list beyond the first request, kept across reloads so a refresh that returns the first hundred does not cut the list back */
    NSArray *_moreDialogs;
    BOOL _moreLoading;
    NSMutableDictionary *_folderSnapshots;
    NSMutableDictionary *_folderSnapshotDates;
    /* the new messages of this run, oldest first, for the rows of a folder that come from a copy older than they are */
    NSMutableArray *_liveMessages;
    /* when the person last sent a message, which the copy of a folder on disk cannot hold if it is older */
    NSDate *_lastSendAt;
    BOOL _usingFolderSnapshot;
    NSArray *_shown;
    /* the rows the table shows now, named by ExteriaDialogRowKey, so a refresh can move them instead of redrawing the list */
    NSArray *_displayedKeys;
    UIView *_header;
    ExteriaFolderTabs *_folders;
    ExteriaMiniPlayer *_miniPlayer;
    id<ExteriaFolderDialogRequest> _folderLoad;
    NSUInteger _folderProgressToken;
    uint64_t _lastLiveRefreshMs;
    UITextField *_search;
    ExteriaMediaCache *_media;
    ExteriaStickerLibrary *_stickerLibrary;
    ExteriaStoryStrip *_stories;
    ExteriaFallingView *_snow;
    ExteriaFallingView *_foxes;
    ExteriaLoginPrompt *_prompt;
    BOOL _liveRefreshScheduled;
    BOOL _ownTitleLoading;
}
@end

@implementation ExteriaChatsController

@synthesize chatsDelegate = _chatsDelegate;
@synthesize folderId = _folderId;
@synthesize media = _media;
@synthesize stickerLibrary = _stickerLibrary;

- (id)initWithSession:(ExteriaSession *)session {
    self = [super initWithSession:session];
    if (!self) return nil;
    self.contentUnderBar = YES;
    _badgeWeak = [[ExteriaWeakReference referenceTo:self] retain];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dialogListChanged:) name:ExteriaDialogsChangedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(localMarksChanged) name:ExteriaLocalMarksDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dialogRead:) name:ExteriaDialogReadNotification object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(outboxRead:) name:ExteriaReadOutboxDidChangeNotification object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(liveDialogsChanged:) name:ExteriaSessionDialogsUpdatedNotification object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(newMessageArrived:) name:ExteriaNewMessageDidArriveNotification object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(messageWasSent:) name:ExteriaMessageDidSendNotification object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(titleConnectionChanged:) name:ExteriaSessionConnectionDidChangeNotification object:session];
    self.heading = [self titleForMode:ExteriaChatListTitleStored() person:[session ownPerson]];
    _dialogs = [[NSArray alloc] init];
    _folderSnapshots = [[NSMutableDictionary alloc] init];
    _folderSnapshotDates = [[NSMutableDictionary alloc] init];
    _liveMessages = [[NSMutableArray alloc] init];
    _shown = [[NSArray alloc] init];
    _listStyle = ExteriaChatListStyleStored();
    _swipe = ExteriaChatSwipeStored();
    _archiveHidden = ExteriaArchiveHidden();
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(archiveSummaryChanged:)
        name:ExteriaArchiveSummaryDidChangeNotification object:self.session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(forumSummariesChanged:)
        name:ExteriaForumSummariesDidChangeNotification object:self.session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(typingChanged:)
        name:ExteriaTypingDidChangeNotification object:self.session.typing];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(draftChanged:)
        name:ExteriaDraftDidChangeNotification object:self.session.drafts];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(chatSettingsChanged)
        name:ExteriaChatSettingsDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(folderRulesChanged:)
        name:ExteriaChatFoldersDidChangeNotification object:session];
    return self;
}

- (void)liveDialogsChanged:(NSNotification *)note {
    (void)note;
    if (!self.isViewLoaded) return;
    /* a list under a chat or another tab drops the event, and its next appearance reloads only after 60 seconds: a chat read on another client kept its unread badge */
    if (!self.view.window) {
        [_folderSnapshotDates removeAllObjects];
        [self dialogsChanged];
        return;
    }
    if (_liveRefreshScheduled) return;
    _liveRefreshScheduled = YES;
    uint64_t now = exteria_system_clock.monotonic_ms(exteria_system_clock.ctx);
    uint64_t delay = exteria_list_refresh_delay(now, _lastLiveRefreshMs, 750, 100);
    [self performSelector:@selector(refreshLiveDialogs) withObject:nil afterDelay:(NSTimeInterval)delay / 1000.0];
}

/* the list that the server sends takes a round trip after the pause between reloads, and the banner of the message is up before that: the row shows the message and moves up
   at once, and the list that follows says the same */
- (void)newMessageArrived:(NSNotification *)note {
    /* a folder tab is shown from a copy of its scan, so a message that lands while another tab is up has to be told to the copy later */
    if (note.userInfo) {
        [_liveMessages addObject:note.userInfo];
        if (_liveMessages.count > LIVE_MESSAGES_MAX) [_liveMessages removeObjectsInRange:NSMakeRange(0, _liveMessages.count - LIVE_MESSAGES_MAX)];
    }
    if (!self.isViewLoaded) return;
    NSArray *updated = ExteriaDialogsApplyingNewMessage(_dialogs, note.userInfo);
    if (!updated) return;
    [_dialogs release];
    _dialogs = [updated retain];
    if (!_folderId && !_folders.selectedFolder.folderId) {
        [_mainDialogs release];
        _mainDialogs = [updated retain];
    }
    [self refreshCounts];
    [self applyFilters];
    [self reloadTable];
}

/* the scan of a folder and its copy on disk end before a message the person sends from a chat, and the live events never name that message, so a copy older than the send is not
   shown as the folder: the scan runs again once, and the copy it saves is newer than the send */
- (void)messageWasSent:(NSNotification *)note {
    (void)note;
    [_lastSendAt release];
    _lastSendAt = [[NSDate date] retain];
    [_folderSnapshotDates removeAllObjects];
}

- (void)refreshLiveDialogs {
    _liveRefreshScheduled = NO;
    if (self.view.window) {
        _lastLiveRefreshMs = exteria_system_clock.monotonic_ms(exteria_system_clock.ctx);
        [_folderSnapshotDates removeAllObjects];
        [self reloadAfterCurrent];
    } else {
        [_folderSnapshotDates removeAllObjects];
        [self dialogsChanged];
    }
}

- (void)dialogListChanged:(NSNotification *)note {
    (void)note;
    if (self.isViewLoaded) [self reloadDiscardingRunning];
}

- (void)folderRulesChanged:(NSNotification *)notification {
    [_folderSnapshots removeAllObjects];
    [_folderSnapshotDates removeAllObjects];
}

/* the title of the main list is the word Chats, or what the person chose to read there; the name and the username come once the account answers */
- (NSString *)titleForMode:(ExteriaChatListTitle)mode person:(ExteriaPerson *)person {
    if (_folderId || self.showsBack) return NSLocalizedString(@"chats.title", nil);
    return ExteriaChatListTitleText(mode, person);
}

- (void)loadOwnTitle {
    ExteriaChatListTitle mode = ExteriaChatListTitleStored();
    if (_folderId || self.showsBack || _ownTitleLoading || (mode != ExteriaChatListTitleUsername && mode != ExteriaChatListTitleName)) return;
    _ownTitleLoading = YES;
    [self retain];
    [self.session loadSelf:^(NSArray *items, NSString *errorName) {
        [self autorelease];
        _ownTitleLoading = NO;
        if (!items.count) {
            NSLog(@"exteria: the name for the title of the list did not load: %@", errorName);
            return;
        }
        ExteriaChatListTitle current = ExteriaChatListTitleStored();
        if (current == ExteriaChatListTitleUsername || current == ExteriaChatListTitleName)
            self.heading = [self titleForMode:current person:[items objectAtIndex:0]];
    }];
}

- (void)titleConnectionChanged:(NSNotification *)note {
    (void)note;
    if (self.session.connected && ![self.session ownPerson]) [self loadOwnTitle];
}

/* the stories switch of the settings takes the strip away, or brings it back, without leaving the screen */
- (void)syncStoriesWithSettings {
    if (ExteriaChatFlagGet(ExteriaChatFlagHideStories) && _stories) {
        [_stories.view removeFromSuperview];
        [_stories release];
        _stories = nil;
        [self.view setNeedsLayout];
    } else if (!ExteriaChatFlagGet(ExteriaChatFlagHideStories) && !_stories) {
        [self ensureStories];
        [_stories refresh];
        [self.view setNeedsLayout];
    }
}

/* the rows are laid out when they are built, so a new row style (one line of the preview or two) needs them built
   again */
- (void)chatSettingsChanged {
    /* the title was set when the screen was made, so a new choice (the word, the name, the username, a text of the person's own) waited for the next start; the person of the
       account is the one the session already holds, and the answer of the server follows */
    NSString *heading = [self titleForMode:ExteriaChatListTitleStored() person:[self.session ownPerson]];
    if (![heading isEqualToString:self.heading]) self.heading = heading;
    [self loadOwnTitle];
    [self syncStoriesWithSettings];
    if (_menuButton) [self.view setNeedsLayout];
    if (!_menuButton && !_folderId && !self.showsBack && _vpnHidden != ExteriaChatFlagGet(ExteriaChatFlagHideVpnButton)) [self configureMainBar];
    BOOL archiveChanged = _archiveHidden != ExteriaArchiveHidden();
    _archiveHidden = ExteriaArchiveHidden();
    if (archiveChanged) {
        [self applyFilters];
        [self reloadTable];
    }
    ExteriaChatListStyle style = ExteriaChatListStyleStored();
    ExteriaChatSwipe swipe = ExteriaChatSwipeStored();
    if (style == _listStyle && swipe == _swipe) return;
    _listStyle = style;
    _swipe = swipe;
    [self reloadTable];
}

- (void)archiveSummaryChanged:(NSNotification *)note {
    if (_folderId != 0) return;
    NSArray *updated = [ExteriaDialogsReplacingArchive(_dialogs, [note.userInfo objectForKey:@"dialog"]) retain];
    [_dialogs release];
    _dialogs = updated;
    [self applyFilters];
    [self reloadTable];
}

/* the topics of a forum were read: its row names the topic of the last message and counts what is unread in them */
- (void)forumSummariesChanged:(NSNotification *)note {
    if (!self.isViewLoaded || !_dialogs.count) return;
    [self.session applyForumSummariesToDialogs:_dialogs];
    [self.session applyForumSummariesToDialogs:_mainDialogs];
    /* a folder tab that is shown from its snapshot holds rows of its own, which the two lists above do not reach */
    for (NSArray *snapshot in [_folderSnapshots allValues]) [self.session applyForumSummariesToDialogs:snapshot];
    [self loadBadgePictures];
    [self refreshCounts];
    [self applyFilters];
    [self reloadTable];
}

/* only the rows of the chat that changed are built again; a typing change in a chat that is not on screen touches nothing */
- (void)typingChanged:(NSNotification *)note {
    NSMutableArray *affected = [NSMutableArray array];
    for (NSIndexPath *path in [self.table indexPathsForVisibleRows]) {
        if ((NSUInteger)path.row < _shown.count && ExteriaTypingChangeConcerns(note, [_shown objectAtIndex:(NSUInteger)path.row])) [affected addObject:path];
    }
    if (affected.count == 0) return;
    [self.table reloadRowsAtIndexPaths:affected withRowAnimation:UITableViewRowAnimationNone];
}

/* a draft the person typed here or the account sent moves its chat to where its date puts it, and the row shows the new words; only that chat is touched */
- (void)draftChanged:(NSNotification *)note {
    if (!self.isViewLoaded || !_dialogs.count) return;
    NSDictionary *info = note.userInfo;
    NSArray *moved = ExteriaDialogsMovedForDraft(_dialogs, self.session.drafts, [[info objectForKey:@"kind"] intValue], [[info objectForKey:@"peer"] longLongValue],
                                                 [[info objectForKey:@"top"] intValue]);
    if (moved != _dialogs) {
        [_dialogs release];
        _dialogs = [moved retain];
        [self applyFilters];
        [self reloadTable];
        return;
    }
    NSMutableArray *affected = [NSMutableArray array];
    for (NSIndexPath *path in [self.table indexPathsForVisibleRows]) {
        if ((NSUInteger)path.row < _shown.count && ExteriaDraftChangeConcerns(note, [_shown objectAtIndex:(NSUInteger)path.row])) [affected addObject:path];
    }
    if (affected.count) [self.table reloadRowsAtIndexPaths:affected withRowAnimation:UITableViewRowAnimationNone];
}

/* the rows on screen as a picture, over the table and under the bar of folders, for the old list to leave in while the new one comes; nil when there is no
   room for rows or the person asked for no motion */
- (UIView *)snapshotOfRowsForSlide {
    UITableView *table = self.table;
    /* a change of folder while the last one still slides: its picture goes at once and the rows that were moving stand still, or the two lists lay over each other and
       the picture taken of the rows held half of the old slide */
    [_leavingRows.layer removeAllAnimations];
    [_leavingRows removeFromSuperview];
    [_leavingRows release];
    _leavingRows = nil;
    for (UITableViewCell *cell in [table visibleCells]) {
        [cell.layer removeAllAnimations];
        cell.transform = CGAffineTransformIdentity;
    }
    if (ExteriaReduceMotionEnabled() || !self.isViewLoaded || !table.window || !_folders.slideDirection) return nil;
    CGFloat top = MAX(table.contentInset.top, CGRectGetMaxY(_header.frame) - table.contentOffset.y);
    CGSize size = CGSizeMake(table.bounds.size.width, table.bounds.size.height - top);
    if (size.width <= 0 || size.height <= 0) return nil;
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    CGContextTranslateCTM(UIGraphicsGetCurrentContext(), -table.bounds.origin.x, -(table.bounds.origin.y + top));
    [table.layer renderInContext:UIGraphicsGetCurrentContext()];
    UIImage *picture = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!picture) return nil;
    UIImageView *view = [[[UIImageView alloc] initWithImage:picture] autorelease];
    view.frame = CGRectMake(table.frame.origin.x, table.frame.origin.y + top, size.width, size.height);
    view.userInteractionEnabled = NO;
    return view;
}

/* the new rows come in from the side the swipe moves toward as the old picture leaves to the other, so a change of
   folder reads as a page turning */
- (void)slideRowsInDirection:(NSInteger)direction replacing:(UIView *)leaving {
    if (!leaving) return;
    CGFloat width = leaving.bounds.size.width;
    CGFloat boundary = leaving.frame.origin.y - self.table.frame.origin.y;
    [_leavingRows release];
    _leavingRows = [leaving retain];
    [self.view insertSubview:leaving aboveSubview:self.table];
    /* reloadData makes its cells at the next layout, so with none yet the new rows had nothing to slide and stood still while the old picture left */
    [self.table layoutIfNeeded];
    for (UITableViewCell *cell in [self.table visibleCells]) {
        if (CGRectGetMaxY(cell.frame) - self.table.contentOffset.y <= boundary) continue;
        ExteriaAnimateEnter(cell, CGAffineTransformMakeTranslation((CGFloat)direction * width, 0), 1, EXTERIA_MOTION_ENTER);
    }
    ExteriaAnimateView(leaving, CGAffineTransformMakeTranslation((CGFloat)-direction * width, 0), 1, EXTERIA_MOTION_ENTER, ^(BOOL finished) {
        (void)finished;
        [leaving removeFromSuperview];
        if (_leavingRows == leaving) {
            [_leavingRows release];
            _leavingRows = nil;
        }
    });
}

/* a chat was read here: its count goes from the row now, without asking the server for the list, which can still answer with the old count or make the list wait */
- (void)dialogRead:(NSNotification *)note {
    /* the rows of the main list and of the folder tabs that are not on screen are other objects of the same chat, and would bring the old count back when their tab is opened */
    BOOL others = ExteriaDialogsApplyingRead(_mainDialogs, note.userInfo);
    for (NSArray *snapshot in [_folderSnapshots allValues]) if (ExteriaDialogsApplyingRead(snapshot, note.userInfo)) others = YES;
    if (!ExteriaDialogsApplyingRead(_dialogs, note.userInfo) && !others) return;
    [self refreshCounts];
    if (self.isViewLoaded) [self reloadTable];
}

/* the other side read our last message here: the double check comes to its row now, as the list under a chat did not draw it until its next reload */
/* what the other side has read is told once, by an update, and the session keeps the number; a list made later from rows that are older than the update (the rows kept on
   the disk, a tab shown from its snapshot, the rows of a scan) would keep the single check until the server sent the list again */
- (BOOL)applyKnownOutboxReadsTo:(NSArray *)dialogs {
    BOOL changed = NO;
    for (ExteriaDialog *dialog in dialogs) {
        if (dialog.folder || dialog.community || dialog.topicId) continue;
        int32_t known = [self.session readOutboxOfKind:dialog.peerKind peer:dialog.peerId topic:0];
        if (known > 0 && [dialog applyReadOutboxUpTo:known]) changed = YES;
    }
    return changed;
}

- (void)outboxRead:(NSNotification *)note {
    /* the rows of the main list and of the tabs that are not on screen are other objects of the same chat, which would bring the single check back when their tab is opened */
    BOOL others = ExteriaDialogsApplyingReadOutbox(_mainDialogs, note.userInfo);
    for (NSArray *snapshot in [_folderSnapshots allValues]) if (ExteriaDialogsApplyingReadOutbox(snapshot, note.userInfo)) others = YES;
    if (!ExteriaDialogsApplyingReadOutbox(_dialogs, note.userInfo) && !others) return;
    if (self.isViewLoaded) [self reloadTable];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaDialogReadNotification object:self.session];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaReadOutboxDidChangeNotification object:self.session];
    [_feedSeen release];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refreshLiveDialogs) object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaSessionDialogsUpdatedNotification object:self.session];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaNewMessageDidArriveNotification object:self.session];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaMessageDidSendNotification object:self.session];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaDialogsChangedNotification object:nil];
    [_badgeWeak clear];
    [_badgeWeak release];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaArchiveSummaryDidChangeNotification object:self.session];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaForumSummariesDidChangeNotification object:self.session];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaTypingDidChangeNotification object:self.session.typing];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaDraftDidChangeNotification object:self.session.drafts];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaChatSettingsDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaChatFoldersDidChangeNotification object:self.session];
    _search.delegate = nil;
    [_openCell release];
    [_dialogs release];
    [_mainDialogs release];
    [_moreDialogs release];
    [_folderSnapshots release];
    [_folderSnapshotDates release];
    [_liveMessages release];
    [_lastSendAt release];
    [_leavingRows removeFromSuperview];
    [_leavingRows release];
    [_shown release];
    [_displayedKeys release];
    [_folderLoad cancel];
    [_folderLoad release];
    [_folders release];
    [_header release];
    _miniPlayer.changeHandler = nil;
    [_menuButton release];
    [_chatsMenu release];
    [_miniPlayer release];
    [_search release];
    [_media release];
    [_stickerLibrary release];
    [_snow stop];
    [_snow release];
    [_foxes stop];
    [_foxes release];
    [_stories release];
    [_prompt release];
    [super dealloc];
}

static void ExteriaChatsBarSurface(UIButton *button) {
    /* keep the full 44 point tap target around the smaller disc */
    button.frame = CGRectMake(0, 0, 44, 44);
    UIView *disc = [[[UIView alloc] initWithFrame:CGRectInset(button.bounds, 4, 4)] autorelease];
    disc.userInteractionEnabled = NO;
    disc.layer.zPosition = -1;
    ExteriaAppleSurface(disc, 18);
    [button insertSubview:disc atIndex:0];
    ExteriaAttachBounce(button, -0.05);
}

static UIImage *ExteriaChatsMenuDots(void) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(24, 24), NO, 0);
    [ExteriaColorTitle() setFill];
    for (int i = 0; i < 3; ++i) CGContextFillEllipseInRect(UIGraphicsGetCurrentContext(), CGRectMake(2 + 8 * i, 10, 4, 4));
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

static UIImage *ExteriaStoryAddImage(void) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(28, 28), NO, 0);
    [ExteriaColorTitle() setStroke];
    UIBezierPath *path = [UIBezierPath bezierPath];
    path.lineWidth = 2;
    path.lineCapStyle = kCGLineCapRound;
    [path addArcWithCenter:CGPointMake(14, 14) radius:11.5 startAngle:M_PI_2 endAngle:1.5 * M_PI clockwise:YES];
    for (int i = 0; i < 4; ++i) {
        CGFloat start = -M_PI_2 + i * M_PI_4 + 0.30;
        [path moveToPoint:CGPointMake(14 + 11.5 * cos(start), 14 + 11.5 * sin(start))];
        [path addArcWithCenter:CGPointMake(14, 14) radius:11.5 startAngle:start endAngle:start + 0.25 clockwise:YES];
    }
    [path moveToPoint:CGPointMake(8, 14)];
    [path addLineToPoint:CGPointMake(20, 14)];
    [path moveToPoint:CGPointMake(14, 8)];
    [path addLineToPoint:CGPointMake(14, 20)];
    [path stroke];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

- (void)addStory {
    [self ensureStories];
    [_stories addTapped];
}

- (void)configureMainBar {
    _vpnHidden = ExteriaChatFlagGet(ExteriaChatFlagHideVpnButton);
    UIButton *dots = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImage *menuIcon = ExteriaThemeIsApple() ? ExteriaChatsMenuDots() : ExteriaSymbolImage(ExteriaSymbolEllipsis, 24, ExteriaColorTitle());
    [dots setImage:menuIcon forState:UIControlStateNormal];
    [dots addTarget:self action:@selector(showMenu:) forControlEvents:UIControlEventTouchUpInside];
    dots.accessibilityLabel = NSLocalizedString(@"chats.menu", nil);
    if (ExteriaThemeIsApple()) {
        [_menuButton release];
        _menuButton = [dots retain];
        ExteriaChatsBarSurface(dots);
        [self.view addSubview:dots];
        UIButton *story = [UIButton buttonWithType:UIButtonTypeCustom];
        [story setImage:ExteriaStoryAddImage() forState:UIControlStateNormal];
        ExteriaChatsBarSurface(story);
        story.accessibilityLabel = NSLocalizedString(@"story.add", nil);
        [story addTarget:self action:@selector(addStory) forControlEvents:UIControlEventTouchUpInside];
        self.barAccessory = story;
        return;
    }
    UIView *pair;
    if (_vpnHidden) {
        pair = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 52, 44)] autorelease];
        dots.frame = CGRectMake(0, 0, 52, 44);
    } else {
        ExteriaShiroButton *vpn = [[[ExteriaShiroButton alloc] initWithShiro:self.session.shiro host:self] autorelease];
        CGSize pill = [vpn preferredSize];
        pair = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, pill.width + 4 + 52, 44)] autorelease];
        vpn.frame = CGRectMake(0, (44 - pill.height) / 2, pill.width, pill.height);
        vpn.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        dots.frame = CGRectMake(pill.width + 4, 0, 52, 44);
        [pair addSubview:vpn];
    }
    dots.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [pair addSubview:dots];
    self.barAccessory = pair;
}

- (void)loadView {
    [super loadView];
    if (!_folderId && !self.showsBack) {
        self.titleOnLeft = YES;
        self.showsConnection = YES;
        [self configureMainBar];
    }
    _header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, HEADER_HEIGHT)];
    _header.backgroundColor = [UIColor clearColor];

    _search = [[ExteriaSearchField alloc] init];
    _search.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    if (ExteriaThemeIsApple()) ExteriaAppleSurface(_search, 10);
    else {
        _search.backgroundColor = ExteriaImportedThemeColor("root.searchBar.inputFill") ?: ExteriaColorField();
        _search.layer.cornerRadius = SEARCH_HEIGHT / 2;
    }
    _search.delegate = self;
    _search.placeholder = NSLocalizedString(@"chats.search", nil);
    _search.font = ExteriaFontRegular(16);
    _search.textColor = ExteriaImportedThemeColor("root.searchBar.inputText") ?: ExteriaColorTitle();
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    UIImageView *glass = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(ExteriaSymbolMagnifier, 16, ExteriaImportedThemeColor("root.searchBar.inputIcon") ?: ExteriaColorMuted())] autorelease];
    glass.contentMode = UIViewContentModeCenter;
    glass.frame = CGRectMake(0, 0, 38, SEARCH_HEIGHT);
    _search.leftView = glass;
    _search.leftViewMode = UITextFieldViewModeAlways;
    [_header addSubview:_search];
    /* the song that plays has its strip over the folders, with the buttons to change it */
    ExteriaWeakReference *playerWeak = [ExteriaWeakReference referenceTo:self];
    _miniPlayer = [[ExteriaMiniPlayer alloc] init];
    _miniPlayer.changeHandler = ^{
        UIView *view = [(ExteriaChatsController *)playerWeak.target view];
        [view setNeedsLayout];
        [view layoutIfNeeded];
    };
    [_header addSubview:_miniPlayer];

    if (!_folderId && !self.showsBack) {
        /* the card lives as long as this screen, so its callback must not keep the screen alive */
        ExteriaWeakReference *me = [ExteriaWeakReference referenceTo:self];
        _prompt = [[ExteriaLoginPrompt alloc] initWithSession:self.session changed:^{ [[(ExteriaChatsController *)me.target view] setNeedsLayout]; }];
        [_header addSubview:_prompt.view];
    }
    if (!_folderId && !self.showsBack) {
        ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
        _folders = [[ExteriaFolderTabs alloc] initWithSession:self.session media:_media changed:^{
            ExteriaChatsController *me = weak.target;
            if (!me || !me->_folders) return;
            [me closeOpenCell];
            UIView *leaving = [me snapshotOfRowsForSlide];
            [me.view setNeedsLayout];
            NSNumber *key = [NSNumber numberWithInt:me->_folders.selectedFolder.folderId];
            NSArray *known = [me->_folderSnapshots objectForKey:key];
            /* a folder not seen yet starts empty: the main list under its tab was other chats, which the first rows of the scan then replaced on the screen */
            if (!known) known = key.intValue ? [NSArray array] : me->_mainDialogs;
            if (!known) known = [NSArray array];
            [me applyKnownOutboxReadsTo:known];
            if (known != me->_dialogs) {
                [known retain];
                [me->_dialogs release];
                me->_dialogs = known;
            }
            [me applyFilters];
            [me reloadTable];
            [me reloadDiscardingRunning];
            [me slideRowsInDirection:me->_folders.slideDirection replacing:leaving];
        }];
        [_header addSubview:_folders];
        [_folders installPagingInView:self.view];
        [_folders refresh];
    }
    self.table.tableHeaderView = _header;
    if (!_folderId && !self.showsBack) self.table.alwaysBounceVertical = YES;
    UILongPressGestureRecognizer *peek = [[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(peekChat:)] autorelease];
    [self.table addGestureRecognizer:peek];
    [self.table addGestureRecognizer:[[[ExteriaForceTouchRecognizer alloc] initWithTarget:self action:@selector(peekChat:)] autorelease]];
    [self loadOwnTitle];
}

/* the archive row has no card to peek into; a press on it offers to read everything in it */
- (void)askToReadFolder:(ExteriaDialog *)folder {
    UIView *host = self.view.window ? ExteriaOverlayHost() : nil;
    if (!host) return;
    [self closeOpenCell];
    ExteriaWeakReference *weak = _badgeWeak;
    int32_t folderId = folder.folderId;
    [ExteriaSheet presentInView:host title:nil message:nil options:[NSArray arrayWithObject:NSLocalizedString(@"chats.archive.readall", nil)] destructive:nil
                    cancelTitle:NSLocalizedString(@"notice.cancel", nil) handler:^(NSUInteger index) {
        ExteriaChatsController *controller = weak.target;
        if (!controller || index != 0) return;
        [controller.session markAllReadInFolder:folderId completion:^(NSString *errorName) {
            ExteriaChatsController *again = weak.target;
            if (!again) return;
            if (errorName) {
                NSLog(@"exteria: reading the archive failed: %@", errorName);
                [again showFailureText:[errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                                              : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName]];
            }
            [again reloadDiscardingRunning];
        }];
    }];
}

- (void)peekChat:(UIGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *path = [self.table indexPathForRowAtPoint:[gesture locationInView:self.table]];
    if (!path || (NSUInteger)path.row >= _shown.count) return;
    ExteriaDialog *dialog = [_shown objectAtIndex:(NSUInteger)path.row];
    if (dialog.folder) {
        [self askToReadFolder:dialog];
        return;
    }
    if (dialog.community) return;
    UITableViewCell *cell = [self.table cellForRowAtIndexPath:path];
    /* the screen on top, not the window: before ios 8 a view put in the window keeps the turn of the device, and on an ipad held sideways the card and its menu lay on their side */
    UIView *host = self.view.window ? ExteriaOverlayHost() : nil;
    if (!cell || !host) return;
    [self closeOpenCell];
    CGRect source = [self.table convertRect:cell.frame toView:host];
    ExteriaWeakReference *weak = _badgeWeak;
    ExteriaShowChatPeek(host, source, dialog, self.session, self.avatars, _media, NO, ^(ExteriaChatPeekAction action) {
        ExteriaChatsController *controller = weak.target;
        if (!controller) return;
        NSUInteger index = NSNotFound;
        for (NSUInteger i = 0; i < controller->_shown.count; ++i) {
            ExteriaDialog *current = [controller->_shown objectAtIndex:i];
            if (current.peerKind == dialog.peerKind && current.peerId == dialog.peerId && current.topicId == dialog.topicId) { index = i; break; }
        }
        if (index == NSNotFound) return;
        NSIndexPath *currentPath = [NSIndexPath indexPathForRow:(NSInteger)index inSection:0];
        ExteriaDialog *current = [controller->_shown objectAtIndex:index];
        if (action == ExteriaChatPeekOpen) [controller tableView:controller.table didSelectRowAtIndexPath:currentPath];
        else if (action == ExteriaChatPeekPin || action == ExteriaChatPeekMute) {
            ExteriaChatCommand command = action == ExteriaChatPeekPin ? (current.pinned ? ExteriaChatCommandUnpin : ExteriaChatCommandPin)
                                                                        : (current.muted ? ExteriaChatCommandUnmute : ExteriaChatCommandMute);
            [controller runCommand:command onDialog:current cell:(ExteriaDialogCell *)[controller.table cellForRowAtIndexPath:currentPath]];
        } else if (action == ExteriaChatPeekMarkRead) {
            /* a chat that is only marked unread has nothing to read, and the mark is taken off instead */
            [controller runCommand:current.unreadCount > 0 ? ExteriaChatCommandMarkRead : ExteriaChatCommandClearUnreadMark onDialog:current
                              cell:(ExteriaDialogCell *)[controller.table cellForRowAtIndexPath:currentPath]];
        } else if (action == ExteriaChatPeekArchive) {
            [controller.session moveDialog:current toFolder:current.folderId ? 0 : 1 completion:^(NSString *error) {
                ExteriaChatsController *again = weak.target;
                if (!again) return;
                if (error) [again showFailureText:[NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), error]];
                else [again reload];
            }];
        }
    });
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_menuButton) {
        UIEdgeInsets insets = ExteriaLayoutInsets(self);
        CGRect column = ExteriaContentColumn(self.view.bounds.size, insets, EXTERIA_COLUMN_LIST);
        _menuButton.frame = CGRectMake(column.origin.x + 8, insets.top, 44, 44);
        self.barAccessory.hidden = !_media || ExteriaChatFlagGet(ExteriaChatFlagHideStories);
    }
    CGFloat width = self.table.bounds.size.width;
    CGRect frame = _header.frame;
    CGFloat promptHeight = [_prompt heightForWidth:width];
    CGFloat top = ExteriaChatsHeaderTop();
    CGFloat player = _miniPlayer.showing ? [ExteriaMiniPlayer height] : 0;
    CGFloat height = top + player + _folders.height + _stories.height + (promptHeight > 0 ? promptHeight + 8 : 0);
    if (frame.size.width != width || frame.size.height != height) {
        frame.size.width = width;
        frame.size.height = height;
        _header.frame = frame;
        self.table.tableHeaderView = _header;
    }
    CGFloat margin = ExteriaThemeIsApple() ? 10 : 14;
    _search.frame = CGRectMake(margin, 4, width - 2 * margin, SEARCH_HEIGHT);
    _search.hidden = ExteriaChatFlagGet(ExteriaChatFlagHideSearchBar);
    _miniPlayer.frame = CGRectMake(0, top, width, player);
    _folders.frame = CGRectMake(0, top + player, width, _folders.height);
    [_stories layoutInWidth:width];
    CGRect strip = _stories.view.frame;
    strip.origin = CGPointMake(0, top + player + _folders.height);
    _stories.view.frame = strip;
    if (promptHeight > 0) [_prompt layoutInWidth:width atY:top + player + _folders.height + _stories.height];
}

/* only the main list has stories; the archive and a pushed list do not */
- (void)ensureStories {
    if (_stories || _folderId || self.showsBack || !_media || !self.isViewLoaded || ExteriaChatFlagGet(ExteriaChatFlagHideStories)) return;
    /* the strip lives as long as this screen, so its callback must not keep the screen alive */
    ExteriaWeakReference *me = [ExteriaWeakReference referenceTo:self];
    _stories = [[ExteriaStoryStrip alloc] initWithSession:self.session avatars:self.avatars media:_media host:self changed:^{
        [[(ExteriaChatsController *)me.target view] setNeedsLayout];
    }];
    _stories.peersChanged = ^{
        ExteriaChatsController *controller = (ExteriaChatsController *)me.target;
        if (!controller) return;
        for (NSIndexPath *path in controller->_table.indexPathsForVisibleRows) {
            if ((NSUInteger)path.row >= controller->_shown.count) continue;
            ExteriaDialogCell *cell = (ExteriaDialogCell *)[controller->_table cellForRowAtIndexPath:path];
            [cell setStoryPeer:[controller->_stories peerForDialog:[controller->_shown objectAtIndex:(NSUInteger)path.row]]];
        }
    };
    [_header addSubview:_stories.view];
}

#pragma mark data

/* a copy of a folder (the kept scan on disk, or a snapshot) is as old as its scan, and the messages that came or were sent since are not in it: showing it as it is put the old
   last message of a chat back on the screen after the person came back from that chat. a message already in a row changes nothing, so a copy that is up to date passes unchanged */
- (NSArray *)rowsBroughtUpToDate:(NSArray *)rows {
    NSArray *current = rows;
    for (NSDictionary *message in _liveMessages) {
        NSArray *updated = ExteriaDialogsApplyingNewMessage(current, message);
        if (updated) current = updated;
    }
    return current;
}

- (void)loadItemsWithCompletion:(ExteriaListCompletion)completion {
    NSUInteger token = ++_folderProgressToken;
    [_folderLoad cancel];
    [_folderLoad release];
    _folderLoad = nil;
    _usingFolderSnapshot = NO;
    if (!_folderId && _folders.selectedFolder.folderId) {
        NSNumber *key = [NSNumber numberWithInt:_folders.selectedFolder.folderId];
        NSArray *snapshot = [_folderSnapshots objectForKey:key];
        NSDate *date = [_folderSnapshotDates objectForKey:key];
        if (snapshot && date && -[date timeIntervalSinceNow] < 60) {
            _usingFolderSnapshot = YES;
            completion([self rowsBroughtUpToDate:snapshot], nil);
            return;
        }
        ExteriaChatFolder *folder = [[_folders.selectedFolder copy] autorelease];
        ExteriaWeakReference *weak = _badgeWeak;
        void (^show)(NSArray *) = ^(NSArray *items) {
            ExteriaChatsController *controller = weak.target;
            if (!controller || token != controller->_folderProgressToken) return;
            /* the rows of a scan are new objects, which know nothing of the topics read meanwhile; a forum without its topic line is a shorter row than in the main list */
            [controller.session applyForumSummariesToDialogs:items];
            [controller applyKnownOutboxReadsTo:items];
            [controller->_folderSnapshots setObject:items forKey:key];
            [items retain];
            [controller->_dialogs release];
            controller->_dialogs = items;
            [controller applyFilters];
            [controller reloadTable];
        };
        void (^scan)(void) = ^{
            ExteriaChatsController *controller = weak.target;
            /* the screen waits for an answer to every request it made, a replaced one included */
            if (!controller || token != controller->_folderProgressToken) { completion(nil, @"CANCELLED"); return; }
            controller->_folderLoad = [[controller.session loadDialogsForChatFolder:folder progress:show completion:completion] retain];
        };
        /* a scan of a long list takes many pages of the chat list and ends in a flood wait when it is repeated, so a folder scanned a minute ago is shown from the disk, and an
           older one is shown from the disk while the scan runs */
        ExteriaListCompletion keptCompletion = [[completion copy] autorelease];
        NSTimeInterval age = [self.session keptAgeOfChatFolder:folder];
        BOOL fresh = age >= 0 && age < FOLDER_KEPT_FRESH_SECONDS && (!_lastSendAt || age < -[_lastSendAt timeIntervalSinceNow]);
        [self.session loadKeptDialogsForChatFolder:folder completion:^(NSArray *kept, NSString *keptError) {
            (void)keptError;
            ExteriaChatsController *controller = weak.target;
            if (!controller || token != controller->_folderProgressToken) { keptCompletion(nil, @"CANCELLED"); return; }
            kept = kept ? [controller rowsBroughtUpToDate:kept] : nil;
            if (kept && fresh) {
                controller->_usingFolderSnapshot = YES;
                keptCompletion(kept, nil);
                return;
            }
            /* the first rows of the scan replace these, and a scan that fails leaves them on the screen */
            if (kept && ![controller->_folderSnapshots objectForKey:key]) show(kept);
            scan();
        }];
    } else if (_folderId) {
        [self.session loadDialogsInFolder:_folderId completion:completion];
    } else {
        ExteriaWeakReference *weak = _badgeWeak;
        ExteriaListCompletion keptCompletion = [[completion copy] autorelease];
        [self.session loadDialogsInFolder:0 completion:^(NSArray *items, NSString *errorName) {
            ExteriaChatsController *controller = weak.target;
            if (!items || !controller) { keptCompletion(items, errorName); return; }
            keptCompletion([controller dialogsAppendingMoreTo:items], nil);
            [controller loadMoreDialogsAfter:items];
        }];
    }
}

static NSString *ExteriaDialogListKey(ExteriaDialog *dialog) {
    return [NSString stringWithFormat:@"%d:%lld", (int)dialog.peerKind, dialog.peerId];
}

/* a request returns the newest hundred chats, so the older ones that an earlier walk found are put back behind them */
- (NSArray *)dialogsAppendingMoreTo:(NSArray *)items {
    if (![_moreDialogs count]) return items;
    NSMutableSet *keys = [NSMutableSet set];
    for (ExteriaDialog *dialog in items) [keys addObject:ExteriaDialogListKey(dialog)];
    NSMutableArray *all = [NSMutableArray arrayWithArray:items];
    for (ExteriaDialog *dialog in _moreDialogs) if (![keys containsObject:ExteriaDialogListKey(dialog)]) [all addObject:dialog];
    return all;
}

/* the main list stopped at the first hundred chats; the pages after it are walked once, and a failed page leaves the chats that came */
- (void)loadMoreDialogsAfter:(NSArray *)first {
    if (_moreLoading || _moreDialogs || ![self.session mainListHasMore]) return;
    _moreLoading = YES;
    ExteriaWeakReference *weak = _badgeWeak;
    [self.session loadRemainingDialogsAfter:first completion:^(NSArray *all) {
        ExteriaChatsController *controller = weak.target;
        if (!controller) return;
        controller->_moreLoading = NO;
        NSMutableSet *keys = [NSMutableSet set];
        for (ExteriaDialog *dialog in first) [keys addObject:ExteriaDialogListKey(dialog)];
        NSMutableArray *more = [NSMutableArray array];
        for (ExteriaDialog *dialog in all) if (![keys containsObject:ExteriaDialogListKey(dialog)]) [more addObject:dialog];
        /* a walk that found nothing is asked again by the next reload */
        if (!more.count) return;
        controller->_moreDialogs = [more retain];
        if (!controller.isViewLoaded) return;
        /* the main list is whatever the updates made of the first page meanwhile; the new chats go behind it */
        NSArray *merged = [[controller dialogsAppendingMoreTo:controller->_mainDialogs ? controller->_mainDialogs : first] retain];
        [controller->_mainDialogs release];
        controller->_mainDialogs = merged;
        ExteriaSetMainDialogsSnapshot(merged);
        /* a chat folder tab shows its own scan, which the main list does not replace */
        if (controller->_folders.selectedFolder.folderId) return;
        [controller->_dialogs release];
        controller->_dialogs = [merged retain];
        [controller refreshCounts];
        [controller applyFilters];
        [controller reloadTable];
    }];
}

- (void)loadKeptItemsWithCompletion:(ExteriaListCompletion)completion {
    if (!_folderId && _folders.selectedFolder.folderId) {
        [self.session loadKeptDialogsForChatFolder:_folders.selectedFolder completion:completion];
        return;
    }
    [self.session loadCachedDialogsInFolder:_folderId completion:completion];
}

- (void)didReceiveItems:(NSArray *)items {
    [_openCell release];
    _openCell = nil;
    [_dialogs release];
    _dialogs = [items retain];
    [self applyKnownOutboxReadsTo:items];
    if (!_folderId && _folders.selectedFolder.folderId) {
        [self.session applyForumSummariesToDialogs:items];
        if (!_usingFolderSnapshot) {
            NSNumber *key = [NSNumber numberWithInt:_folders.selectedFolder.folderId];
            [_folderSnapshots setObject:items forKey:key];
            [_folderSnapshotDates setObject:[NSDate date] forKey:key];
        }
    } else if (!_folderId) {
        [_mainDialogs release];
        _mainDialogs = [items retain];
        ExteriaSetMainDialogsSnapshot(items);
        ExteriaQuickActionsUpdate(items);
    }
    [self loadBadgePictures];
    [self refreshCounts];
    [self applyFilters];
    [self ensureStories];
    [_stories refresh];
    [_prompt refresh];
}

/* the custom emoji statuses that follow the names in the list are fetched once, and the rows on screen are drawn again as they land */
- (void)loadBadgePictures {
    NSMutableArray *documents = [NSMutableArray array];
    for (ExteriaDialog *dialog in _dialogs) {
        if (dialog.emojiStatus && !dialog.saved) [documents addObject:[NSNumber numberWithLongLong:dialog.emojiStatus]];
        if (dialog.forumTopicEmoji) [documents addObject:[NSNumber numberWithLongLong:dialog.forumTopicEmoji]];
        for (ExteriaTextEntity *entity in dialog.previewEntities) [documents addObject:[NSNumber numberWithLongLong:entity.documentId]];
    }
    ExteriaWeakReference *weak = _badgeWeak;
    ExteriaLoadBadgePictures(documents, self.session, _media, ^{
        ExteriaChatsController *controller = weak.target;
        if (controller) ExteriaRedrawVisibleRows(controller->_table);
    });
}

NSString *const ExteriaUnreadTotalDidChangeNotification = @"ExteriaUnreadTotalDidChange";
static NSArray *sMainDialogsSnapshot;
NSArray *ExteriaMainDialogsSnapshot(void) { return sMainDialogsSnapshot; }
void ExteriaSetMainDialogsSnapshot(NSArray *dialogs) {
    [sMainDialogsSnapshot release];
    sMainDialogsSnapshot = [dialogs retain];
}
static NSInteger sUnreadTotal;
NSInteger ExteriaUnreadTotal(void) { return sUnreadTotal; }

- (void)refreshCounts {
    /* the tabs count the main list, which this screen holds only while the tab of all chats is the one shown */
    if (!_folderId) {
        if (!_folders.selectedFolder.folderId && _dialogs.count) ExteriaSetMainDialogsSnapshot(_dialogs);
        [_folders updateCountsFromDialogs:ExteriaMainDialogsSnapshot()];
    }
    if (_folders.selectedFolder.folderId) return;
    NSInteger total = 0;
    for (ExteriaDialog *dialog in _dialogs) {
        if (dialog.unread && !dialog.folder && !dialog.muted && !(dialog.peerKind == 3 && dialog.left)) total += dialog.unreadCount;
    }
    if (!_folderId && !self.showsBack && total != sUnreadTotal) {
        sUnreadTotal = total;
        [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaUnreadTotalDidChangeNotification object:nil];
    }
    [_chatsDelegate chatsController:self didChangeUnreadTotal:total];
}

/* the archive entry is a shortcut that the person may hide on this device; the archive itself is the account's */
- (void)applyFilters {
    NSMutableArray *shown = [NSMutableArray array];
    BOOL archiveShown = !ExteriaArchiveHidden();
    for (ExteriaDialog *dialog in _dialogs) {
        if (!dialog.folder && dialog.peerKind == 3 && dialog.left) continue;
        if (_folders.selectedFolder.folderId && ![_folders.selectedFolder containsDialog:dialog]) continue;
        if (dialog.folder && !archiveShown) continue;
        [shown addObject:dialog];
    }
    /* a community shown as one chat holds the chats added to it, which the archive does not fold */
    NSArray *list = _folderId ? shown : ExteriaDialogsFoldingCommunities(shown);
    shown = list == shown ? shown : [NSMutableArray arrayWithArray:list];
    [_shown release];
    _shown = [shown retain];
}

- (NSInteger)itemCount {
    return (NSInteger)[_shown count];
}

- (NSString *)emptyText {
    if (_folderId > 0 && ![_dialogs count]) return NSLocalizedString(@"chats.archive.empty", nil);
    return [_dialogs count] ? NSLocalizedString(@"chats.nothing", nil) : NSLocalizedString(@"chats.empty", nil);
}

/* the field on the list is a button: a tap opens the search screen, which has the keyboard, the kinds of results and the
   recent chats, and the list itself stays as it was */
- (BOOL)textFieldShouldBeginEditing:(UITextField *)field {
    (void)field;
    [self openSearch];
    return NO;
}

#pragma mark menu

- (void)showMenu:(UIView *)button {
    if (!_chatsMenu) {
        ExteriaWeakReference *weak = _badgeWeak;
        _chatsMenu = [[ExteriaChatsMenu alloc] initWithSession:self.session host:self avatars:self.avatars media:_media stickers:_stickerLibrary refresh:^{
            [(ExteriaChatsController *)weak.target reloadDiscardingRunning];
        }];
    }
    CGPoint anchor = [button.superview convertPoint:CGPointMake(CGRectGetMaxX(button.frame) - 6, CGRectGetMaxY(button.frame) - 8) toView:self.view];
    if (_menuButton) anchor = CGPointMake(CGRectGetMinX(button.frame), CGRectGetMaxY(button.frame) + 4);
    [_chatsMenu showInView:self.view anchor:anchor];
}

/* the badges a developer gave himself on this phone: the names in the rows are drawn again */
- (void)localMarksChanged {
    if (self.isViewLoaded) [self reloadTable];
}

- (void)scrollToTopAnimated {
    if (!self.isViewLoaded) return;
    [self closeOpenCell];
    [self.table setContentOffset:CGPointMake(0, -self.table.contentInset.top) animated:YES];
}

- (void)openSearch {
    ExteriaSearchController *search = [[[ExteriaSearchController alloc] initWithSession:self.session dialogs:_dialogs avatars:self.avatars
                                                                                  media:_media stickers:_stickerLibrary] autorelease];
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = 0.2;
    [self.navigationController.view.layer addAnimation:fade forKey:@"search"];
    [self.navigationController pushViewController:search animated:NO];
}

#pragma mark table

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    if ((NSUInteger)indexPath.row >= _shown.count) return [ExteriaDialogCell rowHeight];
    return [ExteriaDialogCell rowHeightForDialog:[_shown objectAtIndex:(NSUInteger)indexPath.row]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"dialog";
    ExteriaDialogCell *cell = (ExteriaDialogCell *)[tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) cell = [[[ExteriaDialogCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier] autorelease];
    ExteriaDialog *dialog = [_shown objectAtIndex:(NSUInteger)indexPath.row];
    double began = ExteriaPerfNow();
    [self configureCell:cell dialog:dialog];
    ExteriaPerfRecord("modern configure", ExteriaPerfNow() - began);
    began = ExteriaPerfNow();
    [cell layoutIfNeeded];
    ExteriaPerfRecord("modern layout", ExteriaPerfNow() - began);
    return cell;
}

- (void)configureCell:(ExteriaDialogCell *)cell dialog:(ExteriaDialog *)dialog {
    cell.swipeDelegate = self;
    [cell yieldSwipeToRecognizers:_folders.pagingRecognizers];
    cell.media = _media;
    [cell configureWithDialog:dialog avatars:self.avatars action:[self swipeActionForDialog:dialog]];
    [cell showDraft:ExteriaVisibleDraft(self.session.drafts, dialog)];
    [cell showTypingText:ExteriaTypingTextForDialog(self.session.typing, dialog)];
    [cell setStoryPeer:[_stories peerForDialog:dialog]];
    if (dialog.linkedCommunityId) {
        ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
        cell.communityHandler = ^{ [(ExteriaChatsController *)weak.target openCommunityOfDialog:dialog]; };
    }
}

/* the arrow on the avatar of a chat that was added to a community opens that community: the chats the account is in, and the ones it may look at */
- (void)openCommunityOfDialog:(ExteriaDialog *)dialog {
    ExteriaDialog *community = [dialog linkedCommunity];
    if (!community) return;
    [self closeOpenCell];
    [self.navigationController pushViewController:ExteriaCommunityScreen(self.session, community, _dialogs, self.avatars, _media, _stickerLibrary,
                                                                         ^{ [self reload]; }) animated:YES];
}

/* a chat keeps its name through a refresh, a topic has its forum's peer and its own id, and the archive entry is told apart by its folder */
static NSString *ExteriaDialogRowKey(ExteriaDialog *dialog) {
    return [NSString stringWithFormat:@"%d:%lld:%d:%d", dialog.peerKind, dialog.peerId, dialog.topicId, dialog.folder ? dialog.folderId + 1 : 0];
}

- (NSArray *)shownKeys {
    NSMutableArray *keys = [NSMutableArray arrayWithCapacity:_shown.count];
    for (ExteriaDialog *dialog in _shown) [keys addObject:ExteriaDialogRowKey(dialog)];
    return keys;
}

/* a new order of the same chats is the common refresh: the ones that moved travel and the rest keep their place */
- (BOOL)updateTableAnimated {
    NSArray *keys = [self shownKeys];
    NSArray *before = [_displayedKeys autorelease];
    _displayedKeys = [keys retain];
    if (!before) return NO;
    return ExteriaTableUpdateRows(self.table, before, keys, ^(UITableViewCell *cell, NSUInteger index) {
        [self configureCell:(ExteriaDialogCell *)cell dialog:[_shown objectAtIndex:index]];
        [cell layoutIfNeeded];
    });
}

/* the archive entry has its own swipe, and the archive itself always offers to take a chat out of it; in the main list the swipe is the one the chat
   settings chose, which is the archive until the person chooses another */
- (ExteriaDialogAction)swipeActionForDialog:(ExteriaDialog *)dialog {
    if (dialog.folder) return ExteriaDialogActionHide;
    return ExteriaDialogSwipeAction(dialog, _folderId);
}

- (void)showFailureText:(NSString *)text {
    Class alertClass = ExteriaAlertClass();
    id alert = [[alertClass alloc] initWithTitle:nil message:text delegate:nil
                               cancelButtonTitle:NSLocalizedString(@"notice.ok", nil) otherButtonTitles:nil];
    [alert show];
    [alert release];
}

#pragma mark swipe

- (void)dialogCellDidBeginSwipe:(ExteriaDialogCell *)cell {
    if (_openCell != cell) [_openCell closeSwipeAnimated:YES];
    [cell retain];
    [_openCell release];
    _openCell = cell;
}

- (void)closeOpenCell {
    [_openCell closeSwipeAnimated:YES];
    [_openCell release];
    _openCell = nil;
}

/* the row has left the screen on the client side; the table animates it away without a reload, which
   would also snap every other row */
- (void)removeShownRowAtIndexPath:(NSIndexPath *)indexPath animation:(UITableViewRowAnimation)animation {
    NSUInteger before = [_shown count];
    [self applyFilters];
    if ([_shown count] + 1 != before || [_shown count] == 0) {
        [self reloadTable];
        return;
    }
    [self.table beginUpdates];
    [self.table deleteRowsAtIndexPaths:[NSArray arrayWithObject:indexPath] withRowAnimation:animation];
    [self.table endUpdates];
    [_displayedKeys release];
    _displayedKeys = [[self shownKeys] retain];
}

/* the swipe moves the chat on the server; the row leaves at once and comes back if the server refuses */
- (void)moveDialog:(ExteriaDialog *)dialog atIndexPath:(NSIndexPath *)indexPath {
    NSMutableArray *remaining = [NSMutableArray arrayWithArray:_dialogs];
    [remaining removeObject:dialog];
    NSArray *before = [[_dialogs retain] autorelease];
    [_dialogs release];
    _dialogs = [remaining retain];
    [self refreshCounts];
    [self removeShownRowAtIndexPath:indexPath animation:UITableViewRowAnimationLeft];
    [self retain];
    [self.session moveDialog:dialog toFolder:_folderId > 0 ? 0 : 1 completion:^(NSString *errorName) {
        [self autorelease];
        if (!errorName) {
            /* the other list changed too, and the archive entry with its count; a refresh already on its way carries the old
               list, so it is dropped for a new one */
            [self reloadDiscardingRunning];
            return;
        }
        NSLog(@"exteria: moving chat %lld to folder failed: %@", dialog.peerId, errorName);
        [_dialogs release];
        _dialogs = [before retain];
        [self refreshCounts];
        [self applyFilters];
        [self reloadTable];
        [self showFailureText:[errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                                      : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName]];
    }];
}

/* the swipes that change one flag of the chat on the server: the row slides back, and the list is asked for again, which carries the new state and the
   new order of the pinned chats */
- (void)runCommand:(ExteriaChatCommand)command onDialog:(ExteriaDialog *)dialog cell:(ExteriaDialogCell *)cell {
    [cell closeSwipeAnimated:YES];
    if (_folders.selectedFolder.folderId && (command == ExteriaChatCommandPin || command == ExteriaChatCommandUnpin)) {
        ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
        [self.session setDialogs:[NSArray arrayWithObject:dialog] pinned:command == ExteriaChatCommandPin inChatFolder:_folders.selectedFolder completion:^(NSString *errorName) {
            ExteriaChatsController *me = weak.target;
            if (errorName) [me showFailureText:[NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName]];
        }];
        return;
    }
    [self retain];
    [self.session performAction:command onDialog:dialog completion:^(NSString *errorName) {
        [self autorelease];
        if (!errorName) {
            [self reloadDiscardingRunning];
            return;
        }
        NSLog(@"exteria: command %d on chat %lld failed: %@", (int)command, dialog.peerId, errorName);
        [self showFailureText:[errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                                      : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName]];
    }];
}

/* deleting asks first: a channel or a supergroup is left, a chat with a person or a basic group loses its history for this account only */
- (void)confirmDeleteOfDialog:(ExteriaDialog *)dialog cell:(ExteriaDialogCell *)cell {
    [cell closeSwipeAnimated:YES];
    BOOL leaves = dialog.kind == EXTERIA_DIALOG_CHANNEL || dialog.kind == EXTERIA_DIALOG_GROUP;
    NSString *format = NSLocalizedString(leaves ? @"chats.swipe.leave.confirm" : @"chats.swipe.delete.confirm", nil);
    ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
    ExteriaConfirmAction(self, [NSString stringWithFormat:format, dialog.title], NSLocalizedString(leaves ? @"chats.swipe.leave" : @"chats.swipe.delete", nil), ^{
        [(ExteriaChatsController *)weak.target deleteDialog:dialog];
    });
}

/* the row leaves at once and comes back if the server refuses, as for the archive */
- (void)deleteDialog:(ExteriaDialog *)dialog {
    NSUInteger shownIndex = [_shown indexOfObjectIdenticalTo:dialog];
    NSMutableArray *remaining = [NSMutableArray arrayWithArray:_dialogs];
    [remaining removeObject:dialog];
    NSArray *before = [[_dialogs retain] autorelease];
    [_dialogs release];
    _dialogs = [remaining retain];
    [self refreshCounts];
    /* the chat breaks into dust where it stood when the effect is on, as a deleted message does */
    NSIndexPath *shownPath = shownIndex == NSNotFound ? nil : [NSIndexPath indexPathForRow:(NSInteger)shownIndex inSection:0];
    UITableViewCell *shownCell = shownPath ? [self.table cellForRowAtIndexPath:shownPath] : nil;
    UIImage *dustPicture = shownCell && ExteriaLiteEnabled(EXTERIA_LITE_CHAT_THANOS) && ExteriaLiteSmoothTransitions() ? ExteriaDustSnapshot(shownCell) : nil;
    CGRect dustFrame = shownCell.frame;
    if (shownPath) [self removeShownRowAtIndexPath:shownPath animation:dustPicture ? UITableViewRowAnimationNone : UITableViewRowAnimationLeft];
    else [self reloadTable];
    if (dustPicture) ExteriaDustDisperse(dustPicture, dustFrame, self.table);
    [self retain];
    [self.session performAction:ExteriaChatCommandDelete onDialog:dialog completion:^(NSString *errorName) {
        [self autorelease];
        if (!errorName) {
            [self reloadDiscardingRunning];
            return;
        }
        NSLog(@"exteria: deleting chat %lld failed: %@", dialog.peerId, errorName);
        [_dialogs release];
        _dialogs = [before retain];
        [self refreshCounts];
        [self applyFilters];
        [self reloadTable];
        [self showFailureText:[errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                                      : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName]];
    }];
}

- (void)dialogCell:(ExteriaDialogCell *)cell didTriggerAction:(ExteriaDialogAction)action {
    NSIndexPath *indexPath = [self.table indexPathForCell:cell];
    if (_openCell == cell) {
        [_openCell release];
        _openCell = nil;
    }
    if (!indexPath || (NSUInteger)indexPath.row >= [_shown count]) return;
    ExteriaDialog *dialog = [[[_shown objectAtIndex:(NSUInteger)indexPath.row] retain] autorelease];
    switch (action) {
    case ExteriaDialogActionHide:
        ExteriaArchiveSetHidden(YES);
        [self removeShownRowAtIndexPath:indexPath animation:UITableViewRowAnimationTop];
        break;
    case ExteriaDialogActionPin:
        ExteriaArchiveSetHidden(NO);
        [cell setSwipeAction:ExteriaDialogActionHide];
        [cell closeSwipeAnimated:YES];
        break;
    case ExteriaDialogActionArchive:
    case ExteriaDialogActionUnarchive:
        [self moveDialog:dialog atIndexPath:indexPath];
        break;
    case ExteriaDialogActionPinChat:
        [self runCommand:ExteriaChatCommandPin onDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionUnpinChat:
        [self runCommand:ExteriaChatCommandUnpin onDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionMute:
        [self runCommand:ExteriaChatCommandMute onDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionUnmute:
        [self runCommand:ExteriaChatCommandUnmute onDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionMarkRead:
        /* a chat that is only marked unread has nothing to read, and the mark is taken off instead */
        [self runCommand:dialog.unreadCount > 0 ? ExteriaChatCommandMarkRead : ExteriaChatCommandClearUnreadMark onDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionMarkUnread:
        [self runCommand:ExteriaChatCommandMarkUnread onDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionDeleteChat:
        [self confirmDeleteOfDialog:dialog cell:cell];
        break;
    case ExteriaDialogActionNone:
        break;
    }
}

/* a chat opens into its messages; the archive entry opens the archive */
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_openCell) {
        [self closeOpenCell];
        return;
    }
    ExteriaDialog *selected = [_shown objectAtIndex:(NSUInteger)indexPath.row];
    if (selected.folder) {
        [self openArchive:selected];
        return;
    }
    if (selected.community) {
        [self.navigationController pushViewController:ExteriaCommunityScreen(self.session, selected, _dialogs, self.avatars, _media, _stickerLibrary,
                                                                             ^{ [self reload]; }) animated:YES];
        return;
    }
    if (selected.forum) {
        ExteriaDialog *archive = nil;
        for (ExteriaDialog *entry in _shown) if (entry.folder) { archive = entry; break; }
        /* a hidden archive stays out of the column of a phone too */
        void (^archiveHandler)(void) = archive && !_archiveHidden ? ^{ [self openArchive:archive]; } : nil;
        [self.navigationController pushViewController:ExteriaTopicsScreenWithChats(self.session, selected, _shown, self.avatars, _media, _stickerLibrary,
                                                                                   archiveHandler, ^{ [self reload]; }) animated:YES];
        return;
    }
    ExteriaChatController *chat = [[[ExteriaChatController alloc] initWithSession:self.session dialog:selected avatars:self.avatars
                                                                           media:_media stickers:_stickerLibrary] autorelease];
    /* reading changed the counts of the list, so it asks again once the person is back */
    chat.closeHandler = ^{ [self reload]; };
    /* a feed starts from the channel that was opened: the ones it has gone through are forgotten */
    [_feedSeen removeAllObjects];
    chat.nextChatProvider = ^ExteriaDialog *(ExteriaDialog *current) { return [self nextUnreadChannelAfter:current]; };
    [self.navigationController pushViewController:chat animated:YES];
}

- (void)openArchive:(ExteriaDialog *)entry {
    ExteriaChatsController *archive = [[[ExteriaChatsController alloc] initWithSession:self.session] autorelease];
    archive.folderId = entry.folderId > 0 ? entry.folderId : 1;
    archive.heading = NSLocalizedString(@"chats.archive", nil);
    archive.avatars = self.avatars;
    archive.media = _media;
    archive.stickerLibrary = _stickerLibrary;
    archive.showsBack = YES;
    [self.navigationController pushViewController:archive animated:YES];
}

/* the first broadcast channel of the list with unread posts that the feed has not shown yet, in the order of the list as exteraGram takes it. the list is read again only when
   the person is back on it, so a channel that was just read still counts as unread there: asking for "not the one read now" took the feed from A to B and from B to A, and
   it never got past two channels */
- (ExteriaDialog *)nextUnreadChannelAfter:(ExteriaDialog *)current {
    if (!_feedSeen) _feedSeen = [[NSMutableSet alloc] init];
    [_feedSeen addObject:[NSString stringWithFormat:@"%d/%lld", (int)current.peerKind, current.peerId]];
    for (ExteriaDialog *dialog in _dialogs) {
        if (dialog.kind != EXTERIA_DIALOG_CHANNEL || !dialog.unread || dialog.forum || dialog.community) continue;
        if ([_feedSeen containsObject:[NSString stringWithFormat:@"%d/%lld", (int)dialog.peerKind, dialog.peerId]]) continue;
        return dialog;
    }
    return nil;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [super scrollViewWillBeginDragging:scrollView];
    [self closeOpenCell];
    _archivePullStart = scrollView.contentOffset.y + scrollView.contentInset.top;
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    [super scrollViewDidEndDragging:scrollView willDecelerate:decelerate];
    if (scrollView != self.table || _folderId || self.showsBack || _folders.selectedFolder.folderId ||
        self.navigationController.topViewController != self) return;
    CGFloat end = scrollView.contentOffset.y + scrollView.contentInset.top;
    BOOL cancelled = scrollView.panGestureRecognizer.state == UIGestureRecognizerStateCancelled;
    if (exteria_scroll_opens_archive(_archivePullStart, end, cancelled)) [self openArchive:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    /* no screen over the whole display is up, so a bar one of them left hidden comes back */
    ExteriaStatusBarSettle();
    if (_folderId || self.showsBack) return;
    if (ExteriaChatFlagGet(ExteriaChatFlagSnow)) {
        if (!_snow) {
            _snow = [[ExteriaFallingView alloc] initWithFrame:self.view.bounds];
            _snow.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self.view addSubview:_snow];
        }
        [_snow start];
    }
    if (ExteriaChatFlagGet(ExteriaChatFlagFoxes)) {
        if (!_foxes) {
            _foxes = [[ExteriaFallingView alloc] initWithFrame:self.view.bounds spriteNamed:@"senko-fall"];
            _foxes.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self.view insertSubview:_foxes belowSubview:self.table];
        }
        [_foxes start];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_snow stop];
    [_foxes stop];
    [self closeOpenCell];
}

@end
