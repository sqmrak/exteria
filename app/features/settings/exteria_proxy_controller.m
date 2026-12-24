#import "exteria_proxy_controller.h"

#import "exteria_alert.h"
#import "exteria_gift_screen.h"
#import "exteria_proxy_settings.h"
#import "exteria_sheet.h"
#import "exteria_weak_reference.h"
#include "exteria_bytes.h"

@interface ExteriaProxyController () {
    ExteriaWeakReference *_weak;
    NSUInteger _routeRevision;
    BOOL _checking;
    NSString *_resultKey;
}
@end

@implementation ExteriaProxyController

- (id)init {
    self = [super init];
    if (!self) return nil;
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.pageTitle = NSLocalizedString(@"proxy.title", nil);
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_weak clear];
    [_weak release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(routeChanged) name:ExteriaProxyDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(routeChanged) name:ExteriaShiroStateDidChangeNotification object:nil];
    [self rebuild];
}

- (void)routeChanged {
    ++_routeRevision;
    _resultKey = nil;
    ExteriaWeakReference *weak = _weak;
    dispatch_async(dispatch_get_main_queue(), ^{ [(ExteriaProxyController *)weak.target rebuild]; });
}

- (void)themeDidChange {
    [self rebuild];
}

- (UIViewController *)controllerAfterThemeChange {
    return [[[ExteriaProxyController alloc] init] autorelease];
}

- (void)checkWebSocket {
    if (_checking) return;
    _checking = YES;
    _resultKey = nil;
    [self rebuild];
    NSUInteger revision = _routeRevision;
    ExteriaShiro *shiro = ExteriaShiroActive();
    ExteriaWeakReference *weak = _weak;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        exteria_status status = ExteriaTelegramWSProbe(shiro);
        dispatch_async(dispatch_get_main_queue(), ^{
            ExteriaProxyController *page = weak.target;
            if (!page) return;
            page->_checking = NO;
            if (page->_routeRevision == revision) {
                switch (status) {
                case EXTERIA_OK: page->_resultKey = @"proxy.ws.test.ok"; break;
                case EXTERIA_E_SECURITY: page->_resultKey = @"proxy.ws.test.security"; break;
                case EXTERIA_E_STATE: break;
                default: page->_resultKey = @"proxy.ws.test.failed"; break;
                }
            }
            [page rebuild];
        });
        [pool drain];
    });
}

- (ExteriaSettingsSection *)webSocketSectionWithProxy:(BOOL)proxyEnabled readable:(BOOL)readable {
    BOOL enabled = ExteriaTelegramWSEnabled();
    BOOL shiro = ExteriaShiroActive().enabled;
    BOOL relay = ExteriaTelegramWSCloudflare();
    BOOL tls = ExteriaTelegramWSRelayTLS();
    NSString *state = relay ? (tls ? @"proxy.ws.route.cf443" : @"proxy.ws.route.cf80") : @"proxy.ws.route.wss";
    if (!enabled) state = @"proxy.ws.route.off";
    else if (!readable) state = @"proxy.ws.route.unknown";
    else if (proxyEnabled) state = @"proxy.ws.route.link";
    else if (shiro) state = @"proxy.ws.route.shiro";

    NSMutableArray *rows = [NSMutableArray arrayWithObject:[ExteriaSettingsRow
        switchRowWithSymbol:ExteriaSymbolGlobe tone:ExteriaSettingsToneCyan title:@"TG WS Proxy"
        subtitle:NSLocalizedString(state, nil) on:enabled toggle:^(BOOL on) {
            ExteriaTelegramWSSetEnabled(on);
        }]];
    if (enabled) {
        [rows addObject:[ExteriaSettingsRow switchRowWithTitle:@"Cloudflare (ByeByeDPI)"
            subtitle:nil on:relay toggle:^(BOOL on) {
                ExteriaTelegramWSSetCloudflare(on);
            }]];
        if (relay) {
            [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"proxy.ws.tls", nil)
                subtitle:nil on:tls toggle:^(BOOL on) {
                    ExteriaTelegramWSSetRelayTLS(on);
                }]];
        }
        [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"proxy.ws.fallback", nil)
            subtitle:nil on:ExteriaTelegramWSTCPFallback() toggle:^(BOOL on) {
                ExteriaTelegramWSSetTCPFallback(on);
            }]];
    }
    if (enabled && readable && !proxyEnabled && !shiro) {
        NSString *result = _checking ? @"proxy.ws.test.running" : _resultKey;
        ExteriaWeakReference *weak = _weak;
        void (^tap)(void) = nil;
        if (!_checking) tap = ^{ [(ExteriaProxyController *)weak.target checkWebSocket]; };
        [rows addObject:[ExteriaSettingsRow rowWithSymbol:ExteriaSymbolLink tone:ExteriaSettingsToneBlue
            title:NSLocalizedString(@"proxy.ws.test", nil) subtitle:result ? NSLocalizedString(result, nil) : nil value:nil tap:tap]];
    }
    NSString *footer = relay ? (tls ? @"proxy.ws.info.cf443" : @"proxy.ws.info.cf80") : @"proxy.ws.info";
    return [ExteriaSettingsSection sectionWithHeader:nil footer:NSLocalizedString(footer, nil) rows:rows];
}

- (void)rebuild {
    ExteriaWeakReference *weak = _weak;
    NSMutableArray *sections = [NSMutableArray array];
    exteria_proxy proxy;
    BOOL proxyEnabled = NO;
    exteria_status proxyStatus = ExteriaProxyRead(&proxy, &proxyEnabled);
    exteria_wipe(&proxy, sizeof(proxy));
    [sections addObject:[self webSocketSectionWithProxy:proxyEnabled readable:proxyStatus == EXTERIA_OK]];
    ExteriaSettingsRow *proxyToggle = [ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"proxy.current", nil)
        subtitle:ExteriaProxyDisplay() on:proxyEnabled toggle:^(BOOL on) {
            exteria_status status = ExteriaProxySetEnabled(on);
            if (status != EXTERIA_OK) {
                ExteriaGiftAlert(nil, NSLocalizedString(status == EXTERIA_E_NOTFOUND ? @"proxy.invalid" : @"proxy.savefailed", nil));
                [(ExteriaProxyController *)weak.target routeChanged];
            }
        }];
    if (proxyStatus != EXTERIA_OK) NSLog(@"exteria: proxy settings unavailable: %s", exteria_status_name(proxyStatus));
    ExteriaSettingsRow *proxyAdd = [ExteriaSettingsRow rowWithTitle:NSLocalizedString(@"proxy.add", nil) value:nil tap:^{
        ExteriaPromptText(NSLocalizedString(@"proxy.add", nil), nil, nil, NSLocalizedString(@"proxy.link.hint", nil), ^(NSString *text) {
            if (!text.length) return;
            exteria_status status = ExteriaProxyStoreLink([text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
            if (status != EXTERIA_OK) ExteriaGiftAlert(nil, NSLocalizedString(status == EXTERIA_E_LIMIT ? @"proxy.limit" : status == EXTERIA_E_STORAGE ? @"proxy.savefailed" : @"proxy.invalid", nil));
        });
    }];
    NSMutableArray *proxyRows = [NSMutableArray arrayWithObject:proxyToggle];
    NSArray *savedProxies = nil;
    exteria_status listStatus = ExteriaProxyList(&savedProxies);
    if (listStatus != EXTERIA_OK) {
        NSLog(@"exteria: saved proxies unavailable: %s", exteria_status_name(listStatus));
        [proxyRows addObject:[ExteriaSettingsRow rowWithTitle:NSLocalizedString(@"proxy.savefailed", nil) value:nil tap:nil]];
    }
    for (NSUInteger i = 0; i < savedProxies.count; ++i) {
        NSDictionary *entry = [savedProxies objectAtIndex:i];
        NSString *address = [entry objectForKey:@"address"];
        BOOL selected = [[entry objectForKey:@"selected"] boolValue];
        [proxyRows addObject:[ExteriaSettingsRow checkRowWithTitle:address subtitle:nil checked:selected tap:^{
            ExteriaProxyController *page = weak.target;
            if (!page) return;
            ExteriaSettingsChoose(page, address, [NSArray arrayWithObjects:NSLocalizedString(@"proxy.select", nil), NSLocalizedString(@"proxy.remove", nil), nil], ^(NSUInteger action) {
                exteria_status status = action == 0 ? ExteriaProxySelect(i) : ExteriaProxyRemove(i);
                if (status != EXTERIA_OK) ExteriaGiftAlert(nil, NSLocalizedString(@"proxy.savefailed", nil));
            });
        }]];
    }
    [proxyRows addObject:proxyAdd];
    [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"proxy.links.header", nil) footer:NSLocalizedString(@"proxy.info", nil) rows:proxyRows]];

    self.sections = sections;
    [self reloadSettings];
}

@end
