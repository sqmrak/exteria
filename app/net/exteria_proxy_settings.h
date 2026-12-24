#import <Foundation/Foundation.h>
#import "exteria_proxy.h"
#import "exteria_shiro.h"
#include "exteria_mt_client.h"

extern NSString *const ExteriaProxyDidChangeNotification;

/* the selected proxy is stored in the keychain; reads are safe on the link workers */
exteria_status ExteriaProxyRead(exteria_proxy *proxy, BOOL *enabled);
exteria_status ExteriaProxyStoreLink(NSString *link);
/* entries expose only the address and selection, never proxy credentials */
exteria_status ExteriaProxyList(NSArray **entries);
exteria_status ExteriaProxySelect(NSUInteger index);
exteria_status ExteriaProxyRemove(NSUInteger index);
exteria_status ExteriaProxySetEnabled(BOOL enabled);
NSString *ExteriaProxyDisplay(void);
BOOL ExteriaTelegramWSEnabled(void);
void ExteriaTelegramWSSetEnabled(BOOL enabled);
BOOL ExteriaTelegramWSCloudflare(void);
void ExteriaTelegramWSSetCloudflare(BOOL enabled);
BOOL ExteriaTelegramWSRelayTLS(void);
void ExteriaTelegramWSSetRelayTLS(BOOL enabled);
BOOL ExteriaTelegramWSTCPFallback(void);
void ExteriaTelegramWSSetTCPFallback(BOOL enabled);
exteria_status ExteriaTelegramWSProbe(ExteriaShiro *shiro);
exteria_status ExteriaProxyConnect(ExteriaShiro *shiro, exteria_mt_socket *socket, const char *host, uint16_t port,
                                   int timeout, BOOL media, exteria_mt_client_config *config, BOOL *tunneled);
