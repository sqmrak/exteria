#import "exteria_developer_settings.h"
#import "exteria_logs_controller.h"

#import "exteria_alert.h"
#import "exteria_back_swipe.h"
#import "exteria_media_action_view.h"
#import "exteria_progress_bar.h"
#import "exteria_wavy_indicator.h"
#import "exteria_circular_indicator.h"
#import "exteria_loading_indicator.h"
#import "exteria_md3_gallery.h"
#import "exteria_audio_session.h"
#import "exteria_crash_prompt.h"
#import "exteria_developer_badges_controller.h"
#import "exteria_developers.h"
#import "exteria_inapp_banner.h"
#import "exteria_cleaning.h"
#import "exteria_popup_menu.h"
#import "exteria_release_check.h"
#import "exteria_senko_popup.h"
#import "exteria_shiro.h"
#import "exteria_shiro_failure_prompt.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"
#import "exteria_welcome_toast.h"
#import "exteria_platform.h"
#import "exteria_weak_reference.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>

NSString *const ExteriaDeveloperModeDidChangeNotification = @"ExteriaDeveloperModeDidChange";

static NSString *const ExteriaDeveloperModeKey = @"exteria.developer.mode";

BOOL ExteriaDeveloperModeEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:ExteriaDeveloperModeKey];
}

void ExteriaDeveloperModeSet(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:ExteriaDeveloperModeKey];
}

static char ExteriaDeveloperVideoStatus;

@interface ExteriaDeveloperVideo : UIView {
    AVPlayer *_player;
    AVPlayerItem *_item;
    BOOL _pageVisible;
    BOOL _onScreen;
    BOOL _foreground;
    BOOL _playing;
    BOOL _failed;
}
- (void)setPageVisible:(BOOL)visible onScreen:(BOOL)onScreen;
@end

@implementation ExteriaDeveloperVideo

+ (Class)layerClass { return [AVPlayerLayer class]; }

- (id)init {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.backgroundColor = [UIColor blackColor];
    self.clipsToBounds = YES;
    self.layer.cornerRadius = 12;
    self.userInteractionEnabled = NO;
    ((AVPlayerLayer *)self.layer).videoGravity = AVLayerVideoGravityResizeAspect;
    NSString *path = [[NSBundle mainBundle] pathForResource:@"developer-video" ofType:@"mp4"];
    if (!path) {
        NSLog(@"exteria: developer video is missing from the bundle");
        return self;
    }
    _item = [[AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]] retain];
    _player = [[AVPlayer playerWithPlayerItem:_item] retain];
    _player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    ((AVPlayerLayer *)self.layer).player = _player;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(ended:) name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    [center addObserver:self selector:@selector(failed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:_item];
    [center addObserver:self selector:@selector(backgrounded:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(foregrounded:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [_item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:&ExteriaDeveloperVideoStatus];
    _foreground = [UIApplication sharedApplication].applicationState == UIApplicationStateActive;
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_item) [_item removeObserver:self forKeyPath:@"status" context:&ExteriaDeveloperVideoStatus];
    [_player pause];
    ((AVPlayerLayer *)self.layer).player = nil;
    [_player release];
    [_item release];
    [super dealloc];
}

- (void)updatePlayback {
    BOOL play = _pageVisible && _onScreen && _foreground && self.window && _player && !_failed;
    if (play == _playing) return;
    _playing = play;
    if (play) {
        /* a silent AVPlayer can still interrupt another app's music on ios 5 */
        NSString *category = ExteriaAudioSessionCategory();
        if (![category isEqualToString:ExteriaAudioCategoryPlayAndRecord()] && ![category isEqualToString:ExteriaAudioCategoryPlayback()])
            ExteriaAudioSessionBeginMixedPlayback();
        [_player play];
    } else [_player pause];
}

- (void)setPageVisible:(BOOL)visible onScreen:(BOOL)onScreen {
    _pageVisible = visible;
    _onScreen = onScreen;
    [self updatePlayback];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updatePlayback];
}

- (void)ended:(NSNotification *)note {
    (void)note;
    dispatch_async(dispatch_get_main_queue(), ^{
        [_player seekToTime:kCMTimeZero];
        if (_playing) [_player play];
    });
}

- (void)failed:(NSNotification *)note {
    NSError *error = [[note userInfo] objectForKey:AVPlayerItemFailedToPlayToEndTimeErrorKey];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSLog(@"exteria: developer video stopped: %@", error);
        _failed = YES;
        [self updatePlayback];
    });
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &ExteriaDeveloperVideoStatus) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_item.status != AVPlayerItemStatusFailed || _failed) return;
        NSLog(@"exteria: developer video cannot play: %@", _item.error);
        _failed = YES;
        [self updatePlayback];
    });
}

- (void)backgrounded:(NSNotification *)note { (void)note; _foreground = NO; [self updatePlayback]; }
- (void)foregrounded:(NSNotification *)note { (void)note; _foreground = YES; [self updatePlayback]; }

@end

typedef enum {
    GalleryIndex, GalleryControls, GalleryProgress, GalleryOrdinaryIndicators, GalleryWavyIndicators,
    GalleryLinearWave, GalleryCircularWave, GalleryLoading, GalleryMaterialButtons, GalleryFabs, GallerySegments
} ExteriaGallerySection;

@interface ExteriaGalleryController : ExteriaSettingsPageController <ExteriaBackSwipeBlocking> {
    ExteriaGallerySection _section;
    BOOL _enabled;
    BOOL _secondChoice;
    BOOL _customWave;
    float _level;
    float _wavelength, _amplitude, _gap, _stopSize;
}
- (id)initWithSection:(ExteriaGallerySection)section;
@end

@implementation ExteriaGalleryController

- (id)initWithSection:(ExteriaGallerySection)section {
    self = [super init];
    if (!self) return nil;
    _section = section;
    _level = 50;
    _wavelength = section == GalleryCircularWave ? 15 : 40;
    _amplitude = 1;
    _gap = _stopSize = 4;
    self.pageTitle = [self titleForSection:section];
    return self;
}

- (NSString *)titleForSection:(ExteriaGallerySection)section {
    switch (section) {
        case GalleryControls: return NSLocalizedString(@"developer.gallery.controls", nil);
        case GalleryProgress: return NSLocalizedString(@"developer.gallery.indicators", nil);
        case GalleryOrdinaryIndicators: return NSLocalizedString(@"developer.gallery.indicators.ordinary", nil);
        case GalleryWavyIndicators: return NSLocalizedString(@"developer.gallery.indicators.wavy", nil);
        case GalleryLinearWave: return NSLocalizedString(@"developer.gallery.wave.linear.title", nil);
        case GalleryCircularWave: return NSLocalizedString(@"developer.gallery.wave.circular.title", nil);
        case GalleryLoading: return NSLocalizedString(@"developer.gallery.loading.title", nil);
        case GalleryMaterialButtons: return NSLocalizedString(@"developer.gallery.buttons", nil);
        case GalleryFabs: return NSLocalizedString(@"developer.gallery.fabs", nil);
        case GallerySegments: return NSLocalizedString(@"developer.gallery.segments", nil);
        case GalleryIndex: return NSLocalizedString(@"developer.gallery.material", nil);
    }
    return nil;
}

- (BOOL)blocksBackSwipe { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    [self rebuild];
}

- (ExteriaSettingsRow *)indicatorRow:(UIView *)indicator title:(NSString *)title {
    CGFloat height = MAX(48, CGRectGetMaxY(indicator.frame) + 4);
    UIView *row = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 280, height)] autorelease];
    UILabel *label = [[[UILabel alloc] initWithFrame:CGRectMake(12, 0, 118, height)] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.font = ExteriaFontRegular(14);
    label.textColor = ExteriaColorTitle();
    label.text = title;
    label.adjustsFontSizeToFitWidth = YES;
    [row addSubview:label];
    [row addSubview:indicator];
    return [ExteriaSettingsRow viewRowWithView:row height:^CGFloat(CGFloat width) {
        (void)width;
        return height;
    }];
}

- (ExteriaSettingsSection *)sectionWithRows:(NSArray *)rows {
    return [ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:rows];
}

- (void)showControls {
    __block ExteriaGalleryController *page = self;
    ExteriaSettingsRow *toggle = [ExteriaSettingsRow switchRowWithSymbol:ExteriaSymbolSettingsSounds
                                                                  tone:ExteriaSettingsToneBlue
                                                                 title:NSLocalizedString(@"developer.gallery.switch", nil)
                                                              subtitle:nil on:_enabled toggle:^(BOOL on) {
        page->_enabled = on;
    }];
    ExteriaSettingsRow *first = [ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(@"developer.gallery.option1", nil)
                                                           subtitle:nil checked:!_secondChoice tap:^{
        page->_secondChoice = NO;
        [page rebuild];
    }];
    ExteriaSettingsRow *second = [ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(@"developer.gallery.option2", nil)
                                                            subtitle:nil checked:_secondChoice tap:^{
        page->_secondChoice = YES;
        [page rebuild];
    }];
    ExteriaSettingsRow *dialog = [ExteriaSettingsRow actionRowWithSymbol:ExteriaSymbolSettingsAsk
                                                                 title:NSLocalizedString(@"developer.gallery.dialog", nil)
                                                           destructive:NO tap:^{
        ExteriaShowNotice(nil, NSLocalizedString(@"developer.gallery.dialog", nil));
    }];
    ExteriaSettingsRow *slider = [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.slider", nil)
                                                               format:@"%.0f%%" value:_level minimum:0 maximum:100
                                                               change:^(float value) { page->_level = value; }];
    self.sections = @[[self sectionWithRows:@[toggle, slider, first, second, dialog]]];
}

- (void)showProgress {
    ExteriaMediaActionView *circular = [[[ExteriaMediaActionView alloc] initWithFrame:CGRectMake(132, 4, 40, 40)] autorelease];
    circular.inkColor = ExteriaColorAccent();
    [circular setIcon:ExteriaMediaIconCancel animated:NO];
    [circular setProgress:_level / 100];
    ExteriaProgressBar *linear = [[[ExteriaProgressBar alloc] initWithFrame:CGRectMake(132, 21, 132, 6)] autorelease];
    linear.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    linear.backgroundColor = ExteriaColorHairline();
    linear.fillColor = ExteriaColorAccent();
    linear.progress = _level / 100;
    ExteriaWavyIndicator *mdLinear = [[[ExteriaWavyIndicator alloc] initWithFrame:CGRectMake(132, 22, 132, 4)] autorelease];
    mdLinear.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    mdLinear.flat = YES;
    mdLinear.accessibilityLabel = NSLocalizedString(@"developer.gallery.md3.linear", nil);
    CGRect circleFrame = CGRectMake(132, 4, ExteriaCircularIndicatorDiameter, ExteriaCircularIndicatorDiameter);
    ExteriaCircularIndicator *mdCircle = [[[ExteriaCircularIndicator alloc] initWithFrame:circleFrame] autorelease];
    mdCircle.accessibilityLabel = NSLocalizedString(@"developer.gallery.md3.circular", nil);
    ExteriaCircularIndicator *spinner = [[[ExteriaCircularIndicator alloc] initWithFrame:circleFrame] autorelease];
    spinner.indeterminate = YES;
    spinner.accessibilityLabel = NSLocalizedString(@"developer.gallery.md3.circular.indeterminate", nil);
    mdLinear.progress = mdCircle.progress = _level / 100;
    __block ExteriaGalleryController *page = self;
    ExteriaSettingsRow *slider = [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.progress", nil)
                                                               format:@"%.0f%%" value:_level minimum:0 maximum:100
                                                               change:^(float value) {
        page->_level = value;
        [circular setProgress:value / 100];
        linear.progress = mdLinear.progress = value / 100;
        [mdCircle setProgress:value / 100 animated:YES];
    }];
    self.sections = @[[self sectionWithRows:@[
        slider,
        [self indicatorRow:circular title:NSLocalizedString(@"developer.gallery.circular", nil)],
        [self indicatorRow:linear title:NSLocalizedString(@"developer.gallery.linear", nil)],
        [self indicatorRow:mdLinear title:NSLocalizedString(@"developer.gallery.md3.linear", nil)],
        [self indicatorRow:mdCircle title:mdCircle.accessibilityLabel],
        [self indicatorRow:spinner title:spinner.accessibilityLabel]
    ]]];
}

- (void)showWaveCircular:(BOOL)circular {
    __block ExteriaGalleryController *page = self;
    CGFloat diameter = ExteriaCircularIndicatorDiameter;
    CGRect frame = circular ? CGRectMake(132, 4, diameter, diameter) : CGRectMake(132, 18, 132, 12);
    ExteriaWavyIndicator *wavy = [[[ExteriaWavyIndicator alloc] initWithFrame:frame] autorelease];
    wavy.circular = circular;
    if (!circular) wavy.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    wavy.accessibilityLabel = NSLocalizedString(circular ? @"developer.gallery.wavy.circular" : @"developer.gallery.wavy", nil);
    wavy.progress = _level / 100;
    void (^applyWave)(void) = ^{
        wavy.wavelength = page->_customWave ? page->_wavelength : (circular ? 15 : 40);
        wavy.amplitude = page->_customWave ? page->_amplitude : (circular ? 1 : -1);
        wavy.gap = page->_customWave ? page->_gap : 4;
        if (!circular) wavy.stopSize = page->_customWave ? page->_stopSize : 4;
    };
    applyWave();
    ExteriaSettingsRow *slider = [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.progress", nil)
                                                               format:@"%.0f%%" value:_level minimum:0 maximum:100
                                                               change:^(float value) {
        page->_level = roundf(value);
        wavy.progress = page->_level / 100;
    }];
    ExteriaSettingsRow *customWave = [ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"developer.gallery.wave.custom", nil) subtitle:nil
                                                                       on:_customWave toggle:^(BOOL on) {
        page->_customWave = on;
        [page rebuild];
    }];
    NSMutableArray *waveRows = [NSMutableArray arrayWithObject:customWave];
    if (_customWave) {
        [waveRows addObjectsFromArray:@[
            [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.wave.length", nil) format:@"%.0f" value:_wavelength minimum:(circular ? 10 : 20) maximum:80
                                           change:^(float value) { page->_wavelength = roundf(value); applyWave(); }],
            [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.wave.amplitude", nil) format:@"%.2f" value:_amplitude minimum:0 maximum:1
                                           change:^(float value) { page->_amplitude = value; applyWave(); }],
            [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.wave.gap", nil) format:@"%.0f" value:_gap minimum:0 maximum:16
                                           change:^(float value) { page->_gap = roundf(value); applyWave(); }]
        ]];
        if (!circular) {
            [waveRows addObject:[ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"developer.gallery.wave.stop", nil)
                                                               format:@"%.0f" value:_stopSize minimum:0 maximum:12
                                                               change:^(float value) { page->_stopSize = roundf(value); applyWave(); }]];
        }
    }
    self.sections = @[
        [self sectionWithRows:@[slider,
            [self indicatorRow:wavy title:wavy.accessibilityLabel]
        ]],
        [self sectionWithRows:waveRows]
    ];
}

- (void)showLoading {
    ExteriaLoadingIndicator *loading = [[[ExteriaLoadingIndicator alloc] initWithFrame:CGRectMake(132, 4, 44, 44)] autorelease];
    ExteriaLoadingIndicator *contained = [[[ExteriaLoadingIndicator alloc] initWithFrame:CGRectMake(132, 4, 48, 48)] autorelease];
    loading.accessibilityLabel = NSLocalizedString(@"developer.gallery.loading", nil);
    contained.accessibilityLabel = NSLocalizedString(@"developer.gallery.loading.contained", nil);
    contained.contained = YES;
    self.sections = @[[self sectionWithRows:@[
        [self indicatorRow:loading title:loading.accessibilityLabel],
        [self indicatorRow:contained title:contained.accessibilityLabel]
    ]]];
}

- (void)showGalleryView:(ExteriaMD3Gallery *)examples {
    CGFloat height = examples.galleryHeight;
    ExteriaSettingsRow *row = [ExteriaSettingsRow viewRowWithView:examples height:^CGFloat(CGFloat width) {
        (void)width;
        return height;
    }];
    self.sections = @[[self sectionWithRows:@[row]]];
}

- (void)showSections:(NSArray *)sections {
    __block ExteriaGalleryController *page = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSNumber *entry in sections) {
        ExteriaGallerySection section = (ExteriaGallerySection)entry.intValue;
        [rows addObject:[ExteriaSettingsRow rowWithTitle:[self titleForSection:section] value:nil tap:^{
            UIViewController *example = [[[ExteriaGalleryController alloc] initWithSection:section] autorelease];
            [page.navigationController pushViewController:example animated:YES];
        }]];
    }
    self.sections = @[[self sectionWithRows:rows]];
}

- (void)themeDidChange {
    [self rebuild];
}

- (void)rebuild {
    switch (_section) {
        case GalleryIndex:
            [self showSections:@[@(GalleryControls), @(GalleryProgress), @(GalleryLoading),
                                 @(GalleryMaterialButtons), @(GalleryFabs), @(GallerySegments)]];
            break;
        case GalleryControls: [self showControls]; break;
        case GalleryProgress:
            [self showSections:@[@(GalleryWavyIndicators), @(GalleryOrdinaryIndicators)]];
            break;
        case GalleryWavyIndicators:
            [self showSections:@[@(GalleryLinearWave), @(GalleryCircularWave)]];
            break;
        case GalleryOrdinaryIndicators: [self showProgress]; break;
        case GalleryLinearWave: [self showWaveCircular:NO]; break;
        case GalleryCircularWave: [self showWaveCircular:YES]; break;
        case GalleryLoading: [self showLoading]; break;
        case GalleryMaterialButtons:
            [self showGalleryView:[[[ExteriaMD3Gallery alloc] initWithButtons] autorelease]];
            break;
        case GalleryFabs:
            [self showGalleryView:[[[ExteriaMD3Gallery alloc] initWithFloatingButtons] autorelease]];
            break;
        case GallerySegments:
            [self showGalleryView:[[[ExteriaMD3Gallery alloc] initWithSegmentedLists] autorelease]];
            break;
    }
    [self reloadSettings];
}

@end

@interface ExteriaDeveloperSettingsController () {
    ExteriaSession *_session;
    ExteriaWeakReference *_weak;
    ExteriaSenkoPopup *_senko;
    ExteriaWelcomeToast *_toast;
    ExteriaDeveloperVideo *_video;
    BOOL _pageVisible;
}
@end

@implementation ExteriaDeveloperSettingsController

- (id)initWithSession:(ExteriaSession *)session {
    self = [super init];
    if (!self) return nil;
    _session = [session retain];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.pageTitle = NSLocalizedString(@"developer.settings", nil);
    return self;
}

- (void)dealloc {
    [_weak clear];
    [_weak release];
    [_session release];
    [_video setPageVisible:NO onScreen:NO];
    [_video release];
    _senko.dismissHandler = nil;
    [_senko dismiss];
    [_senko release];
    _toast.dismissHandler = nil;
    [_toast dismiss];
    [_toast release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self rebuild];
}

- (void)updateVideoVisibility {
    BOOL onScreen = _video.window && CGRectIntersectsRect([_video convertRect:_video.bounds toView:self.table], self.table.bounds);
    [_video setPageVisible:_pageVisible onScreen:onScreen];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _pageVisible = YES;
    [self updateVideoVisibility];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _pageVisible = NO;
    [self updateVideoVisibility];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateVideoVisibility];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    (void)scrollView;
    [self updateVideoVisibility];
}

- (void)themeDidChange {
    [self rebuild];
}

- (UIViewController *)controllerAfterThemeChange {
    return [[[ExteriaDeveloperSettingsController alloc] initWithSession:_session] autorelease];
}

/* the windows come up over the whole app, which is the host the app itself uses for them */
static UIView *ExteriaDeveloperHost(void) {
    return ExteriaOverlayHost();
}

- (void)showSenko {
    if (_senko.isShown) return;
    [_senko release];
    _senko = [[ExteriaSenkoPopup alloc] init];
    _senko.titleText = NSLocalizedString(@"welcome.senko.title", nil);
    _senko.messageText = NSLocalizedString(@"welcome.senko.message", nil);
    _senko.buttonTitle = NSLocalizedString(@"welcome.senko.ok", nil);
    ExteriaWeakReference *weak = _weak;
    _senko.dismissHandler = ^{
        ExteriaDeveloperSettingsController *me = weak.target;
        if (!me) return;
        [me->_senko release];
        me->_senko = nil;
    };
    [_senko showInView:ExteriaDeveloperHost()];
}

- (void)showToast {
    if (_toast.isShown) return;
    [_toast release];
    _toast = [[ExteriaWelcomeToast alloc] init];
    _toast.titleText = NSLocalizedString(@"developer.popup.toast", nil);
    _toast.messageText = NSLocalizedString(@"developer.popup.toast.text", nil);
    _toast.primaryTitle = NSLocalizedString(@"notice.ok", nil);
    _toast.secondaryTitle = NSLocalizedString(@"notice.cancel", nil);
    _toast.lifetime = 8;
    ExteriaWeakReference *weak = _weak;
    _toast.dismissHandler = ^{
        ExteriaDeveloperSettingsController *me = weak.target;
        if (!me) return;
        [me->_toast release];
        me->_toast = nil;
    };
    [_toast showInView:ExteriaDeveloperHost() inset:ExteriaStatusBarHeight()];
}

/* every chat of the main list and of the archive that holds unread messages or carries the manual unread mark is read on the server, one call after another so the
   server is not flooded; the person is told how many went through and how many failed */
- (void)markEverythingRead {
    ExteriaDeveloperSettingsController *me = self;
    [_session loadDialogsInFolder:0 completion:^(NSArray *main, NSString *mainError) {
        if (mainError) {
            ExteriaShowNotice(nil, [NSString stringWithFormat:NSLocalizedString(@"developer.readall.failed", nil), mainError]);
            return;
        }
        [me->_session loadDialogsInFolder:1 completion:^(NSArray *archived, NSString *archiveError) {
            if (archiveError) NSLog(@"exteria: the archive was not read by mark everything: %@", archiveError);
            NSMutableArray *queue = [NSMutableArray array];
            for (ExteriaDialog *dialog in [main arrayByAddingObjectsFromArray:archived ? archived : [NSArray array]]) {
                if (dialog.unreadCount > 0 || dialog.unread) [queue addObject:dialog];
            }
            if (!queue.count) {
                ExteriaShowNotice(nil, NSLocalizedString(@"developer.readall.none", nil));
                return;
            }
            [me markNextRead:queue done:0 failed:0];
        }];
    }];
}

- (void)markNextRead:(NSMutableArray *)queue done:(NSUInteger)done failed:(NSUInteger)failed {
    if (!queue.count) {
        ExteriaShowNotice(nil, [NSString stringWithFormat:NSLocalizedString(@"developer.readall.done", nil), (unsigned long)done, (unsigned long)failed]);
        return;
    }
    ExteriaDialog *dialog = [[[queue objectAtIndex:0] retain] autorelease];
    [queue removeObjectAtIndex:0];
    ExteriaChatCommand command = dialog.unreadCount > 0 ? ExteriaChatCommandMarkRead : ExteriaChatCommandClearUnreadMark;
    [_session performAction:command onDialog:dialog completion:^(NSString *errorName) {
        if (errorName) NSLog(@"exteria: %@ was not marked read: %@", dialog.title, errorName);
        [self markNextRead:queue done:done + (errorName ? 0 : 1) failed:failed + (errorName ? 1 : 0)];
    }];
}

- (void)showMarkNotices {
    static const struct { NSUInteger mark; NSString *key; } marks[] = {
        {ExteriaMarkDeveloper, @"developer.mark.developer"}, {ExteriaMarkLead, @"developer.mark.lead"}, {ExteriaMarkSenko, @"developer.mark.senko"},
        {ExteriaMarkM3Designer, @"developer.mark.m3_designer"},
        {ExteriaMarkTester, @"developer.mark.tester"}, {ExteriaMarkOfficialTester, @"developer.mark.official"}, {ExteriaMarkBugHunter, @"developer.mark.hunter"}, {ExteriaMarkFlawSeer, @"developer.mark.flawseer"},
        {ExteriaMarkManager, @"developer.mark.manager"}, {ExteriaMarkVideoFix, @"developer.mark.videofix"}, {ExteriaMarkPromotion, @"developer.mark.promotion"}
    };
    NSMutableArray *titles = [NSMutableArray array];
    for (size_t i = 0; i < sizeof(marks) / sizeof(marks[0]); ++i) [titles addObject:NSLocalizedString(marks[i].key, nil)];
    ExteriaChoose(NSLocalizedString(@"developer.popup.mark", nil), titles, -1, ^(NSInteger index) {
        if (index < 0 || (size_t)index >= sizeof(marks) / sizeof(marks[0])) return;
        ExteriaShowMarkNotice(NSLocalizedString(@"developer.popup.someone", nil), marks[index].mark);
    });
}

- (void)showMenuAt:(CGPoint)point {
    NSArray *titles = [NSArray arrayWithObjects:NSLocalizedString(@"developer.menu.one", nil), NSLocalizedString(@"developer.menu.two", nil), NSLocalizedString(@"developer.menu.three", nil), nil];
    ExteriaSymbol symbols[] = {ExteriaSymbolPerson, ExteriaSymbolStar, ExteriaSymbolBookmark};
    ExteriaPopupMenu *menu = [[[ExteriaPopupMenu alloc] initWithTitles:titles symbols:symbols handler:^(NSUInteger index) { (void)index; }] autorelease];
    [menu showInView:self.view anchor:point];
}

- (void)showCleaning {
    NSArray *steps = [NSArray arrayWithObjects:[ExteriaCleaningStep stepNamed:NSLocalizedString(@"developer.popup.cleaning.one", nil) work:^{ [NSThread sleepForTimeInterval:0.8]; }],
                      [ExteriaCleaningStep stepNamed:NSLocalizedString(@"developer.popup.cleaning.two", nil) work:^{ [NSThread sleepForTimeInterval:0.8]; }], nil];
    ExteriaRunCleaning(steps, ^{});
}

- (void)rebuild {
    ExteriaWeakReference *weak = _weak;
    if (!_video) _video = [[ExteriaDeveloperVideo alloc] init];
    ExteriaSettingsRow *video = [ExteriaSettingsRow viewRowWithView:_video height:^CGFloat(CGFloat width) { return MIN(width, 300); }];
#define ME ((ExteriaDeveloperSettingsController *)weak.target)
#define POPUP(symbol, titleKey, subtitleKey, body) \
    [ExteriaSettingsRow rowWithSymbol:symbol tone:ExteriaSettingsToneBlack title:NSLocalizedString(titleKey, nil) subtitle:NSLocalizedString(subtitleKey, nil) value:nil tap:^{ body }]
    NSArray *popups = [NSArray arrayWithObjects:
        POPUP(ExteriaSymbolReport, @"developer.popup.crash", @"developer.popup.crash.info", {
            if (!ExteriaAskCrashReport(^(BOOL send) { (void)send; })) ExteriaShowNotice(nil, NSLocalizedString(@"developer.popup.busy", nil));
        }),
        POPUP(ExteriaSymbolGlobe, @"developer.popup.shiro", @"developer.popup.shiro.info", {
            ExteriaShiro *shiro = ExteriaShiroActive();
            if (shiro) ExteriaShowShiroFailure(shiro);
            else ExteriaShowNotice(nil, NSLocalizedString(@"developer.popup.noshiro", nil));
        }),
        POPUP(ExteriaSymbolHeart, @"developer.popup.senko", @"developer.popup.senko.info", { [ME showSenko]; }),
        POPUP(ExteriaSymbolExternalLink, @"developer.popup.release", @"developer.popup.release.info", { ExteriaShowReleasePreview(ExteriaDeveloperHost()); }),
        POPUP(ExteriaSymbolMember, @"developer.popup.mark", @"developer.popup.mark.info", { [ME showMarkNotices]; }),
        POPUP(ExteriaSymbolChats, @"developer.popup.toast", @"developer.popup.toast.info", { [ME showToast]; }),
        POPUP(ExteriaSymbolBell, @"developer.popup.banner", @"developer.popup.banner.info", {
            [ExteriaInAppBanner showTitle:NSLocalizedString(@"developer.popup.banner", nil) body:NSLocalizedString(@"developer.popup.banner.text", nil) dialog:nil avatars:nil tap:^{}];
        }),
        POPUP(ExteriaSymbolStar, @"developer.popup.power", @"developer.popup.power.info", {
            [ExteriaInAppBanner showPowerTitle:NSLocalizedString(@"developer.popup.power", nil) body:NSLocalizedString(@"developer.popup.power.text", nil)];
        }),
        POPUP(ExteriaSymbolBroom, @"developer.popup.cleaning", @"developer.popup.cleaning.info", { [ME showCleaning]; }),
        nil];
    NSArray *system = [NSArray arrayWithObjects:
        POPUP(ExteriaSymbolInfo, @"developer.popup.notice", @"developer.popup.notice.info", {
            ExteriaShowNotice(NSLocalizedString(@"developer.popup.notice", nil), NSLocalizedString(@"developer.popup.notice.text", nil));
        }),
        POPUP(ExteriaSymbolCheckMark(), @"developer.popup.confirm", @"developer.popup.confirm.info", {
            ExteriaConfirm(NSLocalizedString(@"developer.popup.confirm", nil), NSLocalizedString(@"developer.popup.confirm.text", nil), NSLocalizedString(@"notice.ok", nil), ^{});
        }),
        POPUP(ExteriaSymbolEllipsis, @"developer.popup.choose", @"developer.popup.choose.info", {
            ExteriaChoose(NSLocalizedString(@"developer.popup.choose", nil), [NSArray arrayWithObjects:@"A", @"B", @"C", nil], -1, ^(NSInteger index) { (void)index; });
        }),
        POPUP(ExteriaSymbolCompose, @"developer.popup.prompt", @"developer.popup.prompt.info", {
            ExteriaPromptText(NSLocalizedString(@"developer.popup.prompt", nil), nil, @"", @"...", ^(NSString *text) { (void)text; });
        }),
        POPUP(ExteriaSymbolEllipsisVertical, @"developer.popup.menu", @"developer.popup.menu.info", {
            ExteriaDeveloperSettingsController *me = ME;
            [me showMenuAt:CGPointMake(me.view.bounds.size.width - 16, 120)];
        }),
        nil];
#undef POPUP
#undef ME
    ExteriaSettingsRow *gallery = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolGallery tone:ExteriaSettingsToneBlack
        title:NSLocalizedString(@"developer.gallery.material", nil) subtitle:nil value:nil tap:^{
        ExteriaDeveloperSettingsController *me = weak.target;
        if (me) [me.navigationController pushViewController:[[[ExteriaGalleryController alloc] initWithSection:GalleryIndex] autorelease] animated:YES];
    }];
    /* the badges of the team on his own name, to see them where they are drawn */
    ExteriaSettingsRow *badges = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolStar tone:ExteriaSettingsToneBlack title:NSLocalizedString(@"developer.badges", nil)
                                                          subtitle:NSLocalizedString(@"developer.badges.row.info", nil) value:nil tap:^{
        ExteriaDeveloperSettingsController *me = weak.target;
        if (me) [me.navigationController pushViewController:[[[ExteriaDeveloperBadgesController alloc] initWithSession:me->_session] autorelease] animated:YES];
    }];
    ExteriaSettingsRow *logs = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolDocument tone:ExteriaSettingsToneBlack title:NSLocalizedString(@"logs.title", nil)
                                                        subtitle:NSLocalizedString(@"logs.row.info", nil) value:nil tap:^{
        ExteriaDeveloperSettingsController *me = weak.target;
        if (me) [me.navigationController pushViewController:[[[ExteriaLogsController alloc] initWithSession:me->_session] autorelease] animated:YES];
    }];
    ExteriaSettingsRow *readAll = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolCheckMark() tone:ExteriaSettingsToneBlack title:NSLocalizedString(@"developer.readall", nil)
                                                           subtitle:NSLocalizedString(@"developer.readall.info", nil) value:nil tap:^{
        ExteriaDeveloperSettingsController *me = weak.target;
        if (!me) return;
        ExteriaConfirm(NSLocalizedString(@"developer.readall", nil), NSLocalizedString(@"developer.readall.confirm", nil), NSLocalizedString(@"notice.ok", nil), ^{
            ExteriaDeveloperSettingsController *again = weak.target;
            if (again) [again markEverythingRead];
        });
    }];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    ExteriaSettingsRow *classic = [ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"developer.classic", nil) subtitle:NSLocalizedString(@"developer.classic.info", nil)
                                                                      on:[defaults boolForKey:ExteriaClassicAnywhereKey] toggle:^(BOOL on) {
        [[NSUserDefaults standardUserDefaults] setBool:on forKey:ExteriaClassicAnywhereKey];
        /* the stored choice is dropped by the theme when the classic style is gone, and the screens are rebuilt */
        [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaThemeDidChangeNotification object:nil];
    }];
    ExteriaSettingsRow *pad = [ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"developer.pad", nil) subtitle:NSLocalizedString(@"developer.pad.info", nil)
                                                                  on:[defaults boolForKey:ExteriaPadInterfaceKey] toggle:^(BOOL on) {
        [[NSUserDefaults standardUserDefaults] setBool:on forKey:ExteriaPadInterfaceKey];
        /* the two switches name opposite interfaces, so one that goes on puts the other off */
        if (on) [[NSUserDefaults standardUserDefaults] removeObjectForKey:ExteriaPhoneInterfaceKey];
        [(ExteriaDeveloperSettingsController *)weak.target rebuild];
    }];
    ExteriaSettingsRow *phone = [ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"developer.phone", nil) subtitle:NSLocalizedString(@"developer.phone.info", nil)
                                                                    on:[defaults boolForKey:ExteriaPhoneInterfaceKey] toggle:^(BOOL on) {
        [[NSUserDefaults standardUserDefaults] setBool:on forKey:ExteriaPhoneInterfaceKey];
        if (on) [[NSUserDefaults standardUserDefaults] removeObjectForKey:ExteriaPadInterfaceKey];
        [(ExteriaDeveloperSettingsController *)weak.target rebuild];
    }];
    self.sections = [NSArray arrayWithObjects:
        [ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:[NSArray arrayWithObject:video]],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"developer.interface.header", nil) footer:NSLocalizedString(@"developer.interface.footer", nil) rows:[NSArray arrayWithObjects:classic, pad, phone, gallery, nil]],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"logs.header", nil) footer:nil rows:[NSArray arrayWithObject:logs]],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"developer.readall.header", nil) footer:nil rows:[NSArray arrayWithObject:readAll]],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"developer.badges.header", nil) footer:nil rows:[NSArray arrayWithObject:badges]],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"developer.popups", nil) footer:NSLocalizedString(@"developer.popups.info", nil) rows:popups],
        [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"developer.system", nil) footer:nil rows:system],
        [ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:[NSArray arrayWithObject:
            [ExteriaSettingsRow actionRowWithSymbol:ExteriaSymbolCloseMark() title:NSLocalizedString(@"developer.hide", nil) destructive:YES tap:^{
                ExteriaDeveloperModeSet(NO);
                /* the switches belong to the page, so hiding it puts the interface back */
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:ExteriaClassicAnywhereKey];
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:ExteriaPadInterfaceKey];
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:ExteriaPhoneInterfaceKey];
                [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaDeveloperModeDidChangeNotification object:nil];
                [((ExteriaDeveloperSettingsController *)weak.target).navigationController popViewControllerAnimated:YES];
            }]]], nil];
}

@end
