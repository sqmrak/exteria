#import "exteria_gift_screen.h"
#import "exteria_person.h"
#import "exteria_session_channels.h"

/* the same editor serves a personal link and a channel link */
@interface ExteriaProfileQrController : ExteriaGiftScreen

- (id)initWithSession:(ExteriaSession *)session person:(ExteriaPerson *)person avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media;
/* a channel or group; a channel with no link the account can see shows a line that says so in place of the code */
- (id)initWithSession:(ExteriaSession *)session channel:(ExteriaFullChannel *)channel avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media;

@end
