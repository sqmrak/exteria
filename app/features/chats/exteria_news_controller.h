#import "exteria_gift_screen.h"
#import "exteria_sticker_library.h"

@interface ExteriaNewsController : ExteriaGiftScreen <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, assign) CGFloat bottomInset;

- (id)initWithSession:(ExteriaSession *)session avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media stickers:(ExteriaStickerLibrary *)stickers;

@end
