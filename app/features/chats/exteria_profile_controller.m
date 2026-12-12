#import "exteria_developers.h"
#import "exteria_alert_view.h"
#import "exteria_emoji_label.h"
#import "exteria_gift_folder_bar.h"
#import "exteria_profile_backdrop_view.h"
#import "exteria_profile_colors.h"
#import "exteria_custom_emoji.h"
#import "exteria_lite_mode.h"
#import "exteria_image_decoder.h"
#import "exteria_lottie_view.h"
#import "exteria_animation.h"
#import "exteria_text_filter.h"
#import "exteria_profile_controller.h"
#import "exteria_profile_identity_view.h"
#import "exteria_chat_settings.h"
#import "exteria_name_badge.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_avatar_view.h"
#import "exteria_alert.h"
#import "exteria_accounts.h"
#import "exteria_avatar_viewer.h"
#import "exteria_profile_hero_view.h"
#import "exteria_channel_card.h"
#import "exteria_chat_controller.h"
#import "exteria_info_card_view.h"
#import "exteria_profile_qr_controller.h"
#import "exteria_row_icon.h"
#import "exteria_contact_picker_controller.h"
#import "exteria_avatar_viewer.h"
#import "exteria_dialog.h"
#import "exteria_gift_catalog_controller.h"
#import "exteria_gift_detail_controller.h"
#import "exteria_gift_grid_view.h"
#import "exteria_person.h"
#import "exteria_popup_menu.h"
#import "exteria_music_list_controller.h"
#import "exteria_music_pill.h"
#import "exteria_pill_tabs_view.h"
#import "exteria_platform.h"
#import "exteria_profile_edit_controller.h"
#import "exteria_profile_feed.h"
#import "exteria_rating_view.h"
#import "exteria_profile_photo_picker.h"
#import "exteria_session_profile.h"
#import "exteria_sheet.h"
#import "exteria_story_viewer_controller.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"
#import "exteria_apple_surface.h"
#import "exteria_time.h"
#import "exteria_wave_background_view.h"
#import "exteria_weak_reference.h"

#define BAR_HEIGHT 44.0
#define ACTION_HEIGHT (ExteriaThemeIsApple() ? 60.0 : 70.0)
#define ACTION_GAP 8.0
#define INFO_ROW 62.0
#define GAP 14.0
#define SEND_HEIGHT 48.0

/* the edit action under the profile */
@interface ExteriaProfileAction : UIControl {
    UIImageView *_icon;
    UILabel *_caption;
    ExteriaSymbol _symbol;
    BOOL _onPhoto;
    UIColor *_ink;
}
- (id)initWithSymbol:(ExteriaSymbol)symbol title:(NSString *)title;
/* the card stands on the wide photo: a dark veil for its plate and white for the symbol and the word; NO puts the colors of the screen back */
- (void)setOnPhoto:(BOOL)onPhoto;
/* the card on the colored ground of a collectible profile: a dark veil for the plate and the ink of the profile for the symbol and the word; nil puts the colors of the screen back */
- (void)setInk:(UIColor *)ink;
@end

@implementation ExteriaProfileAction

- (id)initWithSymbol:(ExteriaSymbol)symbol title:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    ExteriaAttachBounce(self, 0.06);
    self.backgroundColor = ExteriaColorCard();
    self.layer.cornerRadius = ExteriaThemeIsApple() ? 11 : 14;
    _symbol = symbol;
    _icon = [[UIImageView alloc] initWithImage:ExteriaSymbolImage(symbol, 24, ExteriaColorAccent())];
    _icon.contentMode = UIViewContentModeCenter;
    [self addSubview:_icon];
    _caption = [[UILabel alloc] init];
    _caption.backgroundColor = [UIColor clearColor];
    _caption.textAlignment = ExteriaTextAlignmentCenter;
    _caption.font = ExteriaThemeIsApple() ? ExteriaFontRegular(12) : ExteriaFontMedium(13);
    _caption.textColor = ExteriaThemeIsApple() ? ExteriaColorAccent() : ExteriaColorTitle();
    _caption.adjustsFontSizeToFitWidth = YES;
    _caption.text = title;
    [self addSubview:_caption];
    self.accessibilityLabel = title;
    return self;
}

- (void)setOnPhoto:(BOOL)onPhoto {
    if (onPhoto == _onPhoto) return;
    _onPhoto = onPhoto;
    [self applyColors];
}

- (void)setInk:(UIColor *)ink {
    if (ink == _ink) return;
    [_ink release];
    _ink = [ink retain];
    [self applyColors];
}

/* the wide photo and the colored ground both want a veil and light ink, the plain screen the card colors */
- (void)applyColors {
    UIColor *ink = _onPhoto ? [UIColor whiteColor] : _ink;
    self.backgroundColor = ink ? [UIColor colorWithWhite:0 alpha:0.32f] : ExteriaColorCard();
    _icon.image = ExteriaSymbolImage(_symbol, 24, ink ? ink : ExteriaColorAccent());
    _caption.textColor = ink ?: (ExteriaThemeIsApple() ? ExteriaColorAccent() : ExteriaColorTitle());
}

- (void)dealloc {
    [_ink release];
    [_icon release];
    [_caption release];
    [super dealloc];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    /* a tall button, the icon over its word, as the three buttons under the photo are */
    if (size.height >= 60) {
        CGFloat top = floor((size.height - 46) / 2);
        _icon.frame = CGRectMake(floor((size.width - 28) / 2), top, 28, 28);
        _caption.frame = CGRectMake(4, size.height - 26, size.width - 8, 18);
        return;
    }
    CGFloat text = MIN(MAX(0, size.width - 52), ceil([_caption sizeThatFits:CGSizeMake(size.width, 24)].width));
    CGFloat left = floor((size.width - text - 28) / 2);
    _icon.frame = CGRectMake(left, (size.height - 22) / 2, 22, 22);
    _caption.frame = CGRectMake(left + 28, 0, text, size.height);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.6 : 1;
}

@end

@interface ExteriaProfileController () <ExteriaGiftGridDelegate, ExteriaGiftFolderBarDelegate> {
    ExteriaGiftFolderBar *_folderBar;
    ExteriaSession *_session;
    CGFloat _bottomInset;
    ExteriaAvatarCache *_avatars;
    ExteriaMediaCache *_media;
    ExteriaWaveBackgroundView *_backdrop;
    /* the colored ground behind the head when the account wears a collectible color or status, and the ink the head wears on it */
    ExteriaProfileBackdropView *_ground;
    UIColor *_groundInk;
    /* the emoji status when it moves: drawn over the still picture the name already holds, at the place the name leaves for it */
    ExteriaLottieView *_statusAnimation;
    long long _statusAnimationDocument;
    NSUInteger _statusAnimationToken;
    UIView *_bar;
    BOOL _barFilled;
    UILabel *_titleLabel;
    ExteriaEmojiLabel *_barName;
    UILabel *_barStatus;
    ExteriaGiftGridView *_grid;
    UIView *_head;
    ExteriaProfileIdentityView *_identity;
    ExteriaAvatarView *_avatar;
    ExteriaEmojiLabel *_name;
    UILabel *_status;
    ExteriaRatingBadge *_ratingBadge;
    ExteriaProfileAction *_editAction;
    ExteriaProfileAction *_photoAction;
    ExteriaProfileHeroView *_hero;
    ExteriaProfileAction *_settingsAction;
    ExteriaInfoCardView *_info;
    UIActivityIndicatorView *_spinner;
    ExteriaPillTabsView *_tabs;
    UILabel *_empty;
    UIButton *_send;
    UILabel *_toast;
    ExteriaProfileFeed *_feeds[3];
    NSUInteger _tab;
    ExteriaPerson *_person;
    NSString *_about;
    ExteriaFullUser *_full;
    ExteriaMusicPill *_music;
    ExteriaChannelCard *_channelCard;
    UIButton *_qrButton;
    UIButton *_moreButton;
    UIImage *_starsImage;
    ExteriaStickerLibrary *_stickerLibrary;
    ExteriaWeakReference *_weak;
    CGFloat _headHeight;
    /* the photo opened wide in the head: the frame it was a circle in, the height it grows to, and whether it is open (a closing one is still in the head until its frame has shrunk) */
    CGRect _heroCircle;
    CGFloat _heroHeight;
    BOOL _heroOpen;
    BOOL _heroMoving;
    BOOL _viewerWanted;
    CGFloat _headWidth;
    BOOL _working;
    BOOL _uploading;
}
@end

@implementation ExteriaProfileController

@synthesize delegate = _delegate;
@synthesize bottomInset = _bottomInset;
@synthesize avatars = _avatars;
@synthesize media = _media;
@synthesize stickerLibrary = _stickerLibrary;

- (id)initWithSession:(ExteriaSession *)session {
    self = [super init];
    if (!self) return nil;
    _session = [session retain];
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    _about = [@"" copy];
    return self;
}

/* a tap on the photo opens it wide inside the head: the circle grows to the width of the screen, the buttons ride up over its lower edge, and everything under it moves down; the head scrolls with
   the rest of the screen */
- (void)openHero {
    if (_hero || !_person || _heroMoving) return;
    /* with no photo there is nothing to open wide, and the viewer would be a black screen */
    if (!_person.photo && !_full.publicPhoto) return;
    ExteriaProfileHeroView *hero = [[[ExteriaProfileHeroView alloc] initWithSession:_session dialog:[ExteriaDialog savedMessagesWithPerson:_person] avatars:_avatars media:_media] autorelease];
    hero.name.text = _name.text;
    hero.name.entities = _name.entities;
    hero.status.text = _status.text;
    hero.publicPhoto = _full.publicPhoto;
    [hero setRatingLevel:_ratingBadge.hidden ? 0 : _ratingBadge.level target:self action:@selector(openRating)];
    _heroCircle = [_identity convertRect:_avatar.frame toView:_head];
    _heroHeight = [ExteriaProfileHeroView heightForWidth:_grid.bounds.size.width screenHeight:self.view.bounds.size.height];
    hero.frame = _heroCircle;
    hero.stripTop = ExteriaLayoutInsets(self).top + 8;
    hero.layer.cornerRadius = _heroCircle.size.width / 2;
    [hero beginMove];
    [_head insertSubview:hero belowSubview:_photoAction];
    _hero = [hero retain];
    _heroOpen = YES;
    _heroMoving = YES;
    BOOL motion = !ExteriaReduceMotionEnabled();
    [hero animateCornerTo:0 duration:motion ? 0.38 : 0];
    [UIView animateWithDuration:motion ? 0.38 : 0 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        for (ExteriaProfileAction *action in [NSArray arrayWithObjects:_photoAction, _editAction, _settingsAction, nil]) [action setOnPhoto:YES];
        _identity.alpha = 0;
        _statusAnimation.alpha = 0;
        _titleLabel.alpha = 0;
        [self layoutHead];
    } completion:^(BOOL finished) {
        (void)finished;
        _heroMoving = NO;
        _identity.hidden = YES;
        [_hero finishOpen];
        if (_viewerWanted) {
            _viewerWanted = NO;
            [self openAvatarViewer];
        }
    }];
}

/* another tab takes the screen: the photo shrinks back to its circle while the tab slides away, so it is not left wide when the person comes back */
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_statusAnimation setPlaying:NO];
    if (_heroOpen && !_heroMoving) [self closeHero];
}

/* the photos on the whole screen; the arrow of the viewer comes back to the wide photo, which stays open under it */
/* a long pull goes through the whole opening of the wide photo in one drag: the part that came while it opened is kept, or the photos would ask for a second pull */
- (BOOL)holdsPullWhileOpening:(CGFloat)pull {
    if (!_heroMoving) return NO;
    if (_heroOpen && pull > 130) _viewerWanted = YES;
    return YES;
}

/* the screen's own swipes: a pull down opens the photo wide, a longer one opens the photos, and scrolling up closes the wide photo */
- (void)heroFollowsPull:(CGFloat)pull {
    if ([self holdsPullWhileOpening:pull]) return;
    if (!_hero) {
        if (pull > 60) [self openHero];
    } else if (_heroOpen) {
        if (pull > 130) [self openAvatarViewer];
        else if (-pull > 90) [self closeHero];
    }
}

- (void)openAvatarViewer {
    if (!_hero || !_heroOpen || _heroMoving || self.presentedViewController) return;
    ExteriaAvatarViewer *viewer = [[[ExteriaAvatarViewer alloc] initWithSession:_session dialog:[ExteriaDialog savedMessagesWithPerson:_person] avatars:_avatars media:_media] autorelease];
    viewer.title = _person.name;
    viewer.publicPhoto = _full.publicPhoto;
    viewer.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:viewer animated:YES completion:nil];
}

- (void)closeHero {
    if (!_hero || !_heroOpen || _heroMoving) return;
    _heroMoving = YES;
    _heroOpen = NO;
    _identity.hidden = NO;
    [_hero beginClose];
    BOOL motion = !ExteriaReduceMotionEnabled();
    [_hero animateCornerTo:_heroCircle.size.width / 2 duration:motion ? 0.38 : 0];
    [UIView animateWithDuration:motion ? 0.38 : 0 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        for (ExteriaProfileAction *action in [NSArray arrayWithObjects:_photoAction, _editAction, _settingsAction, nil]) [action setOnPhoto:NO];
        _identity.alpha = 1;
        _statusAnimation.alpha = 1;
        _titleLabel.alpha = 1;
        [self layoutHead];
    } completion:^(BOOL finished) {
        (void)finished;
        _heroMoving = NO;
        [_hero removeFromSuperview];
        [_hero release];
        _hero = nil;
    }];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ExteriaChatSettingsDidChangeNotification object:nil];
    [_weak clear];
    [_weak release];
    _grid.delegate = nil;
    [_session release];
    [_avatars release];
    [_media release];
    [_stickerLibrary release];
    [_full release];
    [_music release];
    [_channelCard release];
    [_qrButton release];
    [_moreButton release];
    [_starsImage release];
    [_backdrop release];
    [_ground release];
    [_groundInk release];
    [_statusAnimation release];
    [_bar release];
    [_titleLabel release];
    [_barName release];
    [_barStatus release];
    [_grid release];
    [_head release];
    [_identity release];
    [_avatar release];
    [_name release];
    [_status release];
    [_ratingBadge release];
    [_editAction release];
    [_photoAction release];
    [_hero release];
    [_settingsAction release];
    for (int i = 0; i < 3; ++i) [_feeds[i] release];
    [_info release];
    [_spinner release];
    _folderBar.delegate = nil;
    [_folderBar release];
    [_tabs release];
    [_empty release];
    [_send release];
    [_toast release];
    [_person release];
    [_about release];
    [super dealloc];
}

static UILabel *ExteriaProfileLabel(UIColor *color, UIFont *font, NSInteger alignment) {
    UILabel *label = [[UILabel alloc] init];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = color;
    label.font = font;
    label.textAlignment = alignment;
    return label;
}

- (void)loadView {
    UIView *root = [[[UIView alloc] initWithFrame:[[UIScreen mainScreen] bounds]] autorelease];
    root.backgroundColor = ExteriaColorScreen();
    root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view = root;

    _backdrop = [[ExteriaWaveBackgroundView alloc] initWithFrame:root.bounds];
    _backdrop.plain = YES;
    _backdrop.animated = YES;
    [root addSubview:_backdrop];

    _grid = [[ExteriaGiftGridView alloc] initWithMedia:_media];
    _grid.avatars = _avatars;
    _grid.delegate = self;
    [root addSubview:_grid];

    _head = [[UIView alloc] init];
    _head.backgroundColor = [UIColor clearColor];
    /* the photo, the camera, the name and the line under it are the block that the settings screen shows too, so both lay out the same */
    _identity = [[ExteriaProfileIdentityView alloc] init];
    [_identity.avatarHit addTarget:self action:@selector(openHero) forControlEvents:UIControlEventTouchUpInside];
    [_identity.badge addTarget:self action:@selector(choosePhoto) forControlEvents:UIControlEventTouchUpInside];
    [_head addSubview:_identity];
    _avatar = [_identity.avatar retain];
    _name = [_identity.name retain];
    _status = [_identity.line retain];
    _status.text = NSLocalizedString(@"profile.online", nil);
    _ratingBadge = [[ExteriaRatingBadge alloc] initWithFrame:CGRectZero];
    _ratingBadge.hidden = YES;
    [_ratingBadge addTarget:self action:@selector(openRating) forControlEvents:UIControlEventTouchUpInside];
    [_identity addSubview:_ratingBadge];

    /* the photo is picked here, so the camera on the picture that the settings screen keeps is not drawn on this one */
    _identity.badge.hidden = YES;
    _photoAction = [[ExteriaProfileAction alloc] initWithSymbol:ExteriaSymbolCameraPlus title:NSLocalizedString(@"profile.choosephoto", nil)];
    [_photoAction addTarget:self action:@selector(choosePhoto) forControlEvents:UIControlEventTouchUpInside];
    [_head addSubview:_photoAction];
    _editAction = [[ExteriaProfileAction alloc] initWithSymbol:ExteriaSymbolCompose title:NSLocalizedString(@"profile.edit", nil)];
    [_editAction addTarget:self action:@selector(editProfile) forControlEvents:UIControlEventTouchUpInside];
    [_head addSubview:_editAction];
    _settingsAction = [[ExteriaProfileAction alloc] initWithSymbol:ExteriaSymbolGear title:NSLocalizedString(@"tab.settings", nil)];
    [_settingsAction addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    [_head addSubview:_settingsAction];

    _music = [[ExteriaMusicPill alloc] init];
    _music.media = self.media;
    [_music addTarget:self action:@selector(openMusic) forControlEvents:UIControlEventTouchUpInside];
    ExteriaWeakReference *musicMe = _weak;
    _music.contentHandler = ^{ [(ExteriaProfileController *)musicMe.target layoutHead]; };
    [_head addSubview:_music];

    _channelCard = [[ExteriaChannelCard alloc] init];
    _channelCard.hidden = YES;
    [_channelCard addTarget:self action:@selector(openChannel) forControlEvents:UIControlEventTouchUpInside];
    [_head addSubview:_channelCard];

    _info = [[ExteriaInfoCardView alloc] init];
    ExteriaWeakReference *infoMe = _weak;
    _info.copyHandler = ^{ [(ExteriaProfileController *)infoMe.target toast:NSLocalizedString(@"profile.copied", nil)]; };
    [_head addSubview:_info];

    _tabs = [[ExteriaPillTabsView alloc] initWithTitles:[NSArray arrayWithObjects:NSLocalizedString(@"profile.tab.stories", nil),
                                                         NSLocalizedString(@"profile.tab.archive", nil), NSLocalizedString(@"gifts.title", nil), nil]];
    ExteriaWeakReference *me = _weak;
    _tabs.changeHandler = ^(NSUInteger index) { [(ExteriaProfileController *)me.target selectTab:index]; };
    [_head addSubview:_tabs];
    _empty = ExteriaProfileLabel(ExteriaColorSecondary(), ExteriaFontRegular(15), ExteriaTextAlignmentCenter);
    _empty.numberOfLines = 0;
    [_head addSubview:_empty];
    _grid.headerView = _head;

    _bar = [[UIView alloc] init];
    _bar.backgroundColor = [ExteriaColorScreen() colorWithAlphaComponent:0.94];
    _bar.alpha = 0;
    [root addSubview:_bar];
    _titleLabel = ExteriaProfileLabel(ExteriaColorTitle(), ExteriaFontBold(ExteriaIsPad() ? 24 : 20), ExteriaTextAlignmentCenter);
    _titleLabel.text = NSLocalizedString(@"tab.profile", nil);
    [root addSubview:_titleLabel];
    _barName = [[ExteriaEmojiLabel alloc] init];
    _barName.dropsUndrawable = YES;
    _barName.textColor = ExteriaColorTitle();
    _barName.font = ExteriaFontSemibold(17);
    _barName.textAlignment = ExteriaTextAlignmentCenter;
    _barName.alpha = 0;
    [root addSubview:_barName];
    _barStatus = ExteriaProfileLabel(ExteriaColorSecondary(), ExteriaFontRegular(12), ExteriaTextAlignmentCenter);
    _barStatus.text = NSLocalizedString(@"profile.online", nil);
    _barStatus.alpha = 0;
    [root addSubview:_barStatus];

    _qrButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_qrButton setImage:ExteriaSymbolImage(ExteriaSymbolQr, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
    [_qrButton addTarget:self action:@selector(openQr) forControlEvents:UIControlEventTouchUpInside];
    _qrButton.accessibilityLabel = NSLocalizedString(@"profile.qr", nil);
    [root addSubview:_qrButton];

    /* the menu only has the link to copy, so the dots wait for a username */
    _moreButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_moreButton setImage:ExteriaSymbolImage(ExteriaSymbolEllipsis, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
    [_moreButton addTarget:self action:@selector(showMenu) forControlEvents:UIControlEventTouchUpInside];
    _moreButton.accessibilityLabel = NSLocalizedString(@"profile.more", nil);
    [root addSubview:_moreButton];
    if (ExteriaThemeIsApple()) {
        ExteriaAppleSurface(_bar, 20);
        _titleLabel.font = ExteriaFontSemibold(17);
        ExteriaAppleSurface(_qrButton, 20);
        ExteriaAppleSurface(_moreButton, 20);
    }
    /* the sign out runs behind the dots, so its wait is shown in their place */
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:ExteriaThemeIsDark() ? UIActivityIndicatorViewStyleWhite : UIActivityIndicatorViewStyleGray];
    _spinner.hidesWhenStopped = YES;
    [root addSubview:_spinner];

    _send = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _send.backgroundColor = ExteriaColorAccent();
    _send.layer.cornerRadius = SEND_HEIGHT / 2;
    _send.titleLabel.font = ExteriaFontSemibold(17);
    [_send setTitle:[@"  " stringByAppendingString:NSLocalizedString(@"profile.sendgifts", nil)] forState:UIControlStateNormal];
    [_send setImage:ExteriaSymbolImage(ExteriaSymbolGift, 20, [UIColor whiteColor]) forState:UIControlStateNormal];
    [_send setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_send addTarget:self action:@selector(sendGifts) forControlEvents:UIControlEventTouchUpInside];
    _send.hidden = YES;
    [root addSubview:_send];
    _toast = ExteriaProfileLabel([UIColor whiteColor], ExteriaFontSemibold(14), ExteriaTextAlignmentCenter);
    _toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.7];
    _toast.layer.cornerRadius = 14;
    _toast.layer.masksToBounds = YES;
    _toast.alpha = 0;
    [root addSubview:_toast];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(chatSettingsChanged) name:ExteriaChatSettingsDidChangeNotification object:nil];
    [self refreshOwnStatus];
    [self loadProfile];
    [self selectTab:0];
}

- (void)chatSettingsChanged {
    [self refreshOwnStatus];
    if (_person) [self refreshProfile];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshOwnStatus];
    /* a story seen or a gift hidden while away shows on coming back */
    if (_person) [self refreshCurrentFeed];
    /* the public photo is set and removed on the privacy page, so the full profile is asked again to show it without a reopen */
    [self loadFull];
}

- (void)refreshOwnStatus {
    NSString *text = NSLocalizedString(ExteriaChatFlagGet(ExteriaChatFlagGhostOffline) ? @"profile.offline.question" : @"profile.online", nil);
    _status.text = text;
    _barStatus.text = text;
    [self layoutHead];
}

#pragma mark data

- (void)loadProfile {
    /* the profile of the last time draws at once, and the answer corrects it */
    if (!_person && [_session ownPerson]) {
        _person = [[_session ownPerson] retain];
        [self refreshProfile];
    }
    [self retain];
    [_session loadSelf:^(NSArray *items, NSString *errorName) {
        [self autorelease];
        if (!items) {
            NSLog(@"exteria: profile did not load: %@", errorName);
            return;
        }
        [_person release];
        _person = [[items objectAtIndex:0] retain];
        ExteriaAccountKeepPhotoOfPerson(_person, _avatars);
        [self refreshProfile];
        [self refreshCurrentFeed];
        [self loadFull];
    }];
    [self retain];
    [_session loadStarsBalance:^(long long stars, NSString *errorName) {
        [self autorelease];
        if (errorName) {
            NSLog(@"exteria: star balance not loaded: %@", errorName);
            return;
        }
        [_starsImage release];
        _starsImage = [ExteriaStarsImage(nil, stars, ExteriaFontSemibold(17), ExteriaColorTitle()) retain];
        [self refreshProfile];
    }];
}

/* the bio, the birthday and the personal channel, which come with the full profile */
- (void)loadFull {
    if (!_person) return;
    [self retain];
    [_session loadFullUserOfDialog:[ExteriaDialog savedMessagesWithPerson:_person] completion:^(ExteriaFullUser *user, NSString *errorName) {
        [self autorelease];
        if (!user) {
            NSLog(@"exteria: full profile did not load: %@", errorName);
            return;
        }
        [_full release];
        _full = [user retain];
        [_about release];
        _about = [user.about copy];
        [self refreshProfile];
    }];
}

- (void)refreshProfile {
    _hero.publicPhoto = _full.publicPhoto;
    _ratingBadge.hidden = !_full.hasRating;
    if (_full.hasRating) {
        _ratingBadge.level = _full.rating.level;
        _ratingBadge.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"rating.level", nil), (int)_full.rating.level];
    }
    /* the account's own mark: the status it chose, else the Premium star, which a switch of Exteria can also give */
    long long badge = ExteriaBadgeDocument(_person.emojiStatus, ExteriaPremiumEffective(_person.premium));
    _identity.userId = _person.userId;
    [_identity setName:_person.name badge:badge developer:ExteriaPersonIsDeveloper(_person)];
    [self animateStatus:badge == _person.emojiStatus ? _person.emojiStatus : 0];
    [self applyBackdropOfPerson:_person];
    if (_person.emojiStatus) {
        ExteriaWeakReference *weak = [ExteriaWeakReference referenceTo:_identity];
        ExteriaLoadBadgePictures([NSArray arrayWithObject:[NSNumber numberWithLongLong:_person.emojiStatus]], _session, _media, ^{ [(ExteriaProfileIdentityView *)weak.target redrawName]; });
    }
    _barName.text = _person.name;
    _avatar.initials = _person.initials;
    _avatar.deleted = _person.deleted;
    _avatar.seed = (NSUInteger)(_person.userId % 1000003);
    [_avatar setPhoto:_person.photo cache:_avatars];
    NSString *birthday = @"";
    if (_full.hasBirthday) {
        NSDateComponents *parts = [[[NSDateComponents alloc] init] autorelease];
        parts.day = _full.birthdayDay;
        parts.month = _full.birthdayMonth;
        parts.year = _full.birthdayYear > 0 ? _full.birthdayYear : 2000;
        NSDate *date = [[NSCalendar currentCalendar] dateFromComponents:parts];
        NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
        formatter.dateFormat = _full.birthdayYear > 0 ? @"d MMMM yyyy" : @"d MMMM";
        if (date) birthday = [formatter stringFromDate:date];
    }
    NSMutableArray *infoRows = [NSMutableArray arrayWithObjects:
        [NSArray arrayWithObjects:NSLocalizedString(@"profile.phone", nil), ExteriaOwnPhoneText(_person.phone), nil],
        [NSArray arrayWithObjects:NSLocalizedString(@"profile.about", nil), _about ? _about : @"", nil],
        [NSArray arrayWithObjects:NSLocalizedString(@"profile.username", nil), _person.username.length ? [@"@" stringByAppendingString:_person.username] : @"", nil],
        [NSArray arrayWithObjects:NSLocalizedString(@"profile.birthday", nil), birthday, nil], nil];
    [infoRows addObjectsFromArray:ExteriaIdentityRows(_person.userId, _person.photo)];
    [_info setRows:infoRows];
    [_info setStarsBalance:_starsImage caption:NSLocalizedString(@"profile.stars", nil)];
    _music.savedTrack = _full.music;
    [self refreshChannelCard];
    [self layoutHead];
}

/* a status that is an animation (tgs, or a video sticker) is fetched once and plays in place of its still picture; a plain one stays as it is drawn. The same
   status again only puts the animation back at the place the name now leaves for it */
- (void)animateStatus:(long long)document {
    if (document && document == _statusAnimationDocument) {
        [self placeStatusAnimation];
        return;
    }
    ++_statusAnimationToken;
    _name.hiddenCustomEmoji = 0;
    _statusAnimationDocument = 0;
    [_statusAnimation removeFromSuperview];
    [_statusAnimation release];
    _statusAnimation = nil;
    if (!document || !ExteriaLiteEnabled(EXTERIA_LITE_EMOJI_CHAT)) return;
    _statusAnimationDocument = document;
    NSUInteger token = _statusAnimationToken;
    ExteriaWeakReference *weak = _weak;
    [_session loadCustomEmojiDocuments:[NSArray arrayWithObject:[NSNumber numberWithLongLong:document]] completion:^(NSArray *documents, NSString *errorName) {
        ExteriaProfileController *profile = weak.target;
        if (!profile || token != profile->_statusAnimationToken) return;
        ExteriaCustomEmojiDocument *found = documents.count ? [documents objectAtIndex:0] : nil;
        if (!found) {
            if (errorName) NSLog(@"exteria: the status emoji %lld was not looked up: %@", document, errorName);
            return;
        }
        if (!found.file || (found.format != EXTERIA_STICKER_ANIMATED && found.format != EXTERIA_STICKER_VIDEO)) return;
        NSString *key = found.file.key;
        [profile->_media loadDataForFile:found.file completion:^(NSData *data) {
            ExteriaProfileController *again = weak.target;
            if (!again || token != again->_statusAnimationToken) return;
            ExteriaFileFormat format = data ? ExteriaFileFormatOfData(data) : ExteriaFileFormatUnknown;
            if (format != ExteriaFileFormatGzip && format != ExteriaFileFormatMatroska) {
                NSLog(@"exteria: the status emoji %@ did not load as tgs or webm", key);
                return;
            }
            [again showStatusAnimation:data key:key];
        }];
    }];
}

- (void)showStatusAnimation:(NSData *)data key:(NSString *)key {
    ExteriaLottieView *view = [[[ExteriaLottieView alloc] initWithPackedData:data key:key] autorelease];
    view.userInteractionEnabled = NO;
    view.backgroundColor = [UIColor clearColor];
    /* a status that lands while the photo is wide stays hidden with the name */
    view.alpha = _hero ? 0 : 1;
    [_statusAnimation removeFromSuperview];
    [_statusAnimation release];
    _statusAnimation = [view retain];
    ExteriaWeakReference *weak = _weak;
    NSUInteger token = _statusAnimationToken;
    view.firstFrameHandler = ^{
        ExteriaProfileController *profile = weak.target;
        if (profile && token == profile->_statusAnimationToken) profile->_name.hiddenCustomEmoji = profile->_statusAnimationDocument;
    };
    [_head addSubview:view];
    [self placeStatusAnimation];
    [view setPlaying:self.isViewLoaded && self.view.window != nil && !_hero];
}

/* the name keeps the still picture until the animation has its first frame */
- (void)placeStatusAnimation {
    if (!_statusAnimation) return;
    CGRect box = [_name customEmojiRect:_statusAnimationDocument];
    if (CGRectIsNull(box)) {
        _statusAnimation.hidden = YES;
        return;
    }
    CGFloat side = box.size.width;
    _statusAnimation.frame = [_head convertRect:CGRectMake(box.origin.x, CGRectGetMidY(box) - side / 2, side, side) fromView:_name];
    _statusAnimation.hidden = NO;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_statusAnimation setPlaying:!_hero];
}

/* the head takes the colors of the account: a collectible's own, or those of the color it picked from the server's list, which are asked for once */
- (void)applyBackdropOfPerson:(ExteriaPerson *)person {
    if (person.hasBackdrop) {
        [self showBackdropCenter:person.backdropCenter edge:person.backdropEdge pattern:person.backdropPattern text:person.backdropText document:person.backdropPatternDocument];
        return;
    }
    if (!person.hasProfileColor) {
        [self dropBackdrop];
        return;
    }
    ExteriaWeakReference *weak = _weak;
    int32_t colorId = (int32_t)person.profileColorId;
    long long emoji = person.profileColorEmoji;
    [ExteriaProfileColors loadWithSession:_session completion:^{
        ExteriaProfileController *profile = weak.target;
        uint32_t center = 0, edge = 0;
        if (!profile || ![ExteriaProfileColors blendForColorId:colorId dark:ExteriaThemeIsDark() center:&center edge:&edge]) return;
        [profile showBackdropCenter:center edge:edge pattern:0xFFFFFF text:0xFFFFFF document:emoji];
    }];
}

/* the colored ground goes when the account no longer wears a color, and the ink and the bar go back to those of the screen */
- (void)dropBackdrop {
    if (!_ground) return;
    [_ground removeFromSuperview];
    [_ground release];
    _ground = nil;
    [_groundInk release];
    _groundInk = nil;
    if (!ExteriaThemeIsApple()) _bar.backgroundColor = [ExteriaColorScreen() colorWithAlphaComponent:0.94];
    _name.textColor = ExteriaColorTitle();
    _status.textColor = ExteriaColorSecondary();
    _identity.sheenEnabled = YES;
    for (ExteriaProfileAction *action in [NSArray arrayWithObjects:_photoAction, _editAction, _settingsAction, nil]) [action setInk:nil];
    _music.patternColor = nil;
    _music.patternImage = nil;
    [self.view setNeedsLayout];
}

/* the blend behind the photo, the text over it, the action cards as veils with the same ink, and the emoji that tiles the ground */
- (void)showBackdropCenter:(uint32_t)center edge:(uint32_t)edge pattern:(uint32_t)pattern text:(uint32_t)text document:(long long)document {
    if (!_ground) {
        _ground = [[ExteriaProfileBackdropView alloc] init];
        [_head insertSubview:_ground atIndex:0];
    }
    _ground.centerColor = ExteriaColorOfRGB(center);
    _ground.edgeColor = ExteriaColorOfRGB(edge);
    _ground.patternColor = ExteriaColorOfRGB(pattern);
    _music.patternColor = ExteriaColorOfRGB(pattern);
    _ground.photoRadius = _avatar.bounds.size.width / 2;
    /* the bar fills with the edge of the ground, darker, once the head has scrolled under it */
    const CGFloat keep = 0.5;
    if (!ExteriaThemeIsApple()) _bar.backgroundColor = [UIColor colorWithRed:((edge >> 16) & 0xff) / 255.0 * keep green:((edge >> 8) & 0xff) / 255.0 * keep blue:(edge & 0xff) / 255.0 * keep alpha:0.94];
    UIColor *ink = ExteriaColorOfRGB(text);
    [_groundInk release];
    _groundInk = [ink retain];
    _name.textColor = ink;
    /* the accent band over a name in the ink of a backdrop would be a stripe of the wrong color */
    _identity.sheenEnabled = NO;
    _status.textColor = [ink colorWithAlphaComponent:0.78f];
    for (ExteriaProfileAction *action in [NSArray arrayWithObjects:_photoAction, _editAction, _settingsAction, nil]) [action setInk:ink];
    if (document > 0) {
        ExteriaWeakReference *weak = _weak;
        ExteriaLoadBadgePictures([NSArray arrayWithObject:[NSNumber numberWithLongLong:document]], _session, _media, ^{
            [(ExteriaProfileController *)weak.target showPatternOfDocument:document];
        });
        [self showPatternOfDocument:document];
    }
    [self.view setNeedsLayout];
    [_name setNeedsDisplay];
}

- (void)showPatternOfDocument:(long long)document {
    UIImage *picture = [ExteriaCustomEmoji imageForDocument:document];
    if (!picture) return;
    _ground.patternImage = picture;
    _music.patternImage = picture;
}

- (ExteriaProfileFeed *)feedForTab:(NSUInteger)tab {
    if (!_feeds[tab] && _person) {
        ExteriaProfileFeedKind kind = tab == 0 ? ExteriaFeedPinnedStories : (tab == 1 ? ExteriaFeedArchivedStories : ExteriaFeedGifts);
        ExteriaDialog *own = [ExteriaDialog savedMessagesWithPerson:_person];
        _feeds[tab] = [[ExteriaProfileFeed alloc] initWithSession:_session kind:kind owner:own];
        if (tab == 2 && !_folderBar) {
            /* the folders of our own gifts, which this screen can also make, rename and delete */
            _folderBar = [[ExteriaGiftFolderBar alloc] initWithSession:_session dialog:own mine:YES];
            _folderBar.delegate = self;
            [_head addSubview:_folderBar];
            [_folderBar reload];
        }
    }
    return _feeds[tab];
}

- (void)giftFolderBar:(ExteriaGiftFolderBar *)bar didSelectFolder:(ExteriaGiftFolder *)folder {
    (void)bar;
    [self reloadGiftsOfFolder:folder.folderId];
}

- (void)giftFolderBarDidChange:(ExteriaGiftFolderBar *)bar selectionChanged:(BOOL)selectionChanged {
    if (selectionChanged) [self reloadGiftsOfFolder:bar.selectedFolder.folderId];
    [self.view setNeedsLayout];
}

- (void)reloadGiftsOfFolder:(int32_t)folderId {
    ExteriaProfileFeed *feed = [self feedForTab:2];
    if (!feed) return;
    feed.folderId = folderId;
    ExteriaWeakReference *me = _weak;
    [feed reload:^{ [(ExteriaProfileController *)me.target feedChanged:2]; }];
}

- (void)selectTab:(NSUInteger)tab {
    _tab = tab;
    _tabs.selectedIndex = tab;
    _send.hidden = tab != 2;
    [_grid setTiles:[[self feedForTab:tab] tiles]];
    [self refreshCurrentFeed];
    [self showFeedState];
    [self.view setNeedsLayout];
}

- (void)refreshCurrentFeed {
    ExteriaProfileFeed *feed = [self feedForTab:_tab];
    if (!feed || feed.loading) return;
    ExteriaWeakReference *me = _weak;
    NSUInteger tab = _tab;
    [feed reload:^{ [(ExteriaProfileController *)me.target feedChanged:tab]; }];
    [self showFeedState];
}

- (void)feedChanged:(NSUInteger)tab {
    if (tab != _tab) return;
    [_grid setTiles:[[self feedForTab:tab] tiles]];
    [self showFeedState];
}

/* under the tabs: a line for the empty list, the loading or the failure; nothing once there are tiles */
- (void)showFeedState {
    ExteriaProfileFeed *feed = [self feedForTab:_tab];
    NSString *text = @"";
    if (!feed || !feed.loaded) text = feed.errorName ? [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), feed.errorName]
                                                     : NSLocalizedString(@"profile.loading", nil);
    else if (!feed.items.count) text = NSLocalizedString(_tab == 0 ? @"profile.stories.empty" : (_tab == 1 ? @"profile.archive.empty" : @"gifts.mine.empty"), nil);
    if ([_empty.text isEqualToString:text]) return;
    _empty.text = text;
    [self layoutHead];
}

- (void)giftGridReachedEnd:(ExteriaGiftGridView *)grid {
    (void)grid;
    ExteriaWeakReference *me = _weak;
    NSUInteger tab = _tab;
    [[self feedForTab:tab] loadMore:^{ [(ExteriaProfileController *)me.target feedChanged:tab]; }];
}

- (void)giftGrid:(ExteriaGiftGridView *)grid didSelectIndex:(NSUInteger)index {
    (void)grid;
    ExteriaProfileFeed *feed = [self feedForTab:_tab];
    if (index >= feed.items.count || !_person) return;
    if (_tab == 2) {
        ExteriaGiftDetailController *detail = [[[ExteriaGiftDetailController alloc] initWithSession:_session gift:[feed.items objectAtIndex:index] mine:YES
                                                                                            avatars:_avatars media:_media] autorelease];
        detail.ownerName = _person.name;
        detail.ownerPhoto = _person.photo;
        detail.stickers = _stickerLibrary;
        detail.folderDialog = [ExteriaDialog savedMessagesWithPerson:_person];
        detail.pinnedGifts = [feed.items filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"pinned == YES"]];
        ExteriaWeakReference *me = _weak;
        detail.changedHandler = ^{ ExteriaProfileController *profile = me.target; [profile refreshCurrentFeed]; [profile->_folderBar reload]; };
        [self.navigationController pushViewController:detail animated:YES];
        return;
    }
    ExteriaDialog *own = [ExteriaDialog savedMessagesWithPerson:_person];
    /* a second tap while a viewer is up or rising would stack another viewer on the first, and both would play the same story's sound */
    if (self.presentedViewController) return;
    ExteriaStoryViewerController *viewer = [[[ExteriaStoryViewerController alloc] initWithSession:_session owner:own stories:feed.items index:index
                                                                                          avatars:_avatars media:_media] autorelease];
    [self presentViewController:viewer animated:YES completion:nil];
}

#pragma mark layout

- (void)setBottomInset:(CGFloat)inset {
    _bottomInset = inset;
    [self.view setNeedsLayout];
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation {
    return ExteriaAllowsOrientation(orientation);
}

- (BOOL)shouldAutorotate {
    return YES;
}

/* the armv7 sdk declares this as NSUInteger and the arm64 sdk as the mask enum */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmismatched-return-types"
- (NSUInteger)supportedInterfaceOrientations {
    return ExteriaOrientationMask();
}
#pragma clang diagnostic pop

/* the head scrolls with the tiles, so it has a fixed frame that this works out from the width */
- (void)layoutHead {
    CGFloat width = _grid.bounds.size.width;
    if (width <= 0) return;
    CGFloat contentWidth = MIN(width - 32, 460);
    CGFloat x = (width - contentWidth) / 2;
    CGFloat y = EXTERIA_IDENTITY_TOP;
    CGFloat identityExtra = [_identity extraHeightForWidth:width];
    _identity.frame = CGRectMake(0, y, width, EXTERIA_IDENTITY_HEIGHT + identityExtra);
    [_identity layoutIfNeeded];
    CGFloat wideHeight = _heroOpen ? _heroHeight : 0;
    /* the photo reaches up under the bar and the status bar: its frame begins above the head by the inset of the list */
    if (_hero) _hero.frame = _heroOpen ? CGRectMake(0, -_grid.topInset, width, _grid.topInset + wideHeight) : _heroCircle;
    [self placeStatusAnimation];
    CGFloat statusWidth = MIN(width - 70, ceil([_status sizeThatFits:CGSizeMake(width - 70, 22)].width));
    _ratingBadge.frame = CGRectMake(floor((width - statusWidth) / 2) - 26, _status.frame.origin.y + 1, 22, 20);
    y += EXTERIA_IDENTITY_HEIGHT + identityExtra + GAP + 4;
    /* open wide, the buttons stand over the lower edge of the photo and the rest of the head starts under it */
    if (_heroOpen) y = wideHeight - ACTION_HEIGHT - 12;
    CGFloat slot = floor((contentWidth - 2 * ACTION_GAP) / 3);
    _photoAction.frame = CGRectMake(x, y, slot, ACTION_HEIGHT);
    _editAction.frame = CGRectMake(x + slot + ACTION_GAP, y, slot, ACTION_HEIGHT);
    _settingsAction.frame = CGRectMake(x + 2 * (slot + ACTION_GAP), y, contentWidth - 2 * (slot + ACTION_GAP), ACTION_HEIGHT);
    y += ACTION_HEIGHT + GAP;
    if (_ground) {
        /* the ground runs up under the bar and down behind the buttons; the wide photo ends the head itself, so the ground shows no strip under it */
        CGFloat above = 600;
        CGFloat groundBottom = _heroOpen ? wideHeight : y - GAP + 6;
        _ground.frame = CGRectMake(0, -above, width, above + groundBottom);
        _ground.focus = CGPointMake(width / 2, above + CGRectGetMidY([_identity convertRect:_avatar.frame toView:_head]));
    }
    if (_heroOpen) y = wideHeight + GAP;
    if (_music.hasContent) {
        CGFloat pillWidth = [_music widthWithin:contentWidth];
        _music.frame = CGRectMake(x + floor((contentWidth - pillWidth) / 2), y - GAP + 8, pillWidth, [ExteriaMusicPill height]);
        y += [ExteriaMusicPill height] + 8;
    }
    if (!_channelCard.hidden) {
        _channelCard.frame = CGRectMake(x, y, contentWidth, [ExteriaChannelCard height]);
        y += [ExteriaChannelCard height] + GAP;
    }
    if (!_info.hidden) {
        CGFloat height = [_info heightForWidth:contentWidth];
        _info.frame = CGRectMake(x, y, contentWidth, height);
        y += height + GAP;
    }
    y += 4;
    _tabs.frame = CGRectMake(x, y, contentWidth, 40);
    y += 40 + 12;
    CGFloat folders = _tab == 2 ? [_folderBar height] : 0;
    _folderBar.hidden = folders == 0;
    _folderBar.frame = CGRectMake(x, y - 12, contentWidth, folders);
    y += folders;
    CGSize empty = _empty.text.length ? [_empty sizeThatFits:CGSizeMake(contentWidth - 16, 200)] : CGSizeZero;
    _empty.frame = CGRectMake(x + 8, y + 16, contentWidth - 16, empty.height);
    y += empty.height ? empty.height + 40 : 0;
    if (fabs(y - _headHeight) > 0.5 || fabs(width - _headWidth) > 0.5) {
        _headHeight = y;
        _headWidth = width;
        _head.frame = CGRectMake(0, 0, width, y);
        if (_heroMoving) [_grid setHeaderViewAnimated:_head];
        else _grid.headerView = _head;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    UIEdgeInsets insets = ExteriaLayoutInsets(self);
    CGFloat barHeight = insets.top + BAR_HEIGHT;
    /* the wave and the bar plate run full width; the bar's words, the tiles and the button stand in one column */
    CGRect column = ExteriaContentColumn(size, insets, EXTERIA_COLUMN_PAGE);
    CGFloat left = column.origin.x, width = column.size.width, edge = CGRectGetMaxX(column);
    _backdrop.frame = self.view.bounds;
    _bar.frame = ExteriaThemeIsApple() ? ExteriaAppleTitleFrame(column, insets.top + 2, 56, 56, 280) : CGRectMake(0, 0, size.width, barHeight);
    _titleLabel.frame = CGRectMake(left + 60, insets.top, width - 120, BAR_HEIGHT);
    _barName.frame = CGRectMake(left + 60, insets.top + 3, width - 120, 22);
    _barStatus.frame = CGRectMake(left + 60, insets.top + 24, width - 120, 16);
    /* the list runs under the status bar and the bar, so a photo opened wide in its head can reach the top of the screen; its first row starts under the bar all the same */
    [_grid setFrame:CGRectMake(left, 0, width, size.height) topInset:insets.top + BAR_HEIGHT];
    _grid.bottomInset = _bottomInset + (_tab == 2 ? SEND_HEIGHT + 24 : 0);
    CGFloat sendWidth = MIN(width - 64, 280);
    _send.frame = CGRectMake(CGRectGetMidX(column) - sendWidth / 2, size.height - _bottomInset - SEND_HEIGHT - 16, sendWidth, SEND_HEIGHT);
    _toast.frame = CGRectMake(CGRectGetMidX(column) - 80, barHeight + 12, 160, 28);
    _qrButton.frame = CGRectMake(left + 6, insets.top, 48, BAR_HEIGHT);
    _moreButton.frame = CGRectMake(edge - 54, insets.top, 48, BAR_HEIGHT);
    if (ExteriaThemeIsApple()) {
        _qrButton.frame = CGRectMake(left + 8, insets.top + 2, 40, 40);
        _moreButton.frame = CGRectMake(edge - 48, insets.top + 2, 40, 40);
        CGRect text = CGRectInset(_bar.frame, 10, 0);
        _titleLabel.frame = text;
        _barName.frame = CGRectMake(text.origin.x, text.origin.y + 1, text.size.width, 22);
        _barStatus.frame = CGRectMake(text.origin.x, text.origin.y + 22, text.size.width, 16);
    }
    _spinner.center = _moreButton.center;
    [self layoutHead];
}

/* the plain "profile" title gives way to the name once the head has scrolled up */
- (void)giftGrid:(ExteriaGiftGridView *)grid didScrollToOffset:(CGFloat)offset {
    /* a pull of the list down past its top takes the wide photo away */
    [self heroFollowsPull:-(offset + _grid.topInset)];
    CGFloat limit = 140;
    offset += _grid.topInset;
    CGFloat mix = MAX(0, MIN(1, (offset - limit + 40) / 40));
    BOOL filled = offset > 0.5;
    if (filled != _barFilled) {
        _barFilled = filled;
        [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.42 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ _bar.alpha = filled ? 1 : 0; } completion:nil];
    }
    _titleLabel.alpha = _heroOpen ? 0 : 1 - mix;
    _barName.alpha = mix;
    _barStatus.alpha = mix;
}

#pragma mark channel and code

/* the personal channel under the buttons: its name, its followers and the newest line it shows */
- (void)refreshChannelCard {
    ExteriaPersonalChannel *channel = _full.channel;
    _channelCard.hidden = channel == nil;
    if (channel) [_channelCard configureWithChannel:channel avatars:_avatars];
}

- (void)openRating { ExteriaShowRating(self.view.window, _full); }

- (void)openMusic {
    if (!_person || !_media) return;
    ExteriaMusicListController *list = [[[ExteriaMusicListController alloc] initWithSession:_session dialog:[ExteriaDialog savedMessagesWithPerson:_person]
                                                                                    first:_full.music avatars:_avatars media:_media] autorelease];
    [self.navigationController pushViewController:list animated:YES];
}

- (void)openChannel {
    ExteriaPersonalChannel *channel = _full.channel;
    if (!channel || !_media) return;
    ExteriaChatController *chat = [[[ExteriaChatController alloc] initWithSession:_session dialog:channel.dialog avatars:_avatars media:_media
                                                                         stickers:_stickerLibrary] autorelease];
    [self.navigationController pushViewController:chat animated:YES];
}

/* the dots hold what is only needed now and then: the link of the username, the peek at being online, a photo to remove, and the sign out */
- (void)showMenu {
    if (_working) return;
    BOOL hasLink = _person.username.length > 0;
    BOOL ghost = ExteriaChatFlagGet(ExteriaChatFlagGhostOffline);
    BOOL hasPhoto = _person.photo != nil;
    NSMutableArray *titles = [NSMutableArray array];
    ExteriaSymbol symbols[4];
    NSUInteger count = 0;
    if (hasLink) {
        [titles addObject:NSLocalizedString(@"profile.qr.copy", nil)];
        symbols[count++] = ExteriaSymbolLink;
    }
    if (ghost) {
        [titles addObject:NSLocalizedString(@"profile.peek.online", nil)];
        symbols[count++] = ExteriaSymbolEye;
    }
    if (hasPhoto) {
        [titles addObject:NSLocalizedString(@"profile.photo.delete", nil)];
        symbols[count++] = ExteriaSymbolTrash;
    }
    [titles addObject:NSLocalizedString(@"profile.signout", nil)];
    symbols[count++] = ExteriaSymbolLogout;
    ExteriaWeakReference *me = _weak;
    ExteriaPopupMenu *menu = [[[ExteriaPopupMenu alloc] initWithTitles:titles symbols:symbols
                                                              handler:^(NSUInteger index) {
        ExteriaProfileController *profile = me.target;
        NSUInteger at = 0;
        if (hasLink && index == at++) [profile copyLink];
        else if (ghost && index == at++) [profile peekOnline];
        else if (hasPhoto && index == at++) [profile confirmDeletePhoto];
        else [profile confirmSignOut];
    }] autorelease];
    [menu showInView:self.view anchor:CGPointMake(CGRectGetMaxX(_moreButton.frame) - 6, CGRectGetMaxY(_moreButton.frame) - 8)];
}

- (void)confirmDeletePhoto {
    ExteriaWeakReference *me = _weak;
    ExteriaConfirmAction(self, NSLocalizedString(@"profile.photo.delete.confirm", nil), NSLocalizedString(@"profile.photo.delete", nil), ^{
        [(ExteriaProfileController *)me.target deletePhoto];
    });
}

/* the newest profile photo is the one on show, so the list is asked for at the moment of the tap and its first item goes */
- (void)deletePhoto {
    if (_uploading || !_person) return;
    _uploading = YES;
    [_identity setUploading:YES];
    [self retain];
    void (^failed)(NSString *) = ^(NSString *errorName) {
        NSLog(@"exteria: profile photo not removed: %@", errorName);
        [self toast:NSLocalizedString(@"profile.photo.delete.failed", nil)];
    };
    [_session loadAvatarsOfDialog:[ExteriaDialog savedMessagesWithPerson:_person] completion:^(NSArray *photos, NSString *listError) {
        if (listError || !photos.count) {
            [self autorelease];
            _uploading = NO;
            [_identity setUploading:NO];
            if (listError) failed(listError);
            else [self loadProfile];
            return;
        }
        [_session deleteProfilePhoto:[photos objectAtIndex:0] completion:^(NSString *errorName) {
            [self autorelease];
            _uploading = NO;
            [_identity setUploading:NO];
            if (errorName) failed(errorName);
            else [self loadProfile];
        }];
    }];
}

- (void)peekOnline {
    [self toast:NSLocalizedString(@"profile.peek.loading", nil)];
    ExteriaWeakReference *weak = _weak;
    [_session loadSelf:^(NSArray *items, NSString *errorName) {
        ExteriaProfileController *profile = weak.target;
        if (!profile || !profile.view.window) return;
        ExteriaPerson *person = items.count ? [items objectAtIndex:0] : nil;
        NSString *message;
        if (errorName) {
            message = [errorName isEqualToString:@"TIMEOUT"] || [errorName isEqualToString:@"OFFLINE"] ? NSLocalizedString(@"error.offline", nil) : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName];
        } else if (!person || person.presence == EXTERIA_PRESENCE_UNKNOWN || (person.presence == EXTERIA_PRESENCE_OFFLINE && person.seen <= 0)) {
            message = NSLocalizedString(@"profile.peek.unavailable", nil);
        } else if (person.presence == EXTERIA_PRESENCE_OFFLINE) {
            message = [NSString stringWithFormat:NSLocalizedString(@"profile.peek.lastseen", nil), ExteriaMediaTimeText(person.seen)];
        } else {
            message = ExteriaLastSeenText(person.presence, person.seen);
        }
        ExteriaShowNotice(NSLocalizedString(@"profile.peek.online", nil), message);
    }];
}

- (void)copyLink {
    if (!_person.username.length) return;
    [UIPasteboard generalPasteboard].string = [@"https://t.me/" stringByAppendingString:_person.username];
    [self toast:NSLocalizedString(@"profile.copied", nil)];
}

- (void)openQr {
    if (!_person) return;
    ExteriaProfileQrController *code = [[[ExteriaProfileQrController alloc] initWithSession:_session person:_person avatars:_avatars media:_media] autorelease];
    [self.navigationController pushViewController:code animated:YES];
}

#pragma mark actions

- (void)toast:(NSString *)text {
    _toast.text = text;
    _toast.alpha = 1;
    [UIView animateWithDuration:0.3 delay:1.2 options:0 animations:^{ _toast.alpha = 0; } completion:nil];
}


- (void)editProfile {
    if (!_person) return;
    ExteriaProfileEditController *edit = [[[ExteriaProfileEditController alloc] initWithSession:_session person:_person fullUser:_full avatars:_avatars
                                                                                          media:_media] autorelease];
    ExteriaWeakReference *me = _weak;
    edit.changedHandler = ^{ [(ExteriaProfileController *)me.target loadProfile]; };
    edit.logoutHandler = ^{ [(ExteriaProfileController *)me.target confirmSignOut]; };
    [self.navigationController pushViewController:edit animated:YES];
}

- (void)openSettings {
    [_delegate profileControllerRequestsSettings:self];
}

- (void)choosePhoto {
    if (_uploading) return;
    ExteriaWeakReference *me = _weak;
    [ExteriaProfilePhotoPicker pickWithSheetIn:ExteriaOverlayHost() picked:^(NSString *path, BOOL video) {
        ExteriaProfileController *profile = me.target;
        if (!profile) {
            [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
            return;
        }
        [profile uploadPhotoAtPath:path video:video];
    } failed:^{
        ExteriaProfileController *profile = me.target;
        if (profile) [profile toast:NSLocalizedString(@"attach.failed", nil)];
    }];
}

- (void)uploadPhotoAtPath:(NSString *)path video:(BOOL)video {
    _uploading = YES;
    [_identity setUploading:YES];
    [self toast:NSLocalizedString(@"profile.photo.uploading", nil)];
    [self retain];
    void (^finished)(NSString *) = ^(NSString *errorName) {
        [self autorelease];
        _uploading = NO;
        [_identity setUploading:NO];
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        if (errorName) {
            NSLog(@"exteria: profile photo not set: %@", errorName);
            [self toast:NSLocalizedString(@"profile.photo.failed", nil)];
            return;
        }
        [self loadProfile];
        [_hero reloadPhotos];
    };
    if (video) [_session uploadProfileVideoAtPath:path completion:finished];
    else [_session uploadProfilePhotoAtPath:path completion:finished];
}

- (void)sendGifts {
    if (!_person || !_media) return;
    ExteriaContactPickerController *picker = [[[ExteriaContactPickerController alloc] initWithSession:_session avatars:_avatars media:_media] autorelease];
    picker.screenTitle = NSLocalizedString(@"gifts.send", nil);
    picker.selfPerson = _person;
    ExteriaWeakReference *me = _weak;
    ExteriaWeakReference *pickerRef = [ExteriaWeakReference referenceTo:picker];
    picker.pickHandler = ^(ExteriaDialog *dialog) {
        ExteriaProfileController *profile = me.target;
        UIViewController *host = pickerRef.target;
        if (!profile || !host) return;
        ExteriaGiftCatalogController *catalog = [[[ExteriaGiftCatalogController alloc] initWithSession:profile->_session dialog:dialog avatars:profile->_avatars
                                                                                                  media:profile->_media] autorelease];
        catalog.sentHandler = ^{ [(ExteriaProfileController *)me.target refreshCurrentFeed]; };
        /* the list gives way to the catalog, so the way back from a sent gift leads to the profile */
        UINavigationController *navigation = host.navigationController;
        [navigation popViewControllerAnimated:NO];
        [navigation pushViewController:catalog animated:YES];
    };
    [self.navigationController pushViewController:picker animated:YES];
}

#pragma mark sign out

- (void)confirmSignOut {
    if (_working) return;
    ExteriaWeakReference *me = _weak;
    ExteriaConfirmAction(self, NSLocalizedString(@"profile.signout.confirm", nil), NSLocalizedString(@"profile.signout", nil),
                         ^{ [(ExteriaProfileController *)me.target signOutNow]; });
}

- (void)signOutNow {
    _working = YES;
    _moreButton.hidden = YES;
    [_spinner startAnimating];
    [_delegate profileController:self requestsSignOut:^(NSString *errorName) {
        _working = NO;
        _moreButton.hidden = NO;
        [_spinner stopAnimating];
        if (!errorName) return;
        Class alertClass = ExteriaAlertClass();
        id failure = [[alertClass alloc] initWithTitle:nil
                                               message:[errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                       : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName]
                                              delegate:nil cancelButtonTitle:NSLocalizedString(@"notice.ok", nil) otherButtonTitles:nil];
        [failure show];
        [failure release];
    }];
}

@end
