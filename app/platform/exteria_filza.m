#import "exteria_filza.h"

BOOL ExteriaFilzaAvailable(void) {
    return [[UIApplication sharedApplication] canOpenURL:[NSURL URLWithString:@"filza://view/"]];
}

void ExteriaOpenInFilza(NSURL *file, void (^completion)(BOOL)) {
    static BOOL preparing;
    if (preparing || !file.isFileURL || !file.lastPathComponent.length) {
        completion(NO);
        return;
    }
    preparing = YES;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSFileManager *manager = [NSFileManager defaultManager];
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"exteria-filza"];
        NSString *path = [folder stringByAppendingPathComponent:file.lastPathComponent];
        NSError *error = nil;
        BOOL ready = (![manager fileExistsAtPath:folder] || [manager removeItemAtPath:folder error:&error]) &&
                     [manager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:&error] &&
                     [manager copyItemAtPath:file.path toPath:path error:&error];
        NSURL *target = nil;
        if (ready) {
            NSString *escaped = [(NSString *)CFURLCopyPath((CFURLRef)[NSURL fileURLWithPath:path]) autorelease];
            if (escaped.length) target = [NSURL URLWithString:[@"filza://view" stringByAppendingString:escaped]];
        } else {
            NSLog(@"exteria: cannot prepare file for Filza: %@", error);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            preparing = NO;
            completion(target && [[UIApplication sharedApplication] openURL:target]);
        });
        [pool drain];
    });
}
