#import "exteria_list_controller.h"
#import "exteria_media_cache.h"
#import "exteria_sticker_library.h"

@class ExteriaChatsMenu;
@class ExteriaPerson;

extern NSString *const ExteriaContactDeleted;
void ExteriaConfirmDeleteContact(ExteriaSession *session, ExteriaPerson *person, void (^deleted)(void));

/* the contact list, alphabetical, with the last seen line under each name */
@interface ExteriaContactsController : ExteriaListController

- (id)initWithSession:(ExteriaSession *)session creationMenu:(ExteriaChatsMenu *)menu;

/* what a chat opened from a contact needs for its pictures and its sticker panel */
@property (nonatomic, retain) ExteriaMediaCache *media;
@property (nonatomic, retain) ExteriaStickerLibrary *stickerLibrary;

@end
