#import "exteria_traffic_store.h"
#include "exteria_mt_traffic.h"
#import "exteria_proxy_settings.h"
#import "exteria_platform.h"

#import <Security/Security.h>
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "exteria_clock.h"
#include "exteria_https.h"
#include "exteria_tg_ws.h"
#include "exteria_session_file.h"
#include "exteria_bytes.h"

NSString *const ExteriaProxyDidChangeNotification = @"ExteriaProxyDidChange";
static NSString *const ExteriaProxyEnabledKey = @"exteria.proxy.enabled";
static NSString *const ExteriaProxyService = @"com.sqmrak.exteria.proxy";
#define PROXY_LIST_MAX 64
#define PROXY_DATA_MAX (256u * 1024u)

static NSDictionary *ExteriaProxyQuery(void) {
    return [NSDictionary dictionaryWithObjectsAndKeys:(id)kSecClassGenericPassword, (id)kSecClass,
            ExteriaProxyService, (id)kSecAttrService, @"selected", (id)kSecAttrAccount, nil];
}

static exteria_status ExteriaProxyDecode(NSString *text, exteria_proxy *proxy) {
    if (![text isKindOfClass:[NSString class]] || !text.length || !proxy) return EXTERIA_E_ARG;
    exteria_tg_link link;
    exteria_status status = exteria_tg_link_parse(text.UTF8String, &link);
    if (status == EXTERIA_OK) status = exteria_proxy_from_link(&link, proxy);
    exteria_wipe(&link, sizeof(link));
    return status;
}

static NSString *ExteriaProxyFilePath(void) {
    NSArray *roots = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    return [[[roots objectAtIndex:0] stringByAppendingPathComponent:@"Exteria"] stringByAppendingPathComponent:@"proxy-link"];
}

/* a jailbroken install without the keychain entitlement answers -34018, and other builds answer with other codes (a missing keychain, a refused access group, a read-only
   store): none of those gets better by asking again, so the private file takes the record. a locked device is the one answer that passes by itself, and the keychain
   keeps the record then, so it is an error and not a reason to start a second copy in the file */
static BOOL ExteriaProxyKeychainLocked(OSStatus result) {
    return result == errSecInteractionNotAllowed;
}

/* the jailbreak build may lack a keychain entitlement; the private file keeps the same complete record */
static exteria_status ExteriaProxyReadData(NSData **out, BOOL *fileBacked) {
    *out = nil;
    *fileBacked = NO;
    NSString *path = ExteriaProxyFilePath();
    NSError *error = nil;
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:&error];
    if (attributes) {
        if ([[attributes objectForKey:NSFileSize] unsignedLongLongValue] > PROXY_DATA_MAX) return EXTERIA_E_LIMIT;
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data) return EXTERIA_E_STORAGE;
        *out = data;
        *fileBacked = YES;
        return EXTERIA_OK;
    }
    if (error && !([error.domain isEqualToString:NSCocoaErrorDomain] && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError))) return EXTERIA_E_STORAGE;
    NSMutableDictionary *query = [NSMutableDictionary dictionaryWithDictionary:ExteriaProxyQuery()];
    [query setObject:(id)kCFBooleanTrue forKey:(id)kSecReturnData];
    CFTypeRef value = NULL;
    OSStatus result = SecItemCopyMatching((CFDictionaryRef)query, &value);
    if (result == errSecItemNotFound) return EXTERIA_E_NOTFOUND;
    if (result != errSecSuccess) {
        NSLog(@"exteria: proxy keychain read failed: %d", (int)result);
        return ExteriaProxyKeychainLocked(result) ? EXTERIA_E_STORAGE : EXTERIA_E_UNSUPPORTED;
    }
    NSData *data = [(NSData *)value autorelease];
    if (data.length > PROXY_DATA_MAX) return EXTERIA_E_LIMIT;
    *out = data;
    return EXTERIA_OK;
}

static exteria_status ExteriaProxyLoad(NSMutableArray **links, NSUInteger *selected, BOOL *fileBacked) {
    NSData *data = nil;
    *links = nil;
    *selected = 0;
    exteria_status status = ExteriaProxyReadData(&data, fileBacked);
    if (status != EXTERIA_OK) return status;
    NSString *legacy = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    exteria_proxy proxy;
    if (legacy && ExteriaProxyDecode(legacy, &proxy) == EXTERIA_OK) {
        exteria_wipe(&proxy, sizeof(proxy));
        *links = [NSMutableArray arrayWithObject:legacy];
        return EXTERIA_OK;
    }
    exteria_wipe(&proxy, sizeof(proxy));
    NSError *error = nil;
    id record = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:&error];
    if (![record isKindOfClass:[NSDictionary class]] || ![[record objectForKey:@"version"] isKindOfClass:[NSNumber class]] ||
        [[record objectForKey:@"version"] integerValue] != 1 || ![[record objectForKey:@"links"] isKindOfClass:[NSArray class]] ||
        ![[record objectForKey:@"selected"] isKindOfClass:[NSNumber class]]) return EXTERIA_E_MALFORMED;
    NSArray *saved = [record objectForKey:@"links"];
    long long index = [[record objectForKey:@"selected"] longLongValue];
    if (saved.count > PROXY_LIST_MAX || index < 0 || (saved.count ? (unsigned long long)index >= saved.count : index != 0)) return EXTERIA_E_MALFORMED;
    for (id text in saved) {
        status = ExteriaProxyDecode(text, &proxy);
        exteria_wipe(&proxy, sizeof(proxy));
        if (status != EXTERIA_OK) return EXTERIA_E_MALFORMED;
    }
    *links = [NSMutableArray arrayWithArray:saved];
    *selected = (NSUInteger)index;
    return EXTERIA_OK;
}

static BOOL ExteriaProxyWriteFile(NSData *data) {
    NSString *path = ExteriaProxyFilePath();
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:&error]) {
        NSLog(@"exteria: proxy directory could not be created: %@", error);
        return NO;
    }
    char *temporary = strdup([[path stringByAppendingString:@".XXXXXX"] fileSystemRepresentation]);
    if (!temporary) return NO;
    int fd = mkstemp(temporary);
    BOOL ok = fd >= 0;
    const uint8_t *bytes = data.bytes;
    size_t left = data.length;
    while (ok && left) {
        ssize_t written = write(fd, bytes, left);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) { ok = NO; break; }
        bytes += written;
        left -= (size_t)written;
    }
    if (fd >= 0 && close(fd) != 0) ok = NO;
    if (ok && rename(temporary, path.fileSystemRepresentation) != 0) ok = NO;
    if (!ok) { NSLog(@"exteria: proxy file could not be written: %s", strerror(errno)); unlink(temporary); }
    free(temporary);
    return ok;
}

static exteria_status ExteriaProxySave(NSArray *links, NSUInteger selected, BOOL fileBacked) {
    NSDictionary *record = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:1], @"version", links, @"links",
                            [NSNumber numberWithUnsignedInteger:selected], @"selected", nil];
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    if (!data || data.length > PROXY_DATA_MAX) return EXTERIA_E_STORAGE;
    if (fileBacked) return ExteriaProxyWriteFile(data) ? EXTERIA_OK : EXTERIA_E_STORAGE;
    NSDictionary *query = ExteriaProxyQuery();
    NSDictionary *update = [NSDictionary dictionaryWithObject:data forKey:(id)kSecValueData];
    OSStatus result = SecItemUpdate((CFDictionaryRef)query, (CFDictionaryRef)update);
    if (result == errSecItemNotFound) {
        NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:query];
        [item addEntriesFromDictionary:update];
        [item setObject:(id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly forKey:(id)kSecAttrAccessible];
        result = SecItemAdd((CFDictionaryRef)item, NULL);
    }
    if (result != errSecSuccess) {
        NSLog(@"exteria: proxy keychain write failed: %d", (int)result);
        if (!ExteriaProxyKeychainLocked(result) && ExteriaProxyWriteFile(data)) return EXTERIA_OK;
        return EXTERIA_E_STORAGE;
    }
    return EXTERIA_OK;
}

static exteria_status ExteriaProxyReadLocked(exteria_proxy *proxy) {
    NSMutableArray *links;
    NSUInteger selected;
    BOOL fileBacked;
    exteria_status status = ExteriaProxyLoad(&links, &selected, &fileBacked);
    if (status != EXTERIA_OK) return status;
    return links.count ? ExteriaProxyDecode([links objectAtIndex:selected], proxy) : EXTERIA_E_NOTFOUND;
}

exteria_status ExteriaProxyRead(exteria_proxy *proxy, BOOL *enabled) {
    if (!proxy || !enabled) return EXTERIA_E_ARG;
    memset(proxy, 0, sizeof(*proxy));
    @synchronized (ExteriaProxyService) {
        *enabled = [[NSUserDefaults standardUserDefaults] boolForKey:ExteriaProxyEnabledKey];
        return *enabled ? ExteriaProxyReadLocked(proxy) : EXTERIA_OK;
    }
}

exteria_status ExteriaProxyStoreLink(NSString *text) {
    exteria_proxy proxy;
    exteria_status status = ExteriaProxyDecode(text, &proxy);
    exteria_wipe(&proxy, sizeof(proxy));
    if (status != EXTERIA_OK) return status;
    @synchronized (ExteriaProxyService) {
        NSMutableArray *links;
        NSUInteger selected;
        BOOL fileBacked;
        status = ExteriaProxyLoad(&links, &selected, &fileBacked);
        if (status == EXTERIA_E_NOTFOUND || status == EXTERIA_E_UNSUPPORTED) {
            links = [NSMutableArray array];
            selected = 0;
            fileBacked = status == EXTERIA_E_UNSUPPORTED;
        } else if (status != EXTERIA_OK) return status;
        NSUInteger index = [links indexOfObject:text];
        if (index == NSNotFound) {
            if (links.count >= PROXY_LIST_MAX) return EXTERIA_E_LIMIT;
            [links addObject:text];
            index = links.count - 1;
        }
        status = ExteriaProxySave(links, index, fileBacked);
        if (status != EXTERIA_OK) return status;
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:ExteriaProxyEnabledKey];
        if (![[NSUserDefaults standardUserDefaults] synchronize]) return EXTERIA_E_STORAGE;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaProxyDidChangeNotification object:nil];
    return EXTERIA_OK;
}

exteria_status ExteriaProxyList(NSArray **entries) {
    if (!entries) return EXTERIA_E_ARG;
    *entries = nil;
    @synchronized (ExteriaProxyService) {
        NSMutableArray *links;
        NSUInteger selected;
        BOOL fileBacked;
        exteria_status status = ExteriaProxyLoad(&links, &selected, &fileBacked);
        if (status == EXTERIA_E_NOTFOUND || status == EXTERIA_E_UNSUPPORTED) { *entries = [NSArray array]; return EXTERIA_OK; }
        if (status != EXTERIA_OK) return status;
        NSMutableArray *list = [NSMutableArray arrayWithCapacity:links.count];
        for (NSUInteger i = 0; i < links.count; ++i) {
            exteria_proxy proxy;
            status = ExteriaProxyDecode([links objectAtIndex:i], &proxy);
            if (status != EXTERIA_OK) { exteria_wipe(&proxy, sizeof(proxy)); return status; }
            NSString *address = [NSString stringWithFormat:@"%s:%u (%@)", proxy.server, (unsigned)proxy.port, proxy.kind == EXTERIA_PROXY_MTPROTO ? @"MTProto" : @"SOCKS5"];
            exteria_wipe(&proxy, sizeof(proxy));
            [list addObject:[NSDictionary dictionaryWithObjectsAndKeys:address, @"address", [NSNumber numberWithBool:i == selected], @"selected", nil]];
        }
        *entries = list;
        return EXTERIA_OK;
    }
}

static exteria_status ExteriaProxyChange(NSUInteger index, BOOL remove) {
    @synchronized (ExteriaProxyService) {
        NSMutableArray *links;
        NSUInteger selected;
        BOOL fileBacked;
        exteria_status status = ExteriaProxyLoad(&links, &selected, &fileBacked);
        if (status != EXTERIA_OK) return status;
        if (index >= links.count) return EXTERIA_E_ARG;
        if (remove) {
            [links removeObjectAtIndex:index];
            if (index < selected) --selected;
            else if (selected >= links.count) selected = links.count ? links.count - 1 : 0;
        } else selected = index;
        status = ExteriaProxySave(links, selected, fileBacked);
        if (status != EXTERIA_OK) return status;
        if (!remove || !links.count) {
            [[NSUserDefaults standardUserDefaults] setBool:!remove forKey:ExteriaProxyEnabledKey];
            if (![[NSUserDefaults standardUserDefaults] synchronize]) return EXTERIA_E_STORAGE;
        }
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaProxyDidChangeNotification object:nil];
    return EXTERIA_OK;
}

exteria_status ExteriaProxySelect(NSUInteger index) { return ExteriaProxyChange(index, NO); }
exteria_status ExteriaProxyRemove(NSUInteger index) { return ExteriaProxyChange(index, YES); }

exteria_status ExteriaProxySetEnabled(BOOL enabled) {
    @synchronized (ExteriaProxyService) {
        if (enabled) {
            exteria_proxy proxy;
            exteria_status status = ExteriaProxyReadLocked(&proxy);
            exteria_wipe(&proxy, sizeof(proxy));
            if (status != EXTERIA_OK) return status;
        }
        [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:ExteriaProxyEnabledKey];
        if (![[NSUserDefaults standardUserDefaults] synchronize]) return EXTERIA_E_STORAGE;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaProxyDidChangeNotification object:nil];
    return EXTERIA_OK;
}

NSString *ExteriaProxyDisplay(void) {
    exteria_proxy proxy;
    BOOL enabled = NO;
    exteria_status status = ExteriaProxyRead(&proxy, &enabled);
    NSString *text = status == EXTERIA_OK && enabled ? [NSString stringWithFormat:@"%s:%u", proxy.server, (unsigned)proxy.port] : nil;
    exteria_wipe(&proxy, sizeof(proxy));
    return text;
}

static NSString *const TelegramWSEnabledKey = @"exteria.proxy.websocket.enabled";
static NSString *const TelegramWSFallbackKey = @"exteria.proxy.websocket.tcp";
static NSString *const TelegramWSCloudflareKey = @"exteria.proxy.websocket.cloudflare";
static NSString *const TelegramWSRelayTLSKey = @"exteria.proxy.websocket.cloudflare.tls";

static BOOL ProxyDefaultOn(NSString *key) {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return ![stored isKindOfClass:[NSNumber class]] || [stored boolValue];
}

static void ProxyStoreFlag(NSString *key, BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:key];
    ExteriaDefaultsSaveSoon();
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaProxyDidChangeNotification object:nil];
}

BOOL ExteriaTelegramWSEnabled(void) { return ProxyDefaultOn(TelegramWSEnabledKey); }
void ExteriaTelegramWSSetEnabled(BOOL enabled) { ProxyStoreFlag(TelegramWSEnabledKey, enabled); }
BOOL ExteriaTelegramWSCloudflare(void) { return [[NSUserDefaults standardUserDefaults] boolForKey:TelegramWSCloudflareKey]; }
void ExteriaTelegramWSSetCloudflare(BOOL enabled) { ProxyStoreFlag(TelegramWSCloudflareKey, enabled); }
BOOL ExteriaTelegramWSRelayTLS(void) { return ProxyDefaultOn(TelegramWSRelayTLSKey); }
void ExteriaTelegramWSSetRelayTLS(BOOL enabled) { ProxyStoreFlag(TelegramWSRelayTLSKey, enabled); }
BOOL ExteriaTelegramWSTCPFallback(void) { return ProxyDefaultOn(TelegramWSFallbackKey); }
void ExteriaTelegramWSSetTCPFallback(BOOL enabled) { ProxyStoreFlag(TelegramWSFallbackKey, enabled); }

static BOOL ShiroUsesOwnRoute(ExteriaShiro *shiro) {
    return shiro && shiro.route != ExteriaShiroRouteDirect;
}

static BOOL TelegramWSActive(ExteriaShiro *shiro) {
    return !ShiroUsesOwnRoute(shiro) && ExteriaTelegramWSEnabled() &&
           ![[NSUserDefaults standardUserDefaults] boolForKey:ExteriaProxyEnabledKey];
}

static BOOL TelegramGatewayUnavailable(exteria_status status) {
    return status == EXTERIA_E_TIMEOUT || status == EXTERIA_E_IO || status == EXTERIA_E_EOF ||
           status == EXTERIA_E_UNSUPPORTED || status == EXTERIA_E_NOTFOUND;
}

typedef struct {
    ExteriaShiro *shiro;
    exteria_mt_socket *socket;
    NSData *roots;
    int16_t dc;
    BOOL probe;
    BOOL tls;
} TelegramRelay;

static int TelegramTimeLeft(uint64_t deadline) {
    uint64_t now = exteria_system_clock.monotonic_ms(NULL);
    return now < deadline ? (int)(deadline - now) : 0;
}

/* a slow system resolver must not consume the whole connection budget */
typedef struct { char text[INET6_ADDRSTRLEN]; } TelegramAddress;

static TelegramAddress TelegramResolve(const char *host, int timeout) {
    TelegramAddress empty = {{0}};
    NSString *name = [NSString stringWithUTF8String:host];
    dispatch_group_t group = dispatch_group_create();
    if (!group) return empty;
    __block TelegramAddress result = {{0}};
    dispatch_group_async(group, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        struct addrinfo hints = {0}, *list = NULL;
        hints.ai_socktype = SOCK_STREAM;
        if (!getaddrinfo(name.UTF8String, NULL, &hints, &list)) {
            for (struct addrinfo *a = list; a; a = a->ai_next) {
                if (a->ai_family == AF_INET) {
                    if (inet_ntop(AF_INET, &((struct sockaddr_in *)a->ai_addr)->sin_addr, result.text, sizeof(result.text))) break;
                } else if (a->ai_family == AF_INET6 && !result.text[0]) {
                    inet_ntop(AF_INET6, &((struct sockaddr_in6 *)a->ai_addr)->sin6_addr, result.text, sizeof(result.text));
                }
            }
            freeaddrinfo(list);
        }
        [pool drain];
    });
    long timedOut = dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, (int64_t)timeout * NSEC_PER_MSEC));
    dispatch_release(group);
    return timedOut ? empty : result;
}

static TelegramAddress TelegramResolveHTTPS(const char *host, NSData *roots, int timeout) {
    TelegramAddress result = {{0}};
    if (!roots.length || timeout <= 0) return result;
    static const char *const headers[] = {"Accept: application/dns-json", NULL};
    char path[192];
    int n = snprintf(path, sizeof(path), "/dns-query?name=%s&type=A", host);
    if (n < 0 || (size_t)n >= sizeof(path)) return result;
    exteria_https_request request = {
        .host = "cloudflare-dns.com", .connect_ip = "1.1.1.1", .port = 443, .path = path, .headers = headers,
        .roots_pem = roots.bytes, .roots_len = roots.length, .timeout_ms = MIN(timeout, 1500), .max_response = 16384
    };
    exteria_https_response response = {0};
    if (exteria_https_get(&request, &response) == EXTERIA_OK && response.status == 200) {
        NSData *data = [NSData dataWithBytes:response.body length:response.body_len];
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        id answers = [json isKindOfClass:[NSDictionary class]] ? [json objectForKey:@"Answer"] : nil;
        if ([answers isKindOfClass:[NSArray class]]) for (id answer in answers) {
            if (![answer isKindOfClass:[NSDictionary class]]) continue;
            id value = [answer objectForKey:@"data"];
            struct in_addr address;
            if ([[answer objectForKey:@"type"] isEqual:[NSNumber numberWithInt:1]] &&
                [value isKindOfClass:[NSString class]] && inet_pton(AF_INET, [value UTF8String], &address) == 1 &&
                inet_ntop(AF_INET, &address, result.text, sizeof(result.text))) break;
        }
    }
    exteria_https_response_free(&response);
    return result;
}

static BOOL TelegramRelayActive(TelegramRelay *relay) {
    return TelegramWSActive(relay->shiro) && ExteriaTelegramWSCloudflare() &&
           relay->tls == ExteriaTelegramWSRelayTLS();
}

static exteria_status TelegramDialRelay(void *ctx, const exteria_ws_endpoint *candidate, int timeout, unsigned *retryAfter) {
    TelegramRelay *relay = ctx;
    if (!TelegramRelayActive(relay)) return EXTERIA_E_STATE;
    uint64_t deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout;
    exteria_ws_endpoint endpoint = *candidate;
    if (endpoint.tls_name) {
        endpoint.roots = relay->roots.bytes;
        endpoint.roots_len = relay->roots.length;
    }
    /* the system resolver may return a block page, keep the original Host and SNI on the DoH retry */
    exteria_status status = EXTERIA_E_IO;
    for (int attempt = 0; attempt < 2; ++attempt) {
        int left = TelegramTimeLeft(deadline);
        if (!left) return EXTERIA_E_TIMEOUT;
        if (!TelegramRelayActive(relay)) return EXTERIA_E_STATE;
        TelegramAddress address = attempt ? TelegramResolveHTTPS(candidate->host, relay->roots, left)
                                          : TelegramResolve(candidate->host, MIN(left, 1000));
        if (!TelegramRelayActive(relay)) return EXTERIA_E_STATE;
        left = TelegramTimeLeft(deadline);
        if (!left) return EXTERIA_E_TIMEOUT;
        if (!address.text[0]) continue;
        endpoint.address = address.text;
        status = exteria_mt_socket_upgrade(relay->socket, &endpoint, MIN(left, 4000), retryAfter);
        if (!TelegramGatewayUnavailable(status)) break;
    }
    if (status == EXTERIA_OK && relay->probe && TelegramRelayActive(relay)) {
        int left = TelegramTimeLeft(deadline);
        status = left ? exteria_tg_ws_probe(relay->socket, relay->dc, left) : EXTERIA_E_TIMEOUT;
    }
    if (!TelegramRelayActive(relay)) status = EXTERIA_E_STATE;
    if (status != EXTERIA_OK) exteria_mt_socket_close(relay->socket);
    return status;
}

static exteria_status OpenTelegramWebSocket(ExteriaShiro *shiro, exteria_mt_socket *socket, int32_t dc,
                                           BOOL media, int timeout, BOOL probe) {
    if (!TelegramWSActive(shiro)) return EXTERIA_E_STATE;
    exteria_traffic_set_cellular(ExteriaNetworkOnCellular());
    if (ExteriaTelegramWSCloudflare()) {
        static NSData *relayRoots;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSString *ca = [[NSBundle mainBundle] pathForResource:@"cacert" ofType:@"pem" inDirectory:@"python"];
            if (ca) relayRoots = [[NSData alloc] initWithContentsOfFile:ca];
        });
        TelegramRelay relay = {shiro, socket, relayRoots, (int16_t)(media ? -dc : dc), probe, ExteriaTelegramWSRelayTLS()};
        if (relay.tls && !relayRoots.length) return EXTERIA_E_SECURITY;
        return exteria_tg_ws_connect(dc, relay.tls, timeout, TelegramDialRelay, &relay);
    }
    NSString *path = [[NSBundle mainBundle] pathForResource:@"telegram-roots" ofType:@"pem"];
    NSData *roots = path ? [NSData dataWithContentsOfFile:path] : nil;
    if (!roots.length) {
        NSLog(@"exteria: Telegram WebSocket roots are missing");
        return EXTERIA_E_NOTFOUND;
    }
    const char *address = exteria_dc_host(dc);
    if (!address || timeout <= 0) return EXTERIA_E_ARG;
    /* keep the same cluster when retrying by address */
    char host[32];
    snprintf(host, sizeof(host), "kws%d%s.web.telegram.org", (int)dc, media ? "-1" : "");
    uint64_t deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout;
    exteria_status status = EXTERIA_E_IO;
    for (unsigned attempt = 0; attempt < 2; ++attempt) {
        if (!TelegramWSActive(shiro) || ExteriaTelegramWSCloudflare()) return EXTERIA_E_STATE;
        uint64_t now = exteria_system_clock.monotonic_ms(NULL);
        if (now >= deadline) return EXTERIA_E_TIMEOUT;
        int slice = (int)(deadline - now) / (int)(2 - attempt);
        status = exteria_mt_socket_connect_ws(socket, host, attempt ? address : NULL,
                                             443, roots.bytes, roots.length, slice > 0 ? slice : 1);
        if (status == EXTERIA_OK && (!TelegramWSActive(shiro) || ExteriaTelegramWSCloudflare())) {
            exteria_mt_socket_close(socket);
            return EXTERIA_E_STATE;
        }
        if (status == EXTERIA_OK && probe) {
            int left = TelegramTimeLeft(deadline);
            status = left ? exteria_tg_ws_probe(socket, (int16_t)dc, left) : EXTERIA_E_TIMEOUT;
            if (status != EXTERIA_OK) exteria_mt_socket_close(socket);
        }
        if (!TelegramGatewayUnavailable(status)) break;
    }
    return status;
}

exteria_status ExteriaTelegramWSProbe(ExteriaShiro *shiro) {
    exteria_proxy proxy;
    BOOL enabled = NO;
    exteria_status status = ExteriaProxyRead(&proxy, &enabled);
    exteria_wipe(&proxy, sizeof(proxy));
    if (status != EXTERIA_OK) return status;
    if (enabled || !ExteriaTelegramWSEnabled()) return EXTERIA_E_STATE;

    exteria_mt_socket socket;
    exteria_mt_socket_init(&socket);
    status = OpenTelegramWebSocket(shiro, &socket, 2, NO, 8000, YES);
    exteria_mt_socket_close(&socket);
    return status;
}

static exteria_status ConnectTelegram(ExteriaShiro *shiro, exteria_mt_socket *socket, const char *host, uint16_t port,
                                      int timeout, BOOL media, exteria_mt_client_config *config, BOOL *tunneled) {
    int32_t dc = config->dc_id;
    if (!ExteriaTelegramWSEnabled() || timeout <= 0 || config->is_test || dc < 1 || dc > 5 || ShiroUsesOwnRoute(shiro))
        return ExteriaShiroConnectSocket(shiro, socket, host, port, timeout, tunneled);

    BOOL fallback = ExteriaTelegramWSTCPFallback() && timeout > 1;
    uint64_t deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout;
    exteria_status status = OpenTelegramWebSocket(shiro, socket, dc, media, fallback ? timeout / 2 : timeout, NO);
    if (status == EXTERIA_OK) {
        if (tunneled) *tunneled = NO;
        config->obfuscation.enabled = 1;
        config->obfuscation.dc_id = (int16_t)(media ? -dc : dc);
        return EXTERIA_OK;
    }
    NSLog(@"exteria: Telegram WebSocket DC %d failed (%d)", (int)dc, status);
    if (!fallback || !TelegramGatewayUnavailable(status)) return status;
    if (!ExteriaTelegramWSTCPFallback() || !TelegramWSActive(shiro)) return EXTERIA_E_STATE;
    uint64_t now = exteria_system_clock.monotonic_ms(NULL);
    if (now >= deadline) return EXTERIA_E_TIMEOUT;
    return ExteriaShiroConnectSocket(shiro, socket, host, port, (int)(deadline - now), tunneled);
}

exteria_status ExteriaProxyConnect(ExteriaShiro *shiro, exteria_mt_socket *socket, const char *host, uint16_t port,
                                   int timeout, BOOL media, exteria_mt_client_config *config, BOOL *tunneled) {
    exteria_proxy proxy;
    BOOL enabled = NO;
    exteria_status status = ExteriaProxyRead(&proxy, &enabled);
    if (status != EXTERIA_OK) return status;
    config->transport = EXTERIA_MT_INTERMEDIATE;
    config->obfuscation.dc_id = (int16_t)config->dc_id;
    config->obfuscation.has_secret = 0;
    memset(config->obfuscation.secret, 0, sizeof(config->obfuscation.secret));
    if (!enabled) return ConnectTelegram(shiro, socket, host, port, timeout, media, config, tunneled);
    uint64_t deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout;
    status = ExteriaShiroConnectSocket(shiro, socket, proxy.server, proxy.port, timeout, tunneled);
    uint64_t now = exteria_system_clock.monotonic_ms(NULL);
    int left = now < deadline ? (int)(deadline - now) : 0;
    if (status == EXTERIA_OK && !left) { exteria_mt_socket_close(socket); status = EXTERIA_E_TIMEOUT; }
    if (status == EXTERIA_OK && proxy.kind == EXTERIA_PROXY_SOCKS5)
        status = exteria_mt_socket_negotiate_socks5(socket, proxy.user[0] ? proxy.user : NULL,
                    proxy.user[0] ? proxy.password : NULL, host, port, left);
    if (status == EXTERIA_OK && proxy.kind == EXTERIA_PROXY_MTPROTO) {
        if (proxy.tls_domain[0]) status = exteria_mt_socket_start_faketls(socket, proxy.secret, proxy.tls_domain, left);
        if (status == EXTERIA_OK) {
            config->transport = proxy.padded ? EXTERIA_MT_PADDED_INTERMEDIATE : EXTERIA_MT_INTERMEDIATE;
            config->obfuscation.has_secret = 1;
            memcpy(config->obfuscation.secret, proxy.secret, sizeof(proxy.secret));
        }
    }
    exteria_wipe(&proxy, sizeof(proxy));
    return status;
}
