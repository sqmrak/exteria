#import "exteria_chats_menu.h"

#import "exteria_alert.h"
#import "exteria_alert_view.h"
#import "exteria_bookmarks_controller.h"
#import "exteria_chat_controller.h"
#import "exteria_chat_settings.h"
#import "exteria_shiro_controller.h"
#import "exteria_dialog.h"
#import "exteria_proxy_controller.h"
#import "exteria_person.h"
#import "exteria_popup_menu.h"
#import "exteria_session_channels.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"

@interface ExteriaChatsMenu () {
    ExteriaSession *_session;
    UIViewController *_host;
    ExteriaAvatarCache *_avatars;
    ExteriaMediaCache *_media;
    ExteriaStickerLibrary *_stickers;
    void (^_refresh)(void);
}
@end

@implementation ExteriaChatsMenu

- (id)initWithSession:(ExteriaSession *)session host:(UIViewController *)host avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media
             stickers:(ExteriaStickerLibrary *)stickers refresh:(void (^)(void))refresh {
    self = [super init];
    if (!self) return nil;
    _session = [session retain];
    _host = host;
    _avatars = [avatars retain];
    _media = [media retain];
    _stickers = [stickers retain];
    _refresh = [refresh copy];
    return self;
}

- (void)dealloc {
    [_session release];
    [_avatars release];
    [_media release];
    [_stickers release];
    [_refresh release];
    [super dealloc];
}

- (void)showFailureText:(NSString *)text {
    ExteriaShowNotice(nil, text);
}

- (void)showInView:(UIView *)view anchor:(CGPoint)anchor {
    BOOL dark = ExteriaThemeIsDark();
    NSArray *titles = [NSArray arrayWithObjects:NSLocalizedString(dark ? @"menu.day" : @"menu.night", nil), NSLocalizedString(@"menu.group", nil),
        NSLocalizedString(@"menu.channel", nil), NSLocalizedString(@"menu.saved", nil), NSLocalizedString(@"bookmarks.title", nil),
        NSLocalizedString(@"proxy.title", nil), nil];
    if (ExteriaThemeIsApple() && !ExteriaChatFlagGet(ExteriaChatFlagHideVpnButton))
        titles = [titles arrayByAddingObject:NSLocalizedString(@"shiro.button", nil)];
    ExteriaSymbol symbols[] = {dark ? ExteriaSymbolSun : ExteriaSymbolMoon, ExteriaSymbolPerson, ExteriaSymbolMegaphone, ExteriaSymbolBookmark, ExteriaSymbolStar, ExteriaSymbolLock, ExteriaSymbolGlobe};
    ExteriaPopupMenu *menu = [[[ExteriaPopupMenu alloc] initWithTitles:titles symbols:symbols handler:^(NSUInteger index) {
        switch (index) {
        case 0: [self toggleDayNight]; break;
        case 1: [self askNameForMegagroup:YES]; break;
        case 2: [self askNameForMegagroup:NO]; break;
        case 3: [self openSavedMessages]; break;
        case 4: [self openBookmarks]; break;
        case 5: [self openProxyList]; break;
        case 6: [ExteriaShiroController presentWithShiro:_session.shiro from:_host]; break;
        }
    }] autorelease];
    menu.opensFromLeft = ExteriaThemeIsApple();
    [menu showInView:view anchor:anchor];
}

- (void)openProxyList {
    [_host.navigationController pushViewController:[[[ExteriaProxyController alloc] init] autorelease] animated:YES];
}

- (void)openBookmarks {
    [_host.navigationController pushViewController:[[[ExteriaBookmarksController alloc] initWithSession:_session avatars:_avatars media:_media stickers:_stickers] autorelease] animated:YES];
}

- (void)toggleDayNight {
    ExteriaThemeStoreDark(!ExteriaThemeIsDark());
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaThemeDidChangeNotification object:nil];
}

- (void)askNameForMegagroup:(BOOL)megagroup {
    Class alertClass = ExteriaAlertClass();
    id alert = [[alertClass alloc] initWithTitle:NSLocalizedString(megagroup ? @"create.group.title" : @"create.channel.title", nil) message:nil delegate:self
                               cancelButtonTitle:NSLocalizedString(@"attach.cancel", nil) otherButtonTitles:NSLocalizedString(@"create.action", nil), nil];
    /* the plain text input style came with ios 5 */
    [alert setValue:[NSNumber numberWithInt:2] forKey:@"alertViewStyle"];
    [[alert textFieldAtIndex:0] setPlaceholder:NSLocalizedString(@"create.name", nil)];
    [alert setTag:megagroup ? 1 : 2];
    /* the alert keeps no reference to its delegate, so this object stays until its answer */
    [self retain];
    [alert show];
    [alert release];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) {
        [self autorelease];
        return;
    }
    NSString *name = [[[alertView textFieldAtIndex:0] text] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!name.length) {
        [self autorelease];
        return;
    }
    [_session createChannelTitled:name megagroup:alertView.tag == 1 completion:^(NSString *errorName) {
        if (errorName) [self showFailureText:[NSString stringWithFormat:NSLocalizedString(@"create.failed", nil), errorName]];
        else if (_refresh) _refresh();
        [self autorelease];
    }];
}

- (void)openSavedMessages {
    [self retain];
    [_session loadSelf:^(NSArray *items, NSString *errorName) {
        ExteriaPerson *person = [items count] ? [items objectAtIndex:0] : nil;
        ExteriaDialog *saved = person ? [ExteriaDialog savedMessagesWithPerson:person] : nil;
        if (!saved) {
            [self showFailureText:[errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                                         : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName ? errorName : @"?"]];
            [self autorelease];
            return;
        }
        ExteriaChatController *chat = [[[ExteriaChatController alloc] initWithSession:_session dialog:saved avatars:_avatars media:_media stickers:_stickers] autorelease];
        chat.hidesBottomBarWhenPushed = YES;
        chat.closeHandler = ^{ if (_refresh) _refresh(); };
        [_host.navigationController pushViewController:chat animated:YES];
        [self autorelease];
    }];
}

@end
