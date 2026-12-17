#import "exteria_string_drawing.h"
#import "exteria_alert_view.h"
#import "exteria_developers.h"
#import "exteria_contacts_controller.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_chat_controller.h"
#import "exteria_chats_menu.h"
#import "exteria_name_badge.h"
#import "exteria_weak_reference.h"
#import "exteria_session_bots.h"
#import "exteria_alert.h"

#import "exteria_contact_list.h"
#import "exteria_person.h"
#import "exteria_person_cell.h"
#import "exteria_platform.h"
#import "exteria_symbol.h"
#import "exteria_sheet.h"
#import "exteria_theme.h"
#import "exteria_apple_surface.h"
#import "exteria_search_field.h"
#import "exteria_time.h"

#define SEARCH_HEIGHT 52.0
#define HEADER_HEIGHT 32.0
#define BUTTON_SIDE 44.0

/* the hint of the search stands at the left edge of the typed text and is put on the middle of the field by the
   height of its line, as the field of the chat list does */
@interface ExteriaContactsSearchField : UITextField
@end

@implementation ExteriaContactsSearchField

static const CGFloat ExteriaContactsSearchClear = 30.0;

- (CGRect)placeholderRectForBounds:(CGRect)bounds {
    CGFloat inset = self.leftViewMode == UITextFieldViewModeAlways ? self.leftView.bounds.size.width : 0;
    return CGRectMake(inset, 0, MAX(0, bounds.size.width - inset - ExteriaContactsSearchClear), bounds.size.height);
}

- (void)drawPlaceholderInRect:(CGRect)rect {
    [ExteriaColorSecondary() set];
    CGFloat height = ceil(self.font.lineHeight);
    rect.origin.y += floor((rect.size.height - height) / 2);
    rect.size.height = height;
    ExteriaDrawStringIn(self.placeholder, self.font, rect, ExteriaStringTailTruncate, ExteriaTextAlignmentLeft);
}

@end

@interface ExteriaContactsController () <UITextFieldDelegate> {
    ExteriaContactList *_list;
    ExteriaChatsMenu *_creationMenu;
    UIView *_creationActions;
    BOOL _apple;
    ExteriaMediaCache *_media;
    ExteriaStickerLibrary *_stickerLibrary;
    UITextField *_search;
    UIButton *_sortButton;
    UILabel *_footer;
}
@end

NSString *const ExteriaContactDeleted = @"ExteriaContactDeleted";

void ExteriaConfirmDeleteContact(ExteriaSession *session, ExteriaPerson *person, void (^deleted)(void)) {
    ExteriaConfirm(person.name, NSLocalizedString(@"contact.delete.confirm", nil), NSLocalizedString(@"contact.delete", nil), ^{
        [session deleteContact:person completion:^(NSString *error) {
            if (error) {
                NSLog(@"exteria: contacts.deleteContacts failed: %@", error);
                ExteriaShowNotice(nil, NSLocalizedString(@"profile.contact.error", nil));
                return;
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaContactDeleted object:session];
            if (deleted) deleted();
        }];
    });
}

@implementation ExteriaContactsController

@synthesize media = _media;
@synthesize stickerLibrary = _stickerLibrary;

- (id)initWithSession:(ExteriaSession *)session {
    self = [super initWithSession:session];
    if (!self) return nil;
    self.contentUnderBar = YES;
    self.heading = NSLocalizedString(@"tab.contacts", nil);
    _apple = ExteriaThemeIsApple();
    self.titleOnLeft = !_apple;
    _list = [[ExteriaContactList alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(contactDeleted:) name:ExteriaContactDeleted object:session];
    return self;
}

- (id)initWithSession:(ExteriaSession *)session creationMenu:(ExteriaChatsMenu *)menu {
    self = [self initWithSession:session];
    if (!self) return nil;
    _creationMenu = [menu retain];
    self.showsBack = YES;
    self.heading = NSLocalizedString(@"chats.compose", nil);
    return self;
}

- (void)contactDeleted:(NSNotification *)note {
    (void)note;
    if (self.isViewLoaded) [self reloadDiscardingRunning];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaContactDeleted object:self.session];
    [_creationMenu release];
    [_creationActions release];
    _search.delegate = nil;
    [_list release];
    [_media release];
    [_stickerLibrary release];
    [_search release];
    [_sortButton release];
    [_footer release];
    [super dealloc];
}

#pragma mark bar and search

static UIButton *ExteriaContactsBarButton(ExteriaSymbol symbol, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(0, 0, BUTTON_SIDE, BUTTON_SIDE);
    [button setImage:ExteriaSymbolImage(symbol, 24, ExteriaThemeIsApple() ? ExteriaColorAccent() : ExteriaColorTitle()) forState:UIControlStateNormal];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)refreshSortButton {
    BOOL byName = _list.sortByName;
    /* the sheet shows the current order, the direct toggle shows the next one */
    if (_apple) {
        [_sortButton setImage:ExteriaTintedAssetImage(@"apple-list-sort", 30, ExteriaColorTitle()) forState:UIControlStateNormal];
        _sortButton.accessibilityLabel = NSLocalizedString(@"contacts.sort", nil);
        _sortButton.accessibilityValue = NSLocalizedString(byName ? @"contacts.sort.name" : @"contacts.sort.time", nil);
        return;
    }
    ExteriaSymbol symbol = byName ? ExteriaSymbolClock : ExteriaSymbolPerson;
    [_sortButton setImage:ExteriaSymbolImage(symbol, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
    _sortButton.accessibilityLabel = NSLocalizedString(byName ? @"contacts.sort.totime" : @"contacts.sort.toname", nil);
}

- (void)configureBar {
    _sortButton = [ExteriaContactsBarButton(ExteriaSymbolClock, self, @selector(sortTapped)) retain];
    UIButton *addButton = ExteriaContactsBarButton(ExteriaSymbolPlusCircle, self, @selector(addTapped));
    addButton.accessibilityLabel = NSLocalizedString(@"contacts.add", nil);
    if (_apple) {
        [addButton setImage:ExteriaTintedAssetImage(@"apple-list-add", 30, ExteriaColorTitle()) forState:UIControlStateNormal];
        ExteriaAppleSurface(addButton, BUTTON_SIDE / 2);
        ExteriaAppleSurface(_sortButton, BUTTON_SIDE / 2);
        self.barAccessory = addButton;
        [self.view addSubview:_sortButton];
    } else {
        UIButton *searchButton = ExteriaContactsBarButton(ExteriaSymbolMagnifier, self, @selector(searchTapped));
        searchButton.accessibilityLabel = NSLocalizedString(@"contacts.search", nil);
        UIView *accessory = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 3 * BUTTON_SIDE, BUTTON_SIDE)] autorelease];
        addButton.frame = CGRectMake(0, 0, BUTTON_SIDE, BUTTON_SIDE);
        searchButton.frame = CGRectMake(BUTTON_SIDE, 0, BUTTON_SIDE, BUTTON_SIDE);
        _sortButton.frame = CGRectMake(2 * BUTTON_SIDE, 0, BUTTON_SIDE, BUTTON_SIDE);
        [accessory addSubview:addButton];
        [accessory addSubview:searchButton];
        [accessory addSubview:_sortButton];
        self.barAccessory = accessory;
    }
    [self refreshSortButton];
}

- (void)createGroup {
    [_creationMenu askNameForMegagroup:YES];
}

- (void)createChannel {
    [_creationMenu askNameForMegagroup:NO];
}

- (void)addCreationActionsToHeader:(UIView *)header {
    NSString *titles[] = {@"menu.group", @"contacts.add", @"menu.channel"};
    NSString *icons[] = {@"apple-list-group", @"apple-list-contact", @"apple-list-channel"};
    SEL actions[] = {@selector(createGroup), @selector(addTapped), @selector(createChannel)};
    CGFloat row = 44;
    CGFloat width = header.bounds.size.width;
    _creationActions = [[UIView alloc] initWithFrame:CGRectMake(0, SEARCH_HEIGHT, width, row * 3)];
    _creationActions.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    for (NSUInteger i = 0; i < 3; ++i) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(0, i * row, width, row);
        button.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        button.contentEdgeInsets = UIEdgeInsetsMake(0, 20, 0, 16);
        button.titleEdgeInsets = UIEdgeInsetsMake(0, 15, 0, 0);
        button.titleLabel.font = ExteriaFontRegular(17);
        [button setImage:ExteriaTintedAssetImage(icons[i], 30, ExteriaColorAccent()) forState:UIControlStateNormal];
        [button setTitle:NSLocalizedString(titles[i], nil) forState:UIControlStateNormal];
        [button setTitleColor:ExteriaColorAccent() forState:UIControlStateNormal];
        [button setTitleColor:[ExteriaColorAccent() colorWithAlphaComponent:0.45] forState:UIControlStateHighlighted];
        [button addTarget:self action:actions[i] forControlEvents:UIControlEventTouchUpInside];
        CGFloat line = 1 / ExteriaScreenScale();
        UIView *separator = [[[UIView alloc] initWithFrame:CGRectMake(65, row - line, width - 65, line)] autorelease];
        separator.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        separator.userInteractionEnabled = NO;
        separator.backgroundColor = ExteriaColorHairline();
        [button addSubview:separator];
        [_creationActions addSubview:button];
    }
    [header addSubview:_creationActions];
    header.frame = CGRectMake(0, 0, width, CGRectGetMaxY(_creationActions.frame));
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (!_creationMenu) [self configureBar];
    UIView *header = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, SEARCH_HEIGHT)] autorelease];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    if (_apple) {
        _search = [[ExteriaSearchField fieldWithPlaceholder:NSLocalizedString(@"contacts.search", nil) height:36] retain];
    } else {
        _search = [[ExteriaContactsSearchField alloc] init];
        _search.backgroundColor = ExteriaColorField();
        _search.layer.cornerRadius = 18;
        _search.font = ExteriaFontRegular(16);
        _search.textColor = ExteriaColorTitle();
        _search.placeholder = NSLocalizedString(@"contacts.search", nil);
        _search.autocorrectionType = UITextAutocorrectionTypeNo;
        _search.clearButtonMode = UITextFieldViewModeWhileEditing;
        _search.leftView = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 36)] autorelease];
        _search.leftViewMode = UITextFieldViewModeAlways;
        _search.textAlignment = ExteriaTextAlignmentLeft;
        _search.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    }
    _search.frame = CGRectMake(16, 8, 288, 36);
    _search.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _search.returnKeyType = UIReturnKeySearch;
    _search.delegate = self;
    [_search addTarget:self action:@selector(queryChanged) forControlEvents:UIControlEventEditingChanged];
    [header addSubview:_search];
    if (_creationMenu) [self addCreationActionsToHeader:header];
    self.table.tableHeaderView = header;

    _footer = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 320, 56)];
    _footer.backgroundColor = [UIColor clearColor];
    _footer.textColor = ExteriaColorSecondary();
    _footer.font = ExteriaFontRegular(14);
    _footer.textAlignment = ExteriaTextAlignmentCenter;
    _footer.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.table.tableFooterView = _footer;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_apple || !_sortButton) return;
    CGRect frame = self.barAccessory.frame;
    frame.origin.x = CGRectGetMinX(self.table.frame) + 8;
    _sortButton.frame = frame;
}

/* the number first, then the name: two short questions, since the system alert has one field */
- (void)addTapped {
    ExteriaWeakReference *me = [ExteriaWeakReference referenceTo:self];
    ExteriaPromptText(NSLocalizedString(@"contacts.add.phone", nil), nil, @"+", NSLocalizedString(@"contacts.add.phone.hint", nil), ^(NSString *text) {
        NSString *phone = [[text componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" -()"]] componentsJoinedByString:@""];
        if (!phone.length || [phone isEqualToString:@"+"]) return;
        ExteriaPromptText(NSLocalizedString(@"contacts.add.name", nil), nil, @"", NSLocalizedString(@"profile.contact.placeholder", nil), ^(NSString *name) {
            ExteriaContactsController *controller = me.target;
            NSString *full = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (!controller || !full.length) return;
            NSRange space = [full rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]];
            NSString *first = space.location == NSNotFound ? full : [full substringToIndex:space.location];
            NSString *last = space.location == NSNotFound ? @"" : [[full substringFromIndex:space.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            [controller retain];
            [controller.session addContactPhone:phone firstName:first lastName:last completion:^(BOOL found, NSString *errorName) {
                [controller autorelease];
                if (errorName) {
                    NSLog(@"exteria: the contact was not added: %@", errorName);
                    ExteriaShowNotice(nil, NSLocalizedString(@"contacts.add.error", nil));
                    return;
                }
                if (!found) {
                    ExteriaShowNotice(nil, NSLocalizedString(@"contacts.add.notfound", nil));
                    return;
                }
                [controller reloadDiscardingRunning];
            }];
        });
    });
}

- (void)searchTapped {
    [self.table setContentOffset:CGPointZero animated:YES];
    if ([_search becomeFirstResponder]) return;
    /* a refused focus left the button looking dead; the log names what stood in the way */
    NSLog(@"exteria: the contact search did not take focus: window %@, key window %@, field hidden %d, alpha %.2f, enabled %d",
          _search.window, [[UIApplication sharedApplication] keyWindow], (int)_search.hidden, _search.alpha, (int)_search.enabled);
}

- (void)sortTapped {
    if (!_apple) {
        [self applySortByName:!_list.sortByName];
        return;
    }
    [_search resignFirstResponder];
    NSArray *options = [NSArray arrayWithObjects:NSLocalizedString(@"contacts.sort.time", nil),
                        NSLocalizedString(@"contacts.sort.name", nil), nil];
    ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
    [ExteriaSheet presentInView:self.view.window ?: self.view title:NSLocalizedString(@"contacts.sort", nil)
                       message:[options objectAtIndex:_list.sortByName ? 1 : 0] options:options destructive:nil
                   cancelTitle:NSLocalizedString(@"notice.cancel", nil) handler:^(NSUInteger index) {
        ExteriaContactsController *controller = weak.target;
        if (index < options.count) [controller applySortByName:index == 1];
    }];
}

- (void)applySortByName:(BOOL)byName {
    if (_list.sortByName == byName) return;
    _list.sortByName = byName;
    [ExteriaContactList storeSortByName:_list.sortByName];
    [self refreshSortButton];
    [self reloadTable];
    if (_list.count) [self.table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

- (void)queryChanged {
    _list.query = _search.text;
    BOOL searching = _list.query.length > 0;
    if (_creationActions && _creationActions.hidden != searching) {
        _creationActions.hidden = searching;
        UIView *header = self.table.tableHeaderView;
        CGRect frame = header.frame;
        frame.size.height = searching ? SEARCH_HEIGHT : CGRectGetMaxY(_creationActions.frame);
        header.frame = frame;
        self.table.tableHeaderView = header;
        [self.view setNeedsLayout];
    }
    [self reloadTable];
}

- (void)textFieldDidBeginEditing:(UITextField *)field {
    field.textAlignment = ExteriaTextAlignmentLeft;
}

- (void)textFieldDidEndEditing:(UITextField *)field {
    if (!field.text.length) field.textAlignment = ExteriaTextAlignmentCenter;
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return NO;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [super scrollViewWillBeginDragging:scrollView];
    [_search resignFirstResponder];
}

#pragma mark list

- (void)loadItemsWithCompletion:(ExteriaListCompletion)completion {
    [self.session loadContacts:completion];
}

- (void)didReceiveItems:(NSArray *)items {
    _list.people = items;
    /* the statuses of the contacts are fetched once for the whole list, and the rows on screen are drawn again as the pictures land */
    NSMutableArray *documents = [NSMutableArray array];
    for (ExteriaPerson *person in items) if (person.emojiStatus) [documents addObject:[NSNumber numberWithLongLong:person.emojiStatus]];
    ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:self];
    ExteriaLoadBadgePictures(documents, self.session, _media, ^{
        ExteriaContactsController *controller = weak.target;
        if (controller) ExteriaRedrawVisibleRows(controller.table);
    });
}

/* the screen is empty when the account has no contacts; a search that finds nobody leaves the field where it is and says so under it */
- (NSInteger)itemCount {
    return (NSInteger)_list.people.count;
}

- (NSString *)emptyText {
    return NSLocalizedString(@"contacts.empty", nil);
}

- (void)reloadTable {
    [super reloadTable];
    BOOL searching = [_list.query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length > 0;
    _footer.text = _list.count || !searching ? [NSString stringWithFormat:NSLocalizedString(@"contacts.count", nil), (unsigned long)_list.count] : NSLocalizedString(@"chats.nothing", nil);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return (NSInteger)_list.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    return (NSInteger)[(NSArray *)[_list.sections objectAtIndex:(NSUInteger)section] count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    (void)indexPath;
    return [ExteriaPersonCell rowHeight];
}

/* a gray strip with the letter, which stays at the top while its people scroll under it; the list by time has none */
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    (void)tableView;
    return [[_list.titles objectAtIndex:(NSUInteger)section] isKindOfClass:[NSString class]] ? HEADER_HEIGHT : 0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    id title = [_list.titles objectAtIndex:(NSUInteger)section];
    if (![title isKindOfClass:[NSString class]]) return nil;
    UIView *strip = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, HEADER_HEIGHT)] autorelease];
    strip.backgroundColor = [ExteriaColorField() colorWithAlphaComponent:0.96f];
    UILabel *label = [[[UILabel alloc] initWithFrame:CGRectMake(20, 0, tableView.bounds.size.width - 40, HEADER_HEIGHT)] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = ExteriaColorAccent();
    label.font = ExteriaFontSemibold(14);
    label.text = title;
    [strip addSubview:label];
    return strip;
}

/* the letters at the right edge, which jump to a section; there is nothing to jump to by time or while the list is narrowed by a search */
- (NSArray *)sectionIndexTitlesForTableView:(UITableView *)tableView {
    (void)tableView;
    if (!_list.sortByName || _list.query.length || _list.titles.count < 2) return nil;
    return _list.titles;
}

- (NSInteger)tableView:(UITableView *)tableView sectionForSectionIndexTitle:(NSString *)title atIndex:(NSInteger)index {
    (void)tableView;
    (void)title;
    return index;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"person";
    ExteriaPersonCell *cell = (ExteriaPersonCell *)[tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) cell = [[[ExteriaPersonCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier] autorelease];
    ExteriaPerson *person = [_list personAtIndexPath:indexPath];
    BOOL online = person.presence == EXTERIA_PRESENCE_ONLINE;
    cell.developer = ExteriaPersonIsDeveloper(person);
    cell.premium = person.premium;
    cell.emojiStatus = person.emojiStatus;
    cell.mutual = person.mutual;
    [cell configureWithName:person.name initials:person.initials seed:(NSUInteger)(person.userId % 1000003)
                   subtitle:person.bot ? NSLocalizedString(@"seen.bot", nil) : ExteriaLastSeenText(person.presence, person.seen)
              subtitleColor:online ? ExteriaColorAccent() : nil
                   trailing:nil symbol:ExteriaSymbolChevronRight showsSymbol:NO nameColor:nil
                      photo:person.photo avatars:self.avatars];
    cell.avatarDeleted = person.deleted;
    return cell;
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    (void)table;
    return [_list personAtIndexPath:path].accessHash != 0;
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    (void)table;
    if (style == UITableViewCellEditingStyleDelete) ExteriaConfirmDeleteContact(self.session, [_list personAtIndexPath:path], nil);
}

/* a contact opens into its chat; one that has no access hash yet cannot be written to from here */
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [_search resignFirstResponder];
    ExteriaDialog *dialog = [ExteriaDialog dialogWithPerson:[_list personAtIndexPath:indexPath]];
    if (!dialog) {
        Class alertClass = ExteriaAlertClass();
        id alert = [[alertClass alloc] initWithTitle:nil message:NSLocalizedString(@"contacts.nochat", nil) delegate:nil
                                   cancelButtonTitle:NSLocalizedString(@"notice.ok", nil) otherButtonTitles:nil];
        [alert show];
        [alert release];
        return;
    }
    ExteriaChatController *chat = [[[ExteriaChatController alloc] initWithSession:self.session dialog:dialog avatars:self.avatars
                                                                           media:_media stickers:_stickerLibrary] autorelease];
    if (_creationMenu && self.navigationController.topViewController == self && !ExteriaIsPad()) {
        NSMutableArray *stack = [NSMutableArray arrayWithArray:self.navigationController.viewControllers];
        [stack replaceObjectAtIndex:stack.count - 1 withObject:chat];
        [self.navigationController setViewControllers:stack animated:YES];
    } else {
        [self.navigationController pushViewController:chat animated:YES];
    }
}

@end
