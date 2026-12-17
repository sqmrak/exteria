#import "exteria_person.h"
#import "exteria_chat_settings_controller.h"

#import "exteria_chat_preview_view.h"
#import "exteria_platform.h"
#import "exteria_theme_busy_view.h"
#import "exteria_proximity.h"
#import "exteria_gift_screen.h"
#import "exteria_app_icon.h"
#import "exteria_alert.h"
#import "exteria_app_icon_list_view.h"
#import "exteria_audio_session.h"
#import "exteria_chat_settings.h"
#import "exteria_wallpaper.h"
#import "exteria_lite_mode_controller.h"
#import "exteria_night_mode.h"
#import "exteria_night_mode_controller.h"
#import "exteria_popup_menu.h"
#import "exteria_session_content.h"
#import "exteria_settings_pages.h"
#import "exteria_symbol.h"
#import "exteria_theme_list_view.h"
#import "exteria_tab_editor.h"
#import "exteria_wallpaper_controller.h"
#import "exteria_theme.h"
#import "exteria_apple_surface.h"
#import "exteria_imported_theme.h"
#import "exteria_imported_theme_preview_controller.h"
#import "exteria_file_picker.h"
#import "exteria_font_choice.h"
#import "exteria_sheet.h"
#import "exteria_classic_chrome.h"
#import "exteria_weak_reference.h"

@interface ExteriaChatSettingsController () {
    ExteriaSession *_session;
    ExteriaWeakReference *_weak;
    /* the content settings of the account, which only the server knows: loaded when the screen opens, and the row of sensitive content waits for them */
    BOOL _contentLoaded;
    BOOL _canChangeContent;
    BOOL _sensitiveShown;
    ExteriaChatPreviewView *_preview;
    UIButton *_more;
    BOOL _interfaceScaleDirty;
}
- (void)chooseThemeFile;
- (void)customFontTapped;
- (void)chooseFontFile;
- (void)fontsChanged;
- (void)interfaceScaleLetGo;
@end

/* the duck of the theme change covers the window while the icon is written, which takes a moment and ends the app
   on the systems that restart SpringBoard; the view is kept, so its parsed animation is ready for the next change */
static ExteriaThemeBusyView *ExteriaIconBusy;
static NSTimeInterval ExteriaIconBusyShownAt;

static ExteriaThemeBusyView *ExteriaIconBusyShow(void) {
    UIView *window = ExteriaOverlayHost();
    if (!window) return nil;
    if (!ExteriaIconBusy) ExteriaIconBusy = [[ExteriaThemeBusyView alloc] initWithFrame:window.bounds];
    ExteriaIconBusy.text = NSLocalizedString(@"icon.applying", nil);
    ExteriaIconBusy.frame = window.bounds;
    ExteriaIconBusy.alpha = ExteriaReduceMotionEnabled() ? 1 : 0;
    [window addSubview:ExteriaIconBusy];
    [ExteriaIconBusy startAnimating];
    ExteriaIconBusyShownAt = [NSDate timeIntervalSinceReferenceDate];
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.22 animations:^{ ExteriaIconBusy.alpha = 1; }];
    return ExteriaIconBusy;
}

/* a change that returns at once still shows the duck for a moment, or it would flash */
static void ExteriaIconBusyHide(ExteriaThemeBusyView *busy) {
    if (!busy) return;
    NSTimeInterval left = 1.2 - ([NSDate timeIntervalSinceReferenceDate] - ExteriaIconBusyShownAt);
    [busy retain];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(left, 0) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.3 animations:^{ busy.alpha = 0; } completion:^(BOOL finished) {
            (void)finished;
            if (busy.alpha > 0) return;
            [busy stopAnimating];
            [busy removeFromSuperview];
        }];
        [busy release];
    });
}

@implementation ExteriaChatSettingsController

- (id)initWithSession:(ExteriaSession *)session {
    self = [super init];
    if (!self) return nil;
    _session = [session retain];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    self.pageTitle = NSLocalizedString(@"chatset.title", nil);
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_weak clear];
    [_weak release];
    [_session release];
    [_preview release];
    [_more release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self buildThemedViews];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(nightModeChanged) name:ExteriaNightModeDidChangeNotification object:nil];
    [self rebuild];
    [self loadContent];
}

/* the preview and the button of the menu read their colors when they are made */
- (void)buildThemedViews {
    [_preview release];
    _preview = [[ExteriaChatPreviewView alloc] init];
    ExteriaWeakReference *weak = _weak;
    _preview.heightHandler = ^{ [(ExteriaChatSettingsController *)weak.target updateRowHeights]; };
    [_more release];
    _more = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _more.frame = CGRectMake(0, 0, 44, 44);
    if (ExteriaThemeIsApple()) ExteriaAppleSurface(_more, 22);
    [_more setImage:ExteriaSymbolImage(ExteriaThemeIsApple() ? ExteriaSymbolEllipsis : ExteriaSymbolEllipsisVertical, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
    _more.accessibilityLabel = NSLocalizedString(@"settings.more", nil);
    [_more addTarget:self action:@selector(showMenu) forControlEvents:UIControlEventTouchUpInside];
    [self refreshMenu];
}

/* the page stays up when the theme changes; its views are made again in the new colors under the circle that spreads over the screen */
- (void)themeDidChange {
    [self buildThemedViews];
    [self rebuild];
}

- (UIViewController *)controllerAfterThemeChange {
    return [[[ExteriaChatSettingsController alloc] initWithSession:_session] autorelease];
}


- (void)loadContent {
    ExteriaWeakReference *weak = _weak;
    [_session loadContentSettings:^(BOOL enabled, BOOL canChange, NSString *errorName) {
        ExteriaChatSettingsController *me = weak.target;
        if (!me) return;
        if (errorName) {
            NSLog(@"exteria: the content settings did not load: %@", errorName);
            return;
        }
        me->_contentLoaded = YES;
        me->_canChangeContent = canChange;
        me->_sensitiveShown = enabled;
        [me rebuild];
    }];
}

/* the screen shows the night setup in a row, and the page of it is pushed over this one, so the row is made again when the person comes back */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.sections) [self rebuild];
}

- (void)nightModeChanged {
    if (self.isViewLoaded) [self rebuild];
}

#pragma mark rows

static NSString *ExteriaNightStateText(void) {
    switch (ExteriaNightConfig().mode) {
    case EXTERIA_NIGHT_SCHEDULED: return NSLocalizedString(@"chatset.night.scheduled", nil);
    case EXTERIA_NIGHT_ADAPTIVE: return NSLocalizedString(@"chatset.night.adaptive", nil);
    default: return NSLocalizedString(@"chatset.night.off", nil);
    }
}

/* the sizes move under the finger, so a change repaints the preview and leaves the rows alone */
- (void)textSizeMoved:(float)value {
    NSInteger size = (NSInteger)(value + 0.5f);
    if (size == ExteriaChatTextSize()) return;
    ExteriaChatSetTextSize(size);
    [self updateRowHeights];
    [self refreshMenu];
}

/* the screens are made again when the finger leaves the slider, not at every step of the drag: the rebuild takes the main thread for a moment */
- (void)interfaceScaleMoved:(float)value {
    NSInteger percent = (NSInteger)(value + 0.5f);
    if (percent == ExteriaInterfaceScaleStored()) return;
    ExteriaInterfaceScaleStore(percent);
    _interfaceScaleDirty = YES;
}

- (void)interfaceScaleLetGo {
    if (!_interfaceScaleDirty) return;
    _interfaceScaleDirty = NO;
    [self fontsChanged];
}

- (void)radiusMoved:(float)value {
    NSInteger radius = (NSInteger)(value + 0.5f);
    if (radius == ExteriaChatBubbleRadius()) return;
    ExteriaChatSetBubbleRadius(radius);
    [self refreshMenu];
}

- (void)rebuild {
    ExteriaWeakReference *weak = _weak;
    BOOL classic = ExteriaThemeIsClassic();
    NSMutableArray *sections = [NSMutableArray array];

    NSMutableArray *size = [NSMutableArray array];
    [size addObject:[ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"chatset.textsize.row", nil) format:@"%.0f" value:(float)ExteriaChatTextSize()
                                                   minimum:EXTERIA_CHAT_TEXT_SIZE_MIN maximum:EXTERIA_CHAT_TEXT_SIZE_MAX change:^(float value) {
        [(ExteriaChatSettingsController *)weak.target textSizeMoved:value];
    }]];
    if (_preview) {
        ExteriaChatPreviewView *preview = _preview;
        [size addObject:[ExteriaSettingsRow viewRowWithView:preview height:^CGFloat(CGFloat width) { return [preview heightForWidth:width]; }]];
    }
    /* the modern page has the reset in its menu; the classic one has no bar of its own to hold a menu, so the row stands under the preview */
    if (classic && ExteriaChatAppearanceChanged()) {
        ExteriaSettingsRow *reset = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolRepeat tone:ExteriaSettingsToneOrange title:NSLocalizedString(@"chatset.reset", nil) subtitle:nil
                                                                value:nil tap:^{
            ExteriaChatResetAppearance();
            [(ExteriaChatSettingsController *)weak.target rebuild];
        }];
        [size addObject:reset];
    }
    [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.textsize.header", nil) footer:nil rows:size]];

    /* the classic style is drawn by the system with its own sizes, so the scale changes nothing there and the slider is not offered */
    if (!ExteriaThemeIsClassic()) {
        ExteriaSettingsRow *interfaceScale = [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"chatset.uiscale.row", nil) format:@"%.0f%%" value:(float)ExteriaInterfaceScaleStored()
                                                                            minimum:EXTERIA_INTERFACE_SCALE_MIN maximum:EXTERIA_INTERFACE_SCALE_MAX change:^(float value) {
            [(ExteriaChatSettingsController *)weak.target interfaceScaleMoved:value];
        }];
        interfaceScale.slideEnded = ^{ [(ExteriaChatSettingsController *)weak.target interfaceScaleLetGo]; };
        [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.uiscale.header", nil) footer:nil
                                                                 rows:[NSArray arrayWithObject:interfaceScale]]];
    }

    NSMutableArray *looks = [NSMutableArray array];
    [looks addObject:[ExteriaSettingsRow rowWithSymbol:ExteriaSymbolGallery tone:ExteriaSettingsToneBlue title:NSLocalizedString(@"chatset.wallpaper", nil) subtitle:nil
                                                 value:nil tap:^{
        ExteriaChatSettingsController *me = weak.target;
        ExteriaWallpaperController *wallpapers = [[[ExteriaWallpaperController alloc] init] autorelease];
        wallpapers.session = me->_session;
        [me.navigationController pushViewController:wallpapers animated:YES];
    }]];
    if (!ExteriaThemeIsApple()) [looks addObject:[ExteriaSettingsRow rowWithSymbol:ExteriaSymbolApps tone:ExteriaSettingsTonePurple title:NSLocalizedString(@"tabedit.title", nil) subtitle:nil value:nil tap:^{
        ExteriaChatSettingsController *me = weak.target;
        if (me) [me.navigationController pushViewController:[[[ExteriaTabEditor alloc] initWithPremium:[me->_session ownPerson].premium] autorelease] animated:YES];
    }]];
    [looks addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.wallpaper.blurdefault", nil) subtitle:NSLocalizedString(@"chatset.wallpaper.blurdefault.info", nil)
                                                         on:ExteriaChatFlagGet(ExteriaChatFlagBlurWallpaper) toggle:^(BOOL on) {
        ExteriaChatFlagSet(ExteriaChatFlagBlurWallpaper, on);
        /* the wallpapers whose blur was never chosen are drawn again */
        [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaWallpaperDidChangeNotification object:nil];
    }]];
    if (looks.count) [sections addObject:[ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:looks]];

    NSMutableArray *themeRows = [NSMutableArray array];
    {
        ExteriaThemeListView *themes = [[[ExteriaThemeListView alloc] init] autorelease];
        ExteriaWeakReference *shownThemes = [ExteriaWeakReference referenceTo:themes];
        themes.chooseHandler = ^(BOOL toClassic, BOOL toDark, BOOL toOLED, BOOL toApple) {
            [(ExteriaChatSettingsController *)weak.target applyThemeClassic:toClassic dark:toDark oled:toOLED apple:toApple from:((ExteriaThemeListView *)shownThemes.target).tapPoint];
        };
        [themeRows addObject:[ExteriaSettingsRow viewRowWithView:themes height:^CGFloat(CGFloat width) { (void)width; return [ExteriaThemeListView height]; }]];
    }
    [themeRows addObject:[ExteriaSettingsRow rowWithSymbol:ExteriaSymbolBackground tone:ExteriaSettingsTonePurple title:NSLocalizedString(@"theme.import.title", nil) subtitle:nil value:nil tap:^{
        [(ExteriaChatSettingsController *)weak.target chooseThemeFile];
    }]];
    if (ExteriaThemeIsApple()) {
        [themeRows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"theme.apple.opaque", nil) subtitle:nil
                                                               on:ExteriaThemeAppleOpaque() toggle:^(BOOL on) {
            ExteriaThemeSetAppleOpaque(on);
            [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaThemeDidChangeNotification object:nil];
        }]];
    }
    NSString *themeFooter = ExteriaImportedThemeSelected(ExteriaThemeIsDark()) && !ExteriaThemeIsClassic() && !ExteriaThemeIsApple() ? NSLocalizedString(@"theme.import.active", nil) : nil;
    [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.colortheme.header", nil) footer:themeFooter rows:themeRows]];
    [sections addObject:[self fontSection]];

    if (!classic && !ExteriaThemeIsApple()) {
        ExteriaChatBubbleStyle style = ExteriaChatBubbleStyleStored();
        ExteriaSettingsRow *material = [ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(@"chatset.bubbles.material", nil)
                                                                    subtitle:nil checked:style == ExteriaChatBubbleMaterial tap:^{
            [(ExteriaChatSettingsController *)weak.target chooseBubbleStyle:ExteriaChatBubbleMaterial];
        }];
        ExteriaSettingsRow *telegram = [ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(@"chatset.bubbles.telegram", nil)
                                                                    subtitle:nil checked:style == ExteriaChatBubbleTelegram tap:^{
            [(ExteriaChatSettingsController *)weak.target chooseBubbleStyle:ExteriaChatBubbleTelegram];
        }];
        [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.bubbles.header", nil) footer:nil
                                                                 rows:[NSArray arrayWithObjects:material, telegram, nil]]];
    }

    if (!ExteriaThemeIsApple()) {
        ExteriaSettingsRow *radius = [ExteriaSettingsRow sliderRowWithTitle:NSLocalizedString(@"chatset.corners.row", nil) format:@"%.0f" value:(float)ExteriaChatBubbleRadius()
                                                                    minimum:EXTERIA_CHAT_BUBBLE_RADIUS_MIN maximum:EXTERIA_CHAT_BUBBLE_RADIUS_MAX change:^(float value) {
            [(ExteriaChatSettingsController *)weak.target radiusMoved:value];
        }];
        [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.corners.header", nil) footer:nil rows:[NSArray arrayWithObject:radius]]];

        ExteriaChatListStyle style = ExteriaChatListStyleStored();
        ExteriaSettingsRow *two = [ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(@"chatset.list.two", nil) subtitle:nil checked:style == ExteriaChatListTwoLines tap:^{
            [(ExteriaChatSettingsController *)weak.target chooseListStyle:ExteriaChatListTwoLines];
        }];
        ExteriaSettingsRow *three = [ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(@"chatset.list.three", nil) subtitle:nil checked:style == ExteriaChatListThreeLines tap:^{
            [(ExteriaChatSettingsController *)weak.target chooseListStyle:ExteriaChatListThreeLines];
        }];
        [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.list.header", nil) footer:nil rows:[NSArray arrayWithObjects:two, three, nil]]];
    }

    [sections addObject:[self swipeSection]];
    [sections addObject:[self recordLockSection]];
    [sections addObject:[self lastSeenSection]];
    /* ios 10.3 has the call; older systems change the icon only through a bundle the app can write, which a jailbreak install gives, and the row says so
       where it does not */
    if (ExteriaAlternateIconNames().count > 0) {
        ExteriaAppIconListView *icons = [[[ExteriaAppIconListView alloc] init] autorelease];
        ExteriaAppIconMode mode = ExteriaAppIconCurrentMode();
        icons.enabled = mode != ExteriaAppIconUnavailable;
        /* the list holds the handler, so the handler holds the list only through a reference that does not keep it alive */
        ExteriaWeakReference *shown = [ExteriaWeakReference referenceTo:icons];
        icons.chooseHandler = ^(NSString *name) {
            /* before ios 10.3 the change ends with SpringBoard starting again, which takes the app with it */
            void (^change)(void) = ^{
                /* a rebuild of the page lets the list go while the change is running, so the change keeps the list until it ends */
                ExteriaAppIconListView *list = [(ExteriaAppIconListView *)shown.target retain];
                list.enabled = NO;
                ExteriaThemeBusyView *busy = ExteriaIconBusyShow();
                ExteriaSetAlternateIcon(name, ^(NSError *error) {
                    ExteriaIconBusyHide(busy);
                    list.enabled = YES;
                    [list refreshSelection];
                    if (!error) { [list release]; return; }
                    NSLog(@"exteria: the app icon was not changed: %@", error);
                    NSString *detail = [NSString stringWithFormat:@"%@\n\n%@ (%@ %ld)", NSLocalizedString(@"chatset.appicon.failed", nil), error.localizedDescription, error.domain, (long)error.code];
                    if (mode == ExteriaAppIconNative && ExteriaAppIconCanRewrite()) {
                        NSString *question = [detail stringByAppendingFormat:@"\n\n%@", NSLocalizedString(@"chatset.appicon.restart.message", nil)];
                        ExteriaConfirm(nil, question, NSLocalizedString(@"chatset.appicon.restart.action", nil), ^{
                            ExteriaAppIconListView *fallbackList = [list retain];
                            fallbackList.enabled = NO;
                            ExteriaThemeBusyView *fallbackBusy = ExteriaIconBusyShow();
                            ExteriaRewriteAppIcon(name, ^(NSError *rewriteError) {
                                ExteriaIconBusyHide(fallbackBusy);
                                fallbackList.enabled = YES;
                                [fallbackList refreshSelection];
                                [fallbackList release];
                                if (rewriteError) ExteriaGiftAlert(nil, rewriteError.localizedDescription);
                            });
                        });
                    } else {
                        ExteriaGiftAlert(nil, detail);
                    }
                    [list release];
                });
            };
            if (ExteriaAppIconCurrentMode() == ExteriaAppIconRewrite) {
                ExteriaConfirm(nil, NSLocalizedString(@"chatset.appicon.restart.message", nil), NSLocalizedString(@"chatset.appicon.restart.action", nil), change);
            } else {
                change();
            }
        };
        NSString *footer = mode == ExteriaAppIconUnavailable ? NSLocalizedString(@"chatset.appicon.jailbreak", nil) : nil;
        [sections addObject:[ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.appicon", nil) footer:footer rows:[NSArray arrayWithObject:
            [ExteriaSettingsRow viewRowWithView:icons height:^CGFloat(CGFloat width) { (void)width; return [ExteriaAppIconListView height]; }]]]];
    }

    ExteriaSettingsRow *night = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolMoon tone:ExteriaSettingsTonePurple title:NSLocalizedString(@"chatset.night", nil)
                                                         subtitle:ExteriaNightStateText() value:nil tap:^{
        [[(ExteriaChatSettingsController *)weak.target navigationController] pushViewController:[[[ExteriaNightModeController alloc] init] autorelease] animated:YES];
    }];
    ExteriaSettingsRow *animations = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolPlay tone:ExteriaSettingsToneCyan title:NSLocalizedString(@"chatset.animations", nil)
                                                              subtitle:NSLocalizedString(@"chatset.animations.info", nil) value:nil tap:^{
        [[(ExteriaChatSettingsController *)weak.target navigationController] pushViewController:[[[ExteriaLiteModeSettingsController alloc] init] autorelease] animated:YES];
    }];
    [sections addObject:[ExteriaSettingsSection sectionWithHeader:nil footer:nil rows:[NSArray arrayWithObjects:night, animations, nil]]];
    [sections addObject:[self mediaSection]];
    [sections addObject:[self otherSection]];

    self.sections = sections;
    [self reloadSettings];
    [self refreshMenu];
}

#pragma mark sections



/* what a swipe to the left on a chat does: the archive until another is chosen */
- (ExteriaSettingsSection *)swipeSection {
    ExteriaWeakReference *weak = _weak;
    ExteriaChatSwipe current = ExteriaChatSwipeStored();
    static NSString *const keys[] = {@"chatset.swipe.archive", @"chatset.swipe.pin", @"chatset.swipe.read", @"chatset.swipe.mute", @"chatset.swipe.delete", @"chatset.swipe.folders"};
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(keys) / sizeof(keys[0]); ++i) {
        [rows addObject:[ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(keys[i], nil) subtitle:nil checked:(NSUInteger)current == i tap:^{
            ExteriaChatSetSwipe((ExteriaChatSwipe)i);
            [(ExteriaChatSettingsController *)weak.target rebuild];
        }]];
    }
    return [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.swipe.header", nil) footer:NSLocalizedString(@"chatset.swipe.info", nil) rows:rows];
}

/* how the status line of a person shows when they were last online: as a time ago while it is under a day (7 h ago), or always as the time itself (last seen at 12:54) */
- (ExteriaSettingsSection *)lastSeenSection {
    ExteriaWeakReference *weak = _weak;
    BOOL relative = ExteriaChatFlagGet(ExteriaChatFlagRelativeSeen);
    static NSString *const keys[] = {@"chatset.seen.exact", @"chatset.seen.relative"};
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2; ++i) {
        BOOL value = i == 1;
        [rows addObject:[ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(keys[i], nil) subtitle:nil checked:relative == value tap:^{
            ExteriaChatFlagSet(ExteriaChatFlagRelativeSeen, value);
            [(ExteriaChatSettingsController *)weak.target rebuild];
        }]];
    }
    return [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.seen.header", nil) footer:NSLocalizedString(@"chatset.seen.info", nil) rows:rows];
}

/* how long a held record button waits before the recording locks by itself */
- (ExteriaSettingsSection *)recordLockSection {
    ExteriaWeakReference *weak = _weak;
    NSInteger current = ExteriaChatRecordLockSeconds();
    static const NSInteger seconds[] = {0, 3, 5, 10, 15};
    static NSString *const keys[] = {@"chatset.reclock.off", @"chatset.reclock.3", @"chatset.reclock.5", @"chatset.reclock.10", @"chatset.reclock.15"};
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof(keys) / sizeof(keys[0]); ++i) {
        NSInteger value = seconds[i];
        [rows addObject:[ExteriaSettingsRow checkRowWithTitle:NSLocalizedString(keys[i], nil) subtitle:nil checked:current == value tap:^{
            ExteriaChatSetRecordLockSeconds(value);
            [(ExteriaChatSettingsController *)weak.target rebuild];
        }]];
    }
    return [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.reclock.header", nil) footer:NSLocalizedString(@"chatset.reclock.info", nil) rows:rows];
}

/* media and sound; the ear features only exist where there is a sensor to hear the ear with, "raise to speak"
   waits for "raise to listen" as in the original */
- (ExteriaSettingsSection *)mediaSection {
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.nexttap", nil) subtitle:NSLocalizedString(@"chatset.nexttap.info", nil)
                                                        on:ExteriaChatNextMediaTap() toggle:^(BOOL on) { ExteriaChatSetNextMediaTap(on); }]];
    if (ExteriaProximityAvailable()) {
        ExteriaWeakReference *weak = _weak;
        [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.raiselisten", nil) subtitle:NSLocalizedString(@"chatset.raiselisten.info", nil)
                                                            on:ExteriaChatRaiseToListen() toggle:^(BOOL on) {
            ExteriaChatSetRaiseToListen(on);
            [(ExteriaChatSettingsController *)weak.target rebuild];
        }]];
        if (ExteriaChatRaiseToListen()) {
            [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.raisespeak", nil) subtitle:NSLocalizedString(@"chatset.raisespeak.info", nil)
                                                                on:ExteriaChatRaiseToSpeak() toggle:^(BOOL on) { ExteriaChatSetRaiseToSpeak(on); }]];
        }
    }
    [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.pauserecord", nil) subtitle:NSLocalizedString(@"chatset.pauserecord.info", nil)
                                                        on:ExteriaChatPauseMusicOnRecord() toggle:^(BOOL on) { ExteriaChatSetPauseMusicOnRecord(on); }]];
    [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.pausemedia", nil) subtitle:nil
                                                        on:ExteriaChatPauseMusicOnMedia() toggle:^(BOOL on) { ExteriaChatSetPauseMusicOnMedia(on); }]];
    if (ExteriaAudioSessionCanUseBluetoothMicrophone()) {
        ExteriaWeakReference *weak = _weak;
        BOOL bluetooth = ExteriaChatRecordViaBluetooth();
        [rows addObject:[ExteriaSettingsRow rowWithTitle:NSLocalizedString(@"chatset.mic", nil) value:NSLocalizedString(bluetooth ? @"chatset.mic.bluetooth" : @"chatset.mic.builtin", nil) tap:^{
            ExteriaChatSettingsController *me = weak.target;
            if (!me) return;
            NSArray *options = [NSArray arrayWithObjects:NSLocalizedString(@"chatset.mic.builtin", nil), NSLocalizedString(@"chatset.mic.bluetooth", nil), nil];
            ExteriaSettingsChoose(me, NSLocalizedString(@"chatset.mic", nil), options, ^(NSUInteger index) {
                ExteriaChatSetRecordViaBluetooth(index == 1);
                [(ExteriaChatSettingsController *)weak.target rebuild];
            });
        }]];
    }
    return [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.media.header", nil) footer:nil rows:rows];
}







/* other settings; "show 18+ materials" is the account's own setting on the server and is offered only when the
   server says this account may change it; Direct Share and the distance units are Android's share sheet and a map
   the app does not have */
- (ExteriaSettingsSection *)otherSection {
    ExteriaWeakReference *weak = _weak;
    NSMutableArray *rows = [NSMutableArray array];
    if (_contentLoaded && _canChangeContent) {
        [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.sensitive", nil) subtitle:NSLocalizedString(@"chatset.sensitive.info", nil)
                                                            on:_sensitiveShown toggle:^(BOOL on) {
            [(ExteriaChatSettingsController *)weak.target setSensitive:on];
        }]];
    }
    [rows addObject:[ExteriaSettingsRow switchRowWithTitle:NSLocalizedString(@"chatset.sendenter", nil) subtitle:nil on:ExteriaChatSendByEnter() toggle:^(BOOL on) {
        ExteriaChatSetSendByEnter(on);
    }]];
    return [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"chatset.other.header", nil) footer:nil rows:rows];
}

- (void)setSensitive:(BOOL)on {
    ExteriaWeakReference *weak = _weak;
    _sensitiveShown = on;
    [_session setSensitiveContent:on completion:^(NSString *errorName) {
        ExteriaChatSettingsController *me = weak.target;
        if (!me || !errorName) return;
        /* the server refused, so the switch goes back to what it has */
        NSLog(@"exteria: the sensitive content setting was refused: %@", errorName);
        me->_sensitiveShown = !on;
        ExteriaGiftAlert(nil, ExteriaGiftErrorText(errorName));
        [me rebuild];
    }];
}

#pragma mark font

- (ExteriaSettingsSection *)fontSection {
    ExteriaWeakReference *weak = _weak;
    NSString *custom = ExteriaFontCustomName();
    ExteriaSettingsRow *row = [ExteriaSettingsRow rowWithSymbol:ExteriaSymbolDocument tone:ExteriaSettingsTonePurple title:NSLocalizedString(@"font.custom", nil) subtitle:nil
                                                value:custom ? custom : NSLocalizedString(@"font.custom.none", nil) tap:^{
        [(ExteriaChatSettingsController *)weak.target customFontTapped];
    }];
    return [ExteriaSettingsSection sectionWithHeader:NSLocalizedString(@"font.header", nil) footer:nil rows:[NSArray arrayWithObject:row]];
}

- (void)customFontTapped {
    if (!ExteriaFontCustomName()) {
        [self chooseFontFile];
        return;
    }
    ExteriaWeakReference *weak = _weak;
    [ExteriaSheet presentInView:self.view.window title:ExteriaFontCustomName() message:nil
                        options:[NSArray arrayWithObjects:NSLocalizedString(@"font.change", nil), NSLocalizedString(@"font.remove", nil), nil]
                    destructive:[NSIndexSet indexSetWithIndex:1] cancelTitle:NSLocalizedString(@"shiro.close", nil) handler:^(NSUInteger index) {
        ExteriaChatSettingsController *me = weak.target;
        if (!me) return;
        if (index == 0) {
            [me chooseFontFile];
        } else if (index == 1) {
            ExteriaFontRemoveCustom();
            [me fontsChanged];
        }
    }];
}

- (void)chooseFontFile {
    ExteriaWeakReference *weak = _weak;
    ExteriaFilePicker *picker = [[[ExteriaFilePicker alloc] initWithDirectory:nil handler:^(NSString *path) {
        ExteriaChatSettingsController *me = weak.target;
        if (!me) return;
        NSString *failure = ExteriaFontImportCustom(path);
        if (failure) ExteriaShowNotice(NSLocalizedString(@"font.header", nil), failure);
        else [me fontsChanged];
    } cancel:nil] autorelease];
    picker.extensions = [NSArray arrayWithObjects:@"ttf", @"otf", nil];
    picker.rootTitle = NSLocalizedString(@"font.pick.title", nil);
    picker.searchPlaceholder = NSLocalizedString(@"font.pick.search", nil);
    picker.emptyText = NSLocalizedString(@"font.pick.empty", nil);
    picker.fileSymbol = ExteriaSymbolDocument;
    UINavigationController *navigation = [[[UINavigationController alloc] initWithRootViewController:picker] autorelease];
    if (ExteriaThemeIsClassic()) ExteriaClassicStyleNavigationBar(navigation.navigationBar);
    [self presentViewController:navigation animated:YES completion:nil];
}

/* every screen asks for its fonts when it is built, so the main controller builds them again, from the row that was touched */
- (void)fontsChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaThemeDidChangeNotification object:nil
                                                      userInfo:[NSDictionary dictionaryWithObject:[NSValue valueWithCGPoint:self.selectPoint] forKey:ExteriaThemeOriginKey]];
}

#pragma mark actions

- (void)chooseThemeFile {
    /* the same browser as the one that picks a file to send, asking for a theme: only folders and .tgios-theme files show, and the one that is tapped opens its preview */
    ExteriaWeakReference *weak = _weak;
    ExteriaFilePicker *picker = [[[ExteriaFilePicker alloc] initWithDirectory:nil handler:^(NSString *path) {
        ExteriaChatSettingsController *me = weak.target;
        if (me) [ExteriaImportedThemePreviewController openURL:[NSURL fileURLWithPath:path] fromController:me];
    } cancel:nil] autorelease];
    picker.extensions = [NSArray arrayWithObject:@"tgios-theme"];
    picker.rootTitle = NSLocalizedString(@"theme.pick.title", nil);
    picker.searchPlaceholder = NSLocalizedString(@"theme.pick.search", nil);
    picker.emptyText = NSLocalizedString(@"theme.import.empty", nil);
    picker.fileSymbol = ExteriaSymbolBackground;
    UINavigationController *navigation = [[[UINavigationController alloc] initWithRootViewController:picker] autorelease];
    if (ExteriaThemeIsClassic()) ExteriaClassicStyleNavigationBar(navigation.navigationBar);
    [self presentViewController:navigation animated:YES completion:nil];
}


/* the colors spread from the point that was touched */
- (void)applyThemeClassic:(BOOL)classic dark:(BOOL)dark oled:(BOOL)oled apple:(BOOL)apple from:(CGPoint)origin {
    if (!apple) ExteriaImportedThemeUseBuiltin(dark);
    ExteriaThemeStoreClassic(classic);
    ExteriaThemeStoreApple(apple);
    ExteriaThemeStoreDark(dark);
    ExteriaThemeStoreOLED(oled);
    [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaThemeDidChangeNotification object:nil
                                                      userInfo:[NSDictionary dictionaryWithObject:[NSValue valueWithCGPoint:origin] forKey:ExteriaThemeOriginKey]];
}

- (void)chooseBubbleStyle:(ExteriaChatBubbleStyle)style {
    if (style == ExteriaChatBubbleStyleStored()) return;
    ExteriaChatSetBubbleStyle(style);
    [self rebuild];
}

- (void)chooseListStyle:(ExteriaChatListStyle)style {
    if (style == ExteriaChatListStyleStored()) return;
    ExteriaChatSetListStyle(style);
    [self rebuild];
}

/* the menu of the screen has one entry, which puts the size and the corners back, and it only exists while they differ from the defaults */
- (void)refreshMenu {
    /* the classic page has no bar of its own to hold the button, and the button would sit in the corner of the screen */
    if (ExteriaThemeIsClassic()) return;
    self.barViews = ExteriaChatAppearanceChanged() ? [NSArray arrayWithObject:_more] : [NSArray array];
}

- (void)showMenu {
    ExteriaWeakReference *weak = _weak;
    ExteriaSymbol symbols[] = {ExteriaSymbolRotate};
    ExteriaPopupMenu *menu = [[[ExteriaPopupMenu alloc] initWithTitles:[NSArray arrayWithObject:NSLocalizedString(@"chatset.reset", nil)] symbols:symbols
                                                               handler:^(NSUInteger index) {
        (void)index;
        ExteriaChatSettingsController *me = weak.target;
        if (!me) return;
        ExteriaChatResetAppearance();
        [me rebuild];
    }] autorelease];
    [menu showInView:self.view anchor:CGPointMake(CGRectGetMaxX(_more.frame) - 6, CGRectGetMaxY(_more.frame) - 8)];
}

@end
