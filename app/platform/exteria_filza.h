#import <UIKit/UIKit.h>

BOOL ExteriaFilzaAvailable(void);
/* Filza can edit the file in place, so it gets a copy independent of the media cache */
void ExteriaOpenInFilza(NSURL *file, void (^completion)(BOOL opened));
