#import "exteria_system_notifications.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#import <CoreFoundation/CoreFoundation.h>

#define INTERNAL_TAG @"SBInternalAppTag"
#define TAGS_KEY @"SBAppTags"
#define SHOW_INTERNAL_KEY @"SBShowInternalApps"
#define SPRINGBOARD_PREFS @"/var/mobile/Library/Preferences/com.apple.springboard.plist"
#define SWITCH_MARKER @"/var/mobile/Library/Preferences/.exteria-show-internal-apps"
/* ios 7 stopped using the internal tag for notification settings */
#define FIRST_UNSUPPORTED_CF 847.20

static void ExteriaSysNotifyFail(NSString *what, NSString *path) {
    fprintf(stderr, "exteria: %s: %s\n", what.UTF8String, path.UTF8String);
}

/* the plist at path with the changes of mutate, in the format it had and with its owner and mode, written beside it and renamed so a stop in the middle cannot leave half a file;
   mutate returns NO when nothing changed, and then the file is not touched */
static BOOL ExteriaSysNotifyEdit(NSString *path, BOOL (^mutate)(NSMutableDictionary *dictionary)) {
    struct stat info;
    if (lstat(path.fileSystemRepresentation, &info) != 0 || !S_ISREG(info.st_mode)) {
        ExteriaSysNotifyFail(@"cannot stat", path);
        return NO;
    }
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data.length) {
        ExteriaSysNotifyFail(@"cannot read", path);
        return NO;
    }
    CFPropertyListFormat format = 0;
    CFErrorRef error = NULL;
    id parsed = (id)CFPropertyListCreateWithData(kCFAllocatorDefault, (CFDataRef)data, kCFPropertyListMutableContainers, &format, &error);
    if (!parsed || ![parsed isKindOfClass:[NSMutableDictionary class]]) {
        if (error) CFRelease(error);
        if (parsed) CFRelease((CFTypeRef)parsed);
        ExteriaSysNotifyFail(@"not a property list dictionary", path);
        return NO;
    }
    NSMutableDictionary *dictionary = [(NSMutableDictionary *)parsed autorelease];
    if (!mutate(dictionary)) return YES;
    CFErrorRef writeError = NULL;
    NSData *out = [(NSData *)CFPropertyListCreateData(kCFAllocatorDefault, (CFPropertyListRef)dictionary, format, 0, &writeError) autorelease];
    if (!out.length) {
        if (writeError) CFRelease(writeError);
        ExteriaSysNotifyFail(@"cannot serialize", path);
        return NO;
    }
    /* dpkg runs as root in a directory writable by mobile. keep ownership changes on the open file */
    char *temporary = strdup([[path stringByAppendingString:@".XXXXXX"] fileSystemRepresentation]);
    if (!temporary) return NO;
    int fd = mkstemp(temporary);
    const uint8_t *bytes = out.bytes;
    size_t left = out.length;
    while (fd >= 0 && left) {
        ssize_t written = write(fd, bytes, left);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) break;
        bytes += written;
        left -= (size_t)written;
    }
    BOOL ok = fd >= 0 && !left && fchown(fd, info.st_uid, info.st_gid) == 0 && fchmod(fd, info.st_mode & 0777) == 0;
    if (fd >= 0 && close(fd) != 0) ok = NO;
    if (ok && rename(temporary, path.fileSystemRepresentation) != 0) ok = NO;
    if (!ok) {
        if (fd >= 0) unlink(temporary);
        ExteriaSysNotifyFail(@"cannot replace", path);
    }
    free(temporary);
    return ok;
}

BOOL ExteriaRestoreSpringBoard(void) {
    if (kCFCoreFoundationVersionNumber >= FIRST_UNSUPPORTED_CF) return YES;
    NSString *marker = SWITCH_MARKER;
    if (access(marker.fileSystemRepresentation, F_OK) != 0) {
        if (errno == ENOENT) return YES;
        ExteriaSysNotifyFail(@"cannot check", marker);
        return NO;
    }

    /* the updater of an older build tags the new bundle before it quits. clearing the switch first would hide exteria too */
    NSString *info = [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"Info.plist"];
    if (!ExteriaSysNotifyEdit(info, ^BOOL(NSMutableDictionary *dictionary) {
        id tags = [dictionary objectForKey:TAGS_KEY];
        if (![tags isKindOfClass:[NSArray class]] || ![tags containsObject:INTERNAL_TAG]) return NO;
        NSMutableArray *remaining = [[tags mutableCopy] autorelease];
        [remaining removeObject:INTERNAL_TAG];
        if (remaining.count) [dictionary setObject:remaining forKey:TAGS_KEY];
        else [dictionary removeObjectForKey:TAGS_KEY];
        return YES;
    })) return NO;

    BOOL ok = ExteriaSysNotifyEdit(SPRINGBOARD_PREFS, ^BOOL(NSMutableDictionary *dictionary) {
        if (![dictionary objectForKey:SHOW_INTERNAL_KEY]) return NO;
        [dictionary removeObjectForKey:SHOW_INTERNAL_KEY];
        return YES;
    });
    if (ok && unlink(marker.fileSystemRepresentation) != 0) {
        ExteriaSysNotifyFail(@"cannot remove", marker);
        return NO;
    }
    return ok;
}
