#import "exteria_chat_settings.h"
#import "exteria_proximity.h"
#import "exteria_music_player.h"
#import "exteria_video_stage.h"

#include <unistd.h>

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

#import "exteria_audio_session.h"
#import "exteria_now_playing.h"

#include <stdio.h>

#include "exteria_voice.h"
#include "exteria_flac.h"
#import "exteria_remote_file.h"

@interface ExteriaFlacJob : NSObject {
@public
    volatile int cancelled;
}
@end
@implementation ExteriaFlacJob
@end

static int ExteriaFlacCancelled(void *context) {
    return __sync_val_compare_and_swap(&((ExteriaFlacJob *)context)->cancelled, 0, 0);
}

NSString *const ExteriaMusicPlayerDidChangeNotification = @"ExteriaMusicPlayerDidChange";
NSString *const ExteriaMusicPlayerDidTickNotification = @"ExteriaMusicPlayerDidTick";

#define TICK_SECONDS 0.5
#define SPEED_KEY @"exteria.music.speed"
#define SHUFFLE_KEY @"exteria.music.shuffle"
#define REPEAT_KEY @"exteria.music.repeat"
#define COVER_SIDE 300
/* an item that has not said ready or failed after this many ticks is given up on, so a stuck decoder does not spin forever */
#define READY_TICKS 30
/* back to the start of the song instead of the previous one when this far in */
#define RESTART_AFTER 3.0

/* the container of a file by its first bytes, nil when none is known. a name can say mp3 over an m4a, or say nothing, and AVPlayer of the newer systems refuses a file whose
   extension names another container than the one inside it (error -11828, "cannot open") */
static NSString *ExteriaSniffedAudioExtension(NSString *path) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *head = [handle readDataOfLength:12];
    [handle closeFile];
    if (head.length < 4) return nil;
    const unsigned char *b = head.bytes;
    if (!memcmp(b, "ID3", 3)) return @"mp3";
    if (head.length >= 8 && !memcmp(b + 4, "ftyp", 4)) return @"m4a";
    if (head.length >= 12 && !memcmp(b, "RIFF", 4) && !memcmp(b + 8, "WAVE", 4)) return @"wav";
    if (head.length >= 12 && !memcmp(b, "FORM", 4) && (!memcmp(b + 8, "AIFF", 4) || !memcmp(b + 8, "AIFC", 4))) return @"aiff";
    if (!memcmp(b, "caff", 4)) return @"caf";
    if (!memcmp(b, "#!AM", 4)) return @"amr";
    if (b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
        /* the layer bits are zero for the ADTS frames of AAC, and 1 to 3 for the frames of MPEG audio */
        if (((b[1] >> 1) & 3) == 0) return @"aac";
        if (((b[1] >> 1) & 3) != 1 || ((b[1] >> 3) & 3) != 1) return @"mp3";
    }
    return nil;
}

/* the container AVPlayer sniffs by the file's extension on old systems, and the cache names files by key only: what the bytes say first, then the name */
static NSString *ExteriaAudioExtension(ExteriaMedia *track, NSString *path) {
    NSString *sniffed = ExteriaSniffedAudioExtension(path);
    if (sniffed) return sniffed;
    NSString *name = track.name.pathExtension.lowercaseString;
    if (name.length && name.length <= 5) return name;
    return @"mp3";
}

NSString *ExteriaTrackTitle(ExteriaMedia *track) {
    if (track.kind == EXTERIA_PREVIEW_VOICE) return NSLocalizedString(@"preview.voice", nil);
    if (track.title.length) return track.title;
    NSString *name = [track.name stringByDeletingPathExtension];
    return name.length ? name : NSLocalizedString(@"preview.audio", nil);
}

NSString *ExteriaTrackPerformer(ExteriaMedia *track) {
    return track.performer ? track.performer : @"";
}

NSString *ExteriaSpeedText(float speed) {
    return speed >= 1.9f ? @"2\u00d7" : (speed >= 1.4f ? @"1.5\u00d7" : @"1\u00d7");
}

NSString *ExteriaTrackLine(ExteriaMedia *track) {
    NSString *performer = ExteriaTrackPerformer(track);
    return performer.length ? [NSString stringWithFormat:@"%@ - %@", performer, ExteriaTrackTitle(track)] : ExteriaTrackTitle(track);
}

/* sets the volume of a player. AVPlayer.volume exists from ios 7; before it the level goes through an audio mix on the item, which needs the audio track and so
   a ready item. NO when it could not be applied yet (an item that is not ready), so the caller tries again */
static BOOL ExteriaSetPlayerVolume(AVPlayer *player, AVPlayerItem *item, float volume) {
    if (volume < 0) volume = 0;
    if (volume > 1) volume = 1;
    if ([player respondsToSelector:NSSelectorFromString(@"setVolume:")]) {
        [player setValue:[NSNumber numberWithFloat:volume] forKey:@"volume"];
        return YES;
    }
    if (item.status != AVPlayerItemStatusReadyToPlay) return NO;
    NSArray *tracks = [item.asset tracksWithMediaType:AVMediaTypeAudio];
    if (!tracks.count) return NO;
    NSMutableArray *parameters = [NSMutableArray arrayWithCapacity:tracks.count];
    for (AVAssetTrack *track in tracks) {
        AVMutableAudioMixInputParameters *one = [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:track];
        [one setVolume:volume atTime:kCMTimeZero];
        [parameters addObject:one];
    }
    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    mix.inputParameters = parameters;
    item.audioMix = mix;
    return YES;
}

@interface ExteriaMusicGhost () {
    AVPlayer *_player;
    AVPlayerItem *_item;
    NSString *_directory;
    NSUInteger _playbackId;
    float _volume;
    BOOL _finished;
}
- (id)initWithPlayer:(AVPlayer *)player item:(AVPlayerItem *)item directory:(NSString *)directory playbackId:(NSUInteger)playbackId volume:(float)volume;
@end

@implementation ExteriaMusicGhost

@synthesize playbackId = _playbackId;

- (id)initWithPlayer:(AVPlayer *)player item:(AVPlayerItem *)item directory:(NSString *)directory playbackId:(NSUInteger)playbackId volume:(float)volume {
    self = [super init];
    if (!self) return nil;
    _player = [player retain];
    _item = [item retain];
    _directory = [directory copy];
    _playbackId = playbackId;
    _volume = volume;
    /* a song that reaches its end while it fades out has nothing left to play */
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(itemEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    return self;
}

- (void)dealloc {
    [self finish];
    [super dealloc];
}

- (void)itemEnded:(NSNotification *)note {
    (void)note;
    [self finish];
}

- (BOOL)playing {
    return !_finished && _player.rate > 0;
}

- (NSTimeInterval)position {
    if (_finished) return 0;
    NSTimeInterval seconds = CMTimeGetSeconds(_player.currentTime);
    return seconds == seconds && seconds > 0 ? seconds : 0;
}

- (NSTimeInterval)duration {
    if (_finished) return 0;
    NSTimeInterval seconds = CMTimeGetSeconds(_item.duration);
    return seconds == seconds && seconds > 0 ? seconds : 0;
}

- (void)setVolume:(float)volume {
    if (_finished) return;
    _volume = volume;
    ExteriaSetPlayerVolume(_player, _item, volume);
}

- (void)finish {
    if (_finished) return;
    _finished = YES;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    [_player pause];
    [_player release];
    _player = nil;
    [_item release];
    _item = nil;
    if (_directory) {
        [[NSFileManager defaultManager] removeItemAtPath:_directory error:NULL];
        [_directory release];
        _directory = nil;
    }
}

@end

@interface ExteriaMusicPlayer () {
    BOOL (^_voiceEndHandler)(ExteriaMedia *);
    BOOL (^_startRoute)(NSUInteger);
    BOOL (^_pauseRoute)(void);
    NSUInteger _playbackId;
    float _volume;
    /* the song that has just been started for a plugin stays silent until the run loop turns, by which time the plugin has set the volume it wants */
    BOOL _volumeHeld;
    BOOL _volumeStale;
    BOOL _bypassRoute;
    BOOL _inRoute;
    BOOL _slotFlip;
    ExteriaMedia *_track;
    NSArray *_queue;
    NSUInteger _index;
    ExteriaMediaCache *_media;
    ExteriaMusicState _state;
    ExteriaMusicFailure _failure;
    /* the system's own words for what went wrong, kept whole for the screen */
    NSString *_failureDetail;
    float _loadProgress;
    AVPlayer *_player;
    AVPlayerItem *_item;
    ExteriaFlacJob *_flacJob;
    NSString *_flacDirectory;
    NSTimer *_timer;
    NSUInteger _token;
    NSUInteger _pathRequest;
    NSUInteger _waitTicks;
    BOOL _listening;
    /* AVPlayer keeps answering the old time until a seek has landed, which sent every slider back to where the song was for a moment; the target is
       the position while the seek runs, and a newer seek or a new player makes an older answer void */
    BOOL _seeking;
    NSTimeInterval _seekTarget;
    NSUInteger _seekGeneration;
    BOOL _pausedForRecording;
    /* the phone is watched for the ear while a voice message plays, and the sound follows it: earpiece near, loudspeaker away */
    BOOL _watchingProximity;
    UIImage *_cover;
    float _speed;
    BOOL _shuffle;
    ExteriaMusicRepeat _repeat;
    /* the order the queue is walked in while shuffled: the indexes of the queue, made again when the queue or the shuffle changes or the list comes round */
    NSArray *_order;
    NSArray *_orderQueue;
}
@end

@implementation ExteriaMusicPlayer

@synthesize voiceEndHandler = _voiceEndHandler;
@synthesize startRoute = _startRoute;
@synthesize pauseRoute = _pauseRoute;
@synthesize playbackId = _playbackId;
@synthesize queueIndex = _index;
@synthesize track = _track;
@synthesize state = _state;
@synthesize failure = _failure;
@synthesize loadProgress = _loadProgress;
@synthesize queue = _queue;
@synthesize media = _media;
@synthesize cover = _cover;
@synthesize speed = _speed;
@synthesize shuffle = _shuffle;
@synthesize repeatMode = _repeat;

+ (ExteriaMusicPlayer *)sharedPlayer {
    static ExteriaMusicPlayer *player;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ player = [[ExteriaMusicPlayer alloc] init]; });
    return player;
}

- (id)init {
    self = [super init];
    if (!self) return nil;
    float saved = [[NSUserDefaults standardUserDefaults] floatForKey:SPEED_KEY];
    _speed = saved >= 1.9f ? 2.0f : (saved >= 1.4f ? 1.5f : 1.0f);
    _volume = 1.0f;
    _shuffle = [[NSUserDefaults standardUserDefaults] boolForKey:SHUFFLE_KEY];
    NSInteger repeat = [[NSUserDefaults standardUserDefaults] integerForKey:REPEAT_KEY];
    _repeat = repeat == ExteriaMusicRepeatList || repeat == ExteriaMusicRepeatSong ? (ExteriaMusicRepeat)repeat : ExteriaMusicRepeatOff;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(enteredBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    return self;
}

/* the speed rides on the player's rate, which a play call resets on some systems, so it is set after every play */
- (void)applyRate {
    if (_player && _state == ExteriaMusicStatePlaying) _player.rate = _speed;
}

- (void)toggleShuffle {
    _shuffle = !_shuffle;
    [[NSUserDefaults standardUserDefaults] setBool:_shuffle forKey:SHUFFLE_KEY];
    [self changed];
}

- (void)cycleRepeat {
    _repeat = _repeat == ExteriaMusicRepeatOff ? ExteriaMusicRepeatList : (_repeat == ExteriaMusicRepeatList ? ExteriaMusicRepeatSong : ExteriaMusicRepeatOff);
    [[NSUserDefaults standardUserDefaults] setInteger:_repeat forKey:REPEAT_KEY];
    [self changed];
}

/* the modes are for songs; a chain of voice notes of a chat goes one after the other whatever they are set to */
- (BOOL)modesApply {
    return _track.kind != EXTERIA_PREVIEW_VOICE && _queue.count > 1;
}

/* the walk through the queue while shuffled: a permutation that keeps the song that plays where it is in it, made again when the queue changes */
- (NSArray *)playOrder:(BOOL)fresh {
    if (!fresh && _order && _orderQueue == _queue && _order.count == _queue.count) return _order;
    NSUInteger count = _queue.count;
    NSMutableArray *order = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) [order addObject:[NSNumber numberWithUnsignedInteger:i]];
    for (NSUInteger i = count; i > 1; --i) [order exchangeObjectAtIndex:i - 1 withObjectAtIndex:arc4random_uniform((uint32_t)i)];
    /* the song that plays leads the walk, so the next one is a new one */
    NSUInteger at = [order indexOfObject:[NSNumber numberWithUnsignedInteger:_index]];
    if (at != NSNotFound && at != 0) [order exchangeObjectAtIndex:0 withObjectAtIndex:at];
    [_order release];
    _order = [order retain];
    [_orderQueue release];
    _orderQueue = [_queue retain];
    return _order;
}

/* the queue index step songs from the current one, NSNotFound past an end the repeat mode does not carry over */
- (NSUInteger)indexStepping:(NSInteger)step wrap:(BOOL)wrap {
    NSInteger count = (NSInteger)_queue.count;
    if (!count) return NSNotFound;
    if (![self modesApply] || !_shuffle) {
        NSInteger target = (NSInteger)_index + step;
        if (target >= 0 && target < count) return (NSUInteger)target;
        return wrap && _repeat == ExteriaMusicRepeatList && [self modesApply] ? (NSUInteger)((target + count) % count) : NSNotFound;
    }
    NSArray *order = [self playOrder:NO];
    NSInteger at = (NSInteger)[order indexOfObject:[NSNumber numberWithUnsignedInteger:_index]];
    NSInteger target = at + step;
    if (target < 0) return NSNotFound;
    if (target >= count) {
        if (!wrap || _repeat != ExteriaMusicRepeatList) return NSNotFound;
        /* the list comes round: a new walk, which starts with the song that just ended and so goes on from it */
        order = [self playOrder:YES];
        target = 1;
    }
    return [[order objectAtIndex:(NSUInteger)target] unsignedIntegerValue];
}

- (void)cycleSpeed {
    _speed = _speed < 1.4f ? 1.5f : (_speed < 1.9f ? 2.0f : 1.0f);
    [[NSUserDefaults standardUserDefaults] setFloat:_speed forKey:SPEED_KEY];
    [self applyRate];
    [self changed];
}

#pragma mark state

/* the lock screen follows the song; the elapsed time is set here and advances by itself at the rate until the next change */
- (void)refreshNowPlaying {
    if (!_track || _state == ExteriaMusicStateIdle || _state == ExteriaMusicStateFailed) {
        ExteriaNowPlayingClear();
        return;
    }
    ExteriaNowPlayingShow(ExteriaTrackTitle(_track), ExteriaTrackPerformer(_track), _cover, self.position, self.duration,
                          _state == ExteriaMusicStatePlaying ? _speed : 0);
}

- (void)changed {
    [self refreshNowPlaying];
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaMusicPlayerDidChangeNotification object:self];
}

- (void)setState:(ExteriaMusicState)state {
    _state = state;
    [self updateProximity];
    [self changed];
}

#pragma mark proximity

/* the sensor runs only while a voice message plays and the switch is on; a device without one (an iPad, an iPod) answers NO when it is asked to start */
- (void)updateProximity {
    BOOL want = _state == ExteriaMusicStatePlaying && _track.kind == EXTERIA_PREVIEW_VOICE && ExteriaChatRaiseToListen();
    if (want == _watchingProximity) return;
    if (want) {
        if (!ExteriaProximityStart()) return;
        _watchingProximity = YES;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(proximityChanged) name:ExteriaProximityDidChangeNotification object:nil];
        return;
    }
    _watchingProximity = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaProximityDidChangeNotification object:nil];
    ExteriaProximityStop();
    /* the next song takes the loudspeaker route itself when it starts; a message that was held to the ear has to be let go of by hand */
    if (_state == ExteriaMusicStatePaused) ExteriaAudioSessionBeginPlayback();
}

- (void)proximityChanged {
    if (!_watchingProximity || _state != ExteriaMusicStatePlaying) return;
    BOOL near = ExteriaProximityNear();
    BOOL routed = near ? ExteriaAudioSessionBeginEarpiece() : ExteriaAudioSessionBeginPlayback();
    /* a change of the category can stop the player; the message goes on from where it was */
    if (routed && _player.rate == 0) [_player play];
}

- (NSTimeInterval)position {
    if (!_player) return 0;
    if (_seeking) return _seekTarget;
    NSTimeInterval seconds = CMTimeGetSeconds(_player.currentTime);
    return seconds > 0 && seconds < 1e9 ? seconds : 0;
}

- (NSTimeInterval)duration {
    if (_item && _item.status == AVPlayerItemStatusReadyToPlay) {
        NSTimeInterval seconds = CMTimeGetSeconds(_item.duration);
        if (seconds > 0 && seconds < 1e9) return seconds;
    }
    return _track.duration;
}

- (BOOL)isCurrentTrack:(ExteriaMedia *)track {
    return track && (_track == track || [_track.file.key isEqualToString:track.file.key]);
}

#pragma mark audio session

- (void)observeInterruptions {
    if (_listening) return;
    NSString *name = ExteriaAudioConstant("AVAudioSessionInterruptionNotification");
    /* the notification came with ios 6; before it the song simply carries on after a call */
    if (!name) return;
    _listening = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(interrupted:) name:name object:nil];
}

/* a voice message stops when the app goes away, if the person asked for that; a song keeps playing, since it is what the background audio is for */
- (void)enteredBackground:(NSNotification *)note {
    (void)note;
    if (_track.kind == EXTERIA_PREVIEW_VOICE && ExteriaChatFlagGet(ExteriaChatFlagPauseVoiceOnMinimize)) [self pause];
}

- (void)interrupted:(NSNotification *)note {
    NSNumber *type = [note.userInfo objectForKey:@"AVAudioSessionInterruptionTypeKey"];
    if (type.integerValue == 1 && _state == ExteriaMusicStatePlaying) [self pause];
}

- (BOOL)takeAudioSession {
    if (!ExteriaAudioSessionBeginPlayback()) return NO;
    [self observeInterruptions];
    ExteriaRemoteControlsStart(self, @selector(remotePlay:), @selector(remotePause:), @selector(remoteToggle:), @selector(remoteNext:), @selector(remotePrevious:));
    return YES;
}

/* the lock screen's buttons; zero is "handled" for the command center */
- (NSInteger)remotePlay:(id)event {
    (void)event;
    if (_state == ExteriaMusicStatePaused) [self togglePause];
    return 0;
}

- (NSInteger)remotePause:(id)event {
    (void)event;
    [self pause];
    return 0;
}

- (NSInteger)remoteToggle:(id)event {
    (void)event;
    [self togglePause];
    return 0;
}

- (NSInteger)remoteNext:(id)event {
    (void)event;
    [self next];
    return 0;
}

- (NSInteger)remotePrevious:(id)event {
    (void)event;
    [self previous];
    return 0;
}

#pragma mark playing

- (void)stopTimer {
    [_timer invalidate];
    _timer = nil;
}

- (void)releasePlayer {
    if (_flacJob) {
        __sync_lock_test_and_set(&_flacJob->cancelled, 1);
        [_flacJob release];
        _flacJob = nil;
    }
    [self stopTimer];
    if (_item) [[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    [_player pause];
    [_player release];
    _player = nil;
    [_item release];
    _item = nil;
    if (_flacDirectory) {
        [[NSFileManager defaultManager] removeItemAtPath:_flacDirectory error:NULL];
        [_flacDirectory release];
        _flacDirectory = nil;
    }
    ++_seekGeneration;
    _seeking = NO;
}

- (void)fail:(NSString *)reason failure:(ExteriaMusicFailure)failure {
    NSLog(@"exteria: song %@ does not play: %@", _track.file.key, reason);
    [self releasePlayer];
    _failure = failure;
    [_failureDetail release];
    _failureDetail = [reason copy];
    [self setState:ExteriaMusicStateFailed];
}

/* the sentence of the failure and under it what the system reported, whole: the screens wrap it instead of cutting it, since the first words alone name no cause */
- (NSString *)failureText {
    NSString *base = [self failureSentence];
    return _failureDetail.length ? [NSString stringWithFormat:@"%@\n%@", base, _failureDetail] : base;
}

- (NSString *)failureSentence {
    switch (_failure) {
    case ExteriaMusicFailureDownload: return NSLocalizedString(@"music.failed.download", nil);
    case ExteriaMusicFailureOpen: return NSLocalizedString(@"music.failed.open", nil);
    case ExteriaMusicFailureAudio: return NSLocalizedString(@"music.failed.audio", nil);
    case ExteriaMusicFailureFormat: return NSLocalizedString(@"music.failed.format", nil);
    case ExteriaMusicFailureDamaged: return NSLocalizedString(@"music.failed.damaged", nil);
    case ExteriaMusicFailureNone: break;
    }
    return NSLocalizedString(@"music.failed", nil);
}

/* the link under the name given, in a folder that is emptied first; a video that is fragmented is written there in its plain form instead, which the player of an old
   system needs */
static NSURL *ExteriaLinkNamed(NSString *path, NSString *aliasName, NSString *slot, BOOL plainVideo) {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"exteria-" stringByAppendingString:slot]];
    [files removeItemAtPath:directory error:NULL];
    NSError *error = nil;
    if (![files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&error]) {
        NSLog(@"exteria: cannot make %@: %@", directory, error);
        return nil;
    }
    NSString *alias = [directory stringByAppendingPathComponent:aliasName];
    if (plainVideo && ExteriaWritePlainVideo(path, alias)) return [NSURL fileURLWithPath:alias];
    /* a hard link is the cached file itself, so the player never follows a link out of the temporary folder into the cache; the symbolic link stays for
       a volume that refuses the hard link */
    if (link(path.fileSystemRepresentation, alias.fileSystemRepresentation) == 0) return [NSURL fileURLWithPath:alias];
    if (![files createSymbolicLinkAtPath:alias withDestinationPath:path error:&error]) {
        NSLog(@"exteria: cannot link %@: %@", path, error);
        return nil;
    }
    return [NSURL fileURLWithPath:alias];
}

/* the work of a plain form is reading and writing the whole file on the thread that asked, so a file larger than this is only linked here, and the callers that can wait
   use ExteriaPlayableLinkAsync */
#define PLAYABLE_PLAIN_SYNC_BYTES (24ull * 1024 * 1024)

NSURL *ExteriaPlayableLink(NSString *path, NSString *extension, NSString *slot) {
    BOOL video = [extension isEqualToString:@"mp4"];
    NSDictionary *attributes = video ? [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] : nil;
    BOOL small = [attributes fileSize] <= PLAYABLE_PLAIN_SYNC_BYTES;
    return ExteriaLinkNamed(path, [@"file." stringByAppendingString:extension], slot, video && small);
}

void ExteriaPlayableLinkAsync(NSString *path, NSString *extension, NSString *slot, void (^completion)(NSURL *url)) {
    void (^done)(NSURL *) = [completion copy];
    NSString *from = [path copy], *type = [extension copy], *where = [slot copy];
    dispatch_async(ExteriaVideoStageQueue(), ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSURL *url = [ExteriaLinkNamed(from, [@"file." stringByAppendingString:type], where, [type isEqualToString:@"mp4"]) retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            done(url);
            [url release];
            [done release];
        });
        [from release];
        [type release];
        [where release];
        [pool drain];
    });
}

/* an inch short of what a file system takes: names are cut in the middle of the stem, never in the extension, since the extension tells the type */
#define LINK_NAME_BYTES_MAX 120

NSURL *ExteriaNamedLink(NSString *path, NSString *name, NSString *slot) {
    NSString *clean = [[name lastPathComponent] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    clean = [[clean componentsSeparatedByCharactersInSet:[NSCharacterSet controlCharacterSet]] componentsJoinedByString:@""];
    /* a name that begins with dots would be hidden, and one that is only dots is a directory entry */
    while ([clean hasPrefix:@"."]) clean = [clean substringFromIndex:1];
    if (!clean.length) clean = @"file";
    NSString *extension = [clean pathExtension];
    NSString *stem = [clean stringByDeletingPathExtension];
    while ([stem lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + (extension.length ? extension.length + 1 : 0) > LINK_NAME_BYTES_MAX && stem.length > 1) {
        stem = [stem substringToIndex:stem.length - 1];
    }
    NSString *alias = extension.length ? [stem stringByAppendingPathExtension:extension] : stem;
    NSURL *url = ExteriaLinkNamed(path, alias, slot, NO);
    if (!url) return nil;
    /* another app gets this file through the system and cannot follow a symbolic link out of our container, so Copy to and Open in did nothing; the link made when the
       hard link was refused is replaced by a copy */
    NSFileManager *files = [NSFileManager defaultManager];
    NSDictionary *attributes = [files attributesOfItemAtPath:url.path error:NULL];
    if ([[attributes fileType] isEqualToString:NSFileTypeSymbolicLink]) {
        NSError *error = nil;
        [files removeItemAtPath:url.path error:NULL];
        if (![files copyItemAtPath:path toPath:url.path error:&error]) {
            NSLog(@"exteria: cannot copy %@ for another app: %@", path, error);
            return nil;
        }
    }
    return url;
}

/* a voice note is Ogg Opus, which no system here plays; the decoder writes the samples as they come, so the
   recording is never held as samples */
typedef struct {
    FILE *file;
    size_t samples;
} ExteriaWavTarget;

static int ExteriaWavWrite(void *ctx, const int16_t *samples, size_t count) {
    ExteriaWavTarget *target = ctx;
    if (fwrite(samples, sizeof(int16_t), count, target->file) != count) return 1;
    target->samples += count;
    return 0;
}

/* writes the WAV and returns its path, nil on failure with the reason in error */
static NSString *ExteriaDecodeVoice(NSString *path, NSData *ogg, NSString **error) {
    NSError *readError = nil;
    if (!ogg) ogg = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:&readError];
    if (!ogg) {
        *error = [readError description];
        return nil;
    }
    NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:@"exteria-voice"];
    NSFileManager *files = [NSFileManager defaultManager];
    [files removeItemAtPath:directory error:NULL];
    if (![files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&readError]) {
        *error = [readError description];
        return nil;
    }
    NSString *wav = [directory stringByAppendingPathComponent:@"note.wav"];
    FILE *file = fopen(wav.fileSystemRepresentation, "wb");
    if (!file) {
        *error = @"cannot create the wav file";
        return nil;
    }
    uint8_t header[44];
    ExteriaWavTarget target = {file, 0};
    memset(header, 0, sizeof(header));
    BOOL written = fwrite(header, 1, sizeof(header), file) == sizeof(header);
    exteria_status status = written ? exteria_voice_decode(ogg.bytes, ogg.length, ExteriaWavWrite, &target, &target.samples) : EXTERIA_E_IO;
    if (status == EXTERIA_OK) {
        exteria_wav_header(EXTERIA_VOICE_RATE, target.samples, header);
        written = fseek(file, 0, SEEK_SET) == 0 && fwrite(header, 1, sizeof(header), file) == sizeof(header);
    }
    BOOL closed = fclose(file) == 0;
    if (status != EXTERIA_OK || !written || !closed) {
        *error = [NSString stringWithFormat:@"decode: %s", exteria_status_name(status)];
        [files removeItemAtPath:directory error:NULL];
        return nil;
    }
    return wav;
}

- (void)playItemAtURL:(NSURL *)url {
    if (!url) {
        [self fail:@"the file cannot be opened" failure:ExteriaMusicFailureOpen];
        return;
    }
    if (![self takeAudioSession]) {
        [self fail:@"the audio session was refused" failure:ExteriaMusicFailureAudio];
        return;
    }
    [self releasePlayer];
    /* a vbr mp3 opened without precise timing gets a duration guessed from its first frames, and currentTime stopped at that guess while the sound went on,
       so the slider froze partway once the item learned the real length */
    NSDictionary *options = [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES] forKey:AVURLAssetPreferPreciseDurationAndTimingKey];
    _item = [[AVPlayerItem playerItemWithAsset:[AVURLAsset URLAssetWithURL:url options:options]] retain];
    _player = [[AVPlayer playerWithPlayerItem:_item] retain];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(itemEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    [self applyVolume];
    _waitTicks = 0;
    [self setState:ExteriaMusicStatePlaying];
    [self startPlayer];
}

/* pitch stays put at 1.5 and 2 times, where the system has the setting (ios 7 on); the key is set by name so older sdks build */
- (void)startPlayer {
    if ([_item respondsToSelector:NSSelectorFromString(@"setAudioTimePitchAlgorithm:")]) {
        NSString *algorithm = ExteriaAudioConstant("AVAudioTimePitchAlgorithmTimeDomain");
        if (algorithm) [_item setValue:algorithm forKey:@"audioTimePitchAlgorithm"];
    }
    [_player play];
    [self applyRate];
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:TICK_SECONDS target:self selector:@selector(tick:) userInfo:nil repeats:YES];
}

static BOOL ExteriaIsOgg(NSString *path) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *head = [handle readDataOfLength:4];
    [handle closeFile];
    return head.length == 4 && !memcmp(head.bytes, "OggS", 4);
}

static BOOL ExteriaIsFlac(NSString *path) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *head = [handle readDataOfLength:4];
    [handle closeFile];
    return head.length == 4 && !memcmp(head.bytes, "fLaC", 4);
}

- (void)beginPlaybackAtPath:(NSString *)path {
    if (ExteriaIsFlac(path) || [[_track.name.pathExtension lowercaseString] isEqualToString:@"flac"]) {
        static dispatch_queue_t queue;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ queue = dispatch_queue_create("exteria.flac.decode", DISPATCH_QUEUE_SERIAL); });
        NSUInteger token = _token;
        ExteriaFlacJob *job = [[ExteriaFlacJob alloc] init];
        _flacJob = job;
        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"exteria-flac-%lu", (unsigned long)token]];
        dispatch_async(queue, ^{
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            NSFileManager *files = [NSFileManager defaultManager];
            NSError *error = nil;
            [files removeItemAtPath:directory error:NULL];
            BOOL made = [files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&error];
            NSString *wav = [directory stringByAppendingPathComponent:@"music.wav"];
            exteria_status status = made ? exteria_flac_to_wav(path.fileSystemRepresentation, wav.fileSystemRepresentation, ExteriaFlacCancelled, job) : EXTERIA_E_IO;
            if (!made) NSLog(@"exteria: cannot create FLAC playback directory: %@", error);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (token != _token || _flacJob != job) {
                    [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
                    return;
                }
                [_flacJob release];
                _flacJob = nil;
                if (status != EXTERIA_OK) {
                    [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
                    [self fail:[NSString stringWithFormat:@"FLAC decode: %s", exteria_status_name(status)] failure:ExteriaMusicFailureDamaged];
                    return;
                }
                [self playItemAtURL:[NSURL fileURLWithPath:wav]];
                if (_state == ExteriaMusicStatePlaying) _flacDirectory = [directory copy];
                else [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
            });
            [pool drain];
        });
        return;
    }
    if (ExteriaIsOgg(path)) {
        /* the cache can unlink a sent recording before the decoder starts */
        NSData *recording = nil;
        if (_track.localVoicePath) {
            NSError *error = nil;
            recording = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedAlways error:&error];
            if (!recording) {
                [self fail:error.localizedDescription failure:ExteriaMusicFailureDamaged];
                return;
            }
        }
        static dispatch_queue_t queue;
        if (!queue) queue = dispatch_queue_create("exteria.voice.decode", DISPATCH_QUEUE_SERIAL);
        NSUInteger token = _token;
        dispatch_async(queue, ^{
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            NSString *reason = nil;
            NSString *wav = ExteriaDecodeVoice(path, recording, &reason);
            reason = [[reason copy] autorelease];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (token != _token) return;
                if (!wav) [self fail:reason failure:ExteriaMusicFailureDamaged];
                else [self playItemAtURL:[NSURL fileURLWithPath:wav]];
            });
            [pool drain];
        });
        return;
    }
    /* the folder of a link is emptied when the next link is made; two folders in turn keep the file of a player that a plugin took out and fades, until the song after next */
    _slotFlip = !_slotFlip;
    [self playItemAtURL:ExteriaPlayableLink(path, ExteriaAudioExtension(_track, path), _slotFlip ? @"music-b" : @"music")];
}

/* domain, code, the description and the reason the system gives, and the error under it when there is one, as one text */
static NSString *ExteriaFullErrorText(NSError *error) {
    if (!error) return @"AVPlayerItem failed without an error";
    NSMutableString *text = [NSMutableString string];
    for (NSError *current = error; current; current = [[current userInfo] objectForKey:NSUnderlyingErrorKey]) {
        if (text.length) [text appendString:@"\n"];
        [text appendFormat:@"%@ %ld: %@", current.domain, (long)current.code, current.localizedDescription];
        if (current.localizedFailureReason.length) [text appendFormat:@" (%@)", current.localizedFailureReason];
    }
    return text;
}

- (void)tick:(NSTimer *)timer {
    (void)timer;
    if (!_item) return;
    if (_item.status == AVPlayerItemStatusFailed) {
        [self fail:ExteriaFullErrorText(_item.error) failure:ExteriaMusicFailureFormat];
        return;
    }
    if (_item.status == AVPlayerItemStatusUnknown && ++_waitTicks > READY_TICKS) {
        [self fail:@"the file never became ready" failure:ExteriaMusicFailureFormat];
        return;
    }
    /* ios 5 and 6 set the volume through the audio track, which an item has once it is ready */
    if (_volumeStale) [self applyVolume];
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaMusicPlayerDidTickNotification object:self];
}

- (void)itemEnded:(NSNotification *)note {
    (void)note;
    /* a voice message that ends leaves the next one of the chat unplayed, if the person asked for that */
    BOOL voice = _track.kind == EXTERIA_PREVIEW_VOICE;
    if (voice) {
        if (_voiceEndHandler && _voiceEndHandler(_track)) {
            [self stop];
            return;
        }
        if (_index + 1 < _queue.count && !ExteriaChatFlagGet(ExteriaChatFlagNoAutoNextVoice)) [self next];
        else [self stop];
        return;
    }
    if (_repeat == ExteriaMusicRepeatSong) {
        [self startCurrent];
        return;
    }
    NSUInteger target = [self indexStepping:1 wrap:YES];
    if (target == NSNotFound) {
        [self stop];
        return;
    }
    _index = target;
    [self startCurrent];
}

- (void)startCurrent {
    if (_startRoute && !_bypassRoute && !_inRoute) {
        _inRoute = YES;
        BOOL handled = _startRoute(_index);
        _inRoute = NO;
        if (handled) return;
    }
    ++_playbackId;
    _volume = 1.0f;
    _volumeStale = NO;
    ++_token;
    [self releasePlayer];
    [_media cancelPathRequest:_pathRequest];
    _pathRequest = 0;
    ExteriaMedia *track = [_queue objectAtIndex:_index];
    [_track release];
    _track = [track retain];
    _loadProgress = 0;
    [_cover release];
    _cover = nil;
    ExteriaRemoteFile *file = track.file;
    if (!file && !track.localVoicePath) {
        [self fail:@"nothing to fetch" failure:ExteriaMusicFailureDownload];
        return;
    }
    _failure = ExteriaMusicFailureNone;
    [_failureDetail release];
    _failureDetail = nil;
    [self setState:ExteriaMusicStateLoading];
    NSUInteger token = _token;
    if (track.localVoicePath) {
        [self beginPlaybackAtPath:track.localVoicePath];
        return;
    }
    [_media loadCoverForTrack:track maxSide:COVER_SIDE completion:^(UIImage *image) {
        if (token != _token || !image) return;
        _cover = [image retain];
        [self changed];
    }];
    _pathRequest = [_media loadPathForFile:file size:track.size progress:^(float fraction) {
        if (token != _token) return;
        _loadProgress = fraction;
        /* download progress does not change the lock screen's playback data */
        [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaMusicPlayerDidChangeNotification object:self];
    } completion:^(NSString *path) {
        if (token != _token) return;
        _pathRequest = 0;
        if (!path) {
            [self fail:@"the file did not arrive" failure:ExteriaMusicFailureDownload];
            return;
        }
        [self beginPlaybackAtPath:path];
    }];
}

#pragma mark control

- (void)playQueueTrackAtIndex:(NSUInteger)index {
    if (index >= _queue.count) return;
    if (index == _index && _state != ExteriaMusicStateFailed) { [self togglePause]; return; }
    _index = index;
    [self startCurrent];
}

- (void)playTrack:(ExteriaMedia *)track queue:(NSArray *)queue media:(ExteriaMediaCache *)media {
    if (!track || !media) return;
    ExteriaMediaCache *nextMedia = [media retain];
    [_media cancelPathRequest:_pathRequest];
    _pathRequest = 0;
    [_media release];
    _media = nextMedia;
    NSUInteger index = NSNotFound;
    for (NSUInteger i = 0; i < queue.count; ++i) {
        if ([(ExteriaMedia *)[queue objectAtIndex:i] file] && [[[queue objectAtIndex:i] file].key isEqualToString:track.file.key]) { index = i; break; }
    }
    [_queue release];
    if (index == NSNotFound) {
        _queue = [[NSArray arrayWithObject:track] retain];
        _index = 0;
    } else {
        _queue = [queue copy];
        _index = index;
    }
    [self startCurrent];
}

- (void)pause {
    if (_state != ExteriaMusicStatePlaying) return;
    if (_pauseRoute && !_bypassRoute && !_inRoute) {
        _inRoute = YES;
        BOOL handled = _pauseRoute();
        _inRoute = NO;
        if (handled) return;
    }
    [_player pause];
    [self stopTimer];
    [self setState:ExteriaMusicStatePaused];
}

- (void)pauseForMedia {
    if (ExteriaChatPauseMusicOnMedia()) [self pause];
}

- (void)pauseForRecording {
    if (!ExteriaChatPauseMusicOnRecord() || _state != ExteriaMusicStatePlaying) return;
    [self pause];
    _pausedForRecording = YES;
}

- (void)resumeAfterRecording {
    if (!_pausedForRecording) return;
    _pausedForRecording = NO;
    if (_state == ExteriaMusicStatePaused) [self togglePause];
}

- (void)togglePause {
    switch (_state) {
    case ExteriaMusicStatePlaying:
        [self pause];
        break;
    case ExteriaMusicStatePaused:
        if (![self takeAudioSession]) {
            [self fail:@"the audio session was refused" failure:ExteriaMusicFailureAudio];
            return;
        }
        _state = ExteriaMusicStatePlaying;
        /* a pause in the middle of a fade in left the song at the level the fade had reached */
        _volume = 1.0f;
        [self applyVolume];
        [self startPlayer];
        [self changed];
        break;
    case ExteriaMusicStateFailed:
        if (_queue.count) [self startCurrent];
        break;
    case ExteriaMusicStateLoading:
    case ExteriaMusicStateIdle:
        break;
    }
}

- (void)next {
    NSUInteger target = [self indexStepping:1 wrap:YES];
    if (target == NSNotFound) return;
    _index = target;
    [self startCurrent];
}

- (void)previous {
    if (!_queue.count) return;
    NSUInteger target = [self indexStepping:-1 wrap:NO];
    if (self.position > RESTART_AFTER || target == NSNotFound) {
        [self seekToFraction:0];
        return;
    }
    _index = target;
    [self startCurrent];
}

- (void)seekToFraction:(float)fraction {
    NSTimeInterval length = self.duration;
    /* an item that is not ready ignores a seek on ios 5 to 9, and the slider would sit at a place the song never went to */
    if (!_player || length <= 0 || _item.status != AVPlayerItemStatusReadyToPlay) return;
    fraction = fraction < 0 ? 0 : (fraction > 1 ? 1 : fraction);
    NSUInteger generation = ++_seekGeneration;
    _seeking = YES;
    _seekTarget = length * fraction;
    /* an mp3 without a seek table lands on the start of the file when the player may pick any nearby frame, which made every jump forward restart the song; exact
       seeking decodes up to the target */
    [_player seekToTime:CMTimeMakeWithSeconds(_seekTarget, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:^(BOOL finished) {
        (void)finished;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != _seekGeneration) return;
            _seeking = NO;
            [self refreshNowPlaying];
            [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaMusicPlayerDidTickNotification object:self];
        });
    }];
    [self refreshNowPlaying];
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaMusicPlayerDidTickNotification object:self];
}

- (void)stop {
    ++_token;
    _playbackId = 0;
    _volume = 1.0f;
    _volumeHeld = NO;
    _volumeStale = NO;
    [_order release];
    _order = nil;
    [_orderQueue release];
    _orderQueue = nil;
    [self releasePlayer];
    [_media cancelPathRequest:_pathRequest];
    _pathRequest = 0;
    [_track release];
    _track = nil;
    [_queue release];
    _queue = nil;
    _index = 0;
    _loadProgress = 0;
    [_cover release];
    _cover = nil;
    ExteriaRemoteControlsStop(self);
    [[NSFileManager defaultManager] removeItemAtPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"exteria-music"] error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"exteria-music-b"] error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"exteria-voice"] error:NULL];
    [ExteriaAudioSession() setActive:NO error:NULL];
    [self setState:ExteriaMusicStateIdle];
}

#pragma mark plugins

- (float)volume {
    return _volume;
}

- (void)setVolume:(float)volume {
    _volume = volume < 0 ? 0 : (volume > 1 ? 1 : volume);
    [self applyVolume];
}

- (void)applyVolume {
    if (!_player) return;
    _volumeStale = !ExteriaSetPlayerVolume(_player, _item, _volumeHeld ? 0.0f : _volume);
}

/* the queue indexes in the order the songs are played */
- (NSUInteger)playPositionOfCurrent {
    if (!_queue.count) return NSNotFound;
    if (![self modesApply] || !_shuffle) return _index;
    return [[self playOrder:NO] indexOfObject:[NSNumber numberWithUnsignedInteger:_index]];
}

- (NSUInteger)queueIndexAtPlayPosition:(NSUInteger)position {
    if (position >= _queue.count) return NSNotFound;
    if (![self modesApply] || !_shuffle) return position;
    return [[[self playOrder:NO] objectAtIndex:position] unsignedIntegerValue];
}

- (NSUInteger)nextQueueIndex {
    return [self indexStepping:1 wrap:YES];
}

- (ExteriaMusicGhost *)detachPlayback {
    if (!_player) return nil;
    ExteriaMusicGhost *ghost = [[[ExteriaMusicGhost alloc] initWithPlayer:_player item:_item directory:_flacDirectory playbackId:_playbackId volume:_volume] autorelease];
    [self stopTimer];
    if (_item) [[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    [_player release];
    _player = nil;
    [_item release];
    _item = nil;
    /* the player that was taken out reads the decoded file, so its folder goes with it */
    [_flacDirectory release];
    _flacDirectory = nil;
    ++_seekGeneration;
    _seeking = NO;
    return ghost;
}

- (void)releaseCurrentPlayer {
    [self releasePlayer];
}

- (void)startQueueIndex:(NSUInteger)index {
    if (index >= _queue.count) return;
    _index = index;
    _volumeHeld = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        _volumeHeld = NO;
        [self applyVolume];
    });
    _bypassRoute = YES;
    [self startCurrent];
    _bypassRoute = NO;
}

- (void)pauseWithoutRoute {
    _bypassRoute = YES;
    [self pause];
    _bypassRoute = NO;
}

@end
