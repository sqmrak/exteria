#import "exteria_loading_indicator.h"
#import "exteria_profile_identity_view.h"
#import "exteria_title_sheen.h"
#import "exteria_developers.h"
#import "exteria_name_badge.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_chat_settings.h"
#import "exteria_shape.h"
#include "exteria_profile_layout.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"

#define BADGE 38.0
#define PRESS_SCALE 0.94
#define PRESS_SECONDS 0.12
#define PROGRESS_SECONDS 0.18

@interface ExteriaProfileIdentityView () <UIGestureRecognizerDelegate> {
    ExteriaAvatarView *_avatar;
    UIControl *_avatarHit;
    UIControl *_badge;
    UIView *_progress;
    ExteriaActivityIndicator *_spinner;
    ExteriaEmojiLabel *_name;
    ExteriaTitleSheen *_sheen;
    NSString *_developerName;
    long long _userId;
    UILabel *_line;
}
@end

@implementation ExteriaProfileIdentityView

@synthesize userId = _userId;
@synthesize avatar = _avatar;
@synthesize avatarHit = _avatarHit;
@synthesize badge = _badge;
@synthesize name = _name;
@synthesize line = _line;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _avatar = [[ExteriaAvatarView alloc] init];
    _avatar.circular = YES;
    _avatar.transparentPhoto = YES;
    _avatar.accent = YES;
    _avatar.userInteractionEnabled = NO;
    [self addSubview:_avatar];
    /* the dark disc and the turning ring that cover the photo while a new one goes up */
    _progress = [[UIView alloc] init];
    _progress.backgroundColor = [UIColor colorWithWhite:0 alpha:0.33];
    _progress.layer.cornerRadius = EXTERIA_IDENTITY_AVATAR / 2;
    _progress.alpha = 0;
    _progress.userInteractionEnabled = NO;
    [self addSubview:_progress];
    _spinner = [[ExteriaActivityIndicator alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _spinner.hidesWhenStopped = NO;
    [_progress addSubview:_spinner];
    _avatarHit = [[UIControl alloc] init];
    [_avatarHit addTarget:self action:@selector(pressDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [_avatarHit addTarget:self action:@selector(pressUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [self addSubview:_avatarHit];
    _badge = [[UIControl alloc] init];
    _badge.backgroundColor = ExteriaThemeIsApple() ? ExteriaColorAccent() : [UIColor colorWithRed:0.17 green:0.62 blue:0.99 alpha:1];
    _badge.layer.cornerRadius = BADGE / 2;
    _badge.layer.masksToBounds = YES;
    _badge.layer.borderWidth = 3;
    _badge.layer.borderColor = ExteriaColorScreen().CGColor;
    _badge.accessibilityLabel = NSLocalizedString(@"settings.photo", nil);
    UIImageView *camera = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(ExteriaThemeIsApple() ? ExteriaSymbolCameraPlus : ExteriaSymbolGallery, 20, [UIColor whiteColor])] autorelease];
    camera.frame = CGRectMake((BADGE - 20) / 2, (BADGE - 20) / 2, 20, 20);
    camera.userInteractionEnabled = NO;
    [_badge addSubview:camera];
    [self addSubview:_badge];
    [_badge addTarget:self action:@selector(pressDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [_badge addTarget:self action:@selector(pressUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    _name = [[ExteriaEmojiLabel alloc] init];
    _name.font = ExteriaThemeIsApple() ? ExteriaFontMedium(28) : ExteriaFontBold(26);
    _name.textColor = ExteriaColorTitle();
    _name.textAlignment = ExteriaTextAlignmentCenter;
    _name.dropsUndrawable = YES;
    /* a long name takes two lines and ends in an ellipsis: with no limit it ran down the page over the rows under it */
    _name.numberOfLines = 2;
    [self addSubview:_name];
    _sheen = [[ExteriaTitleSheen alloc] init];
    [self addSubview:_sheen];
    UITapGestureRecognizer *hammerTap = [[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nameTapped:)] autorelease];
    hammerTap.delegate = self;
    [self addGestureRecognizer:hammerTap];
    _line = [[UILabel alloc] init];
    _line.backgroundColor = [UIColor clearColor];
    _line.font = ExteriaFontRegular(17);
    _line.textColor = ExteriaColorSecondary();
    _line.textAlignment = ExteriaTextAlignmentCenter;
    [self addSubview:_line];
    return self;
}

- (void)setName:(NSString *)name developer:(NSUInteger)marks {
    [self setName:name badge:0 developer:marks];
}

- (void)redrawName {
    [_name setNeedsDisplay];
    [_sheen invalidateMask];
    [self setNeedsLayout];
}

- (void)setSheenEnabled:(BOOL)enabled {
    _sheen.enabled = enabled;
}

- (BOOL)sheenEnabled {
    return _sheen.enabled;
}

- (void)setName:(NSString *)name badge:(long long)badge developer:(NSUInteger)marks {
    NSArray *entities = nil;
    _name.text = ExteriaNameWithBadges(name, badge, marks, &entities);
    _name.entities = entities;
    [_sheen invalidateMask];
    [self setNeedsLayout];
    [_developerName release];
    _developerName = marks ? [name copy] : nil;
}

/* only the touches over the name: the photo and the camera of this block are controls, and a recognizer over all of it would cancel their touches */
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    (void)recognizer;
    return _developerName != nil && CGRectContainsPoint(CGRectInset(_name.frame, 0, -8), [touch locationInView:self]);
}

- (void)nameTapped:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateEnded || !_developerName) return;
    CGPoint point = [tap locationInView:_name];
    NSUInteger mark = ExteriaMarkForDocument([_name customEmojiAtPoint:point]);
    if (point.y < -8 || point.y > _name.bounds.size.height + 8 || !mark) return;
    ExteriaShowMarkNoticeForUser(_developerName, mark, self.userId);
}

- (void)dealloc {
    [_developerName release];
    [_avatar release];
    [_avatarHit release];
    [_badge release];
    [_progress release];
    [_spinner release];
    [_name release];
    [_sheen release];
    [_line release];
    [super dealloc];
}

/* a press shrinks the photo and the camera a little and lets go on release scale animator does */
- (void)pressDown:(UIControl *)control {
    UIView *target = control == _avatarHit ? (UIView *)_avatar : (UIView *)control;
    [UIView animateWithDuration:PRESS_SECONDS animations:^{ target.transform = CGAffineTransformMakeScale(PRESS_SCALE, PRESS_SCALE); }];
}

- (void)pressUp:(UIControl *)control {
    UIView *target = control == _avatarHit ? (UIView *)_avatar : (UIView *)control;
    [UIView animateWithDuration:PRESS_SECONDS animations:^{ target.transform = CGAffineTransformIdentity; }];
}

- (void)setBadgeRingColor:(UIColor *)color {
    _badge.layer.borderColor = color.CGColor;
}

- (void)setUploading:(BOOL)uploading {
    if (uploading) [_spinner startAnimating];
    [UIView animateWithDuration:PROGRESS_SECONDS animations:^{ _progress.alpha = uploading ? 1 : 0; } completion:^(BOOL finished) {
        (void)finished;
        if (!uploading) [_spinner stopAnimating];
    }];
}

- (CGFloat)extraHeightForWidth:(CGFloat)width {
    if (width <= 48 || !_name.text.length) return 0;
    CGFloat height = ceil([_name sizeThatFits:CGSizeMake(width - 48, CGFLOAT_MAX)].height);
    return height > 34 ? height - 34 : 0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    BOOL apple = ExteriaThemeIsApple();
    CGFloat side = apple ? EXTERIA_PROFILE_AVATAR : EXTERIA_IDENTITY_AVATAR;
    _avatar.bounds = CGRectMake(0, 0, side, side);
    _avatar.center = CGPointMake(width / 2, side / 2);
    _avatarHit.frame = CGRectMake((width - side) / 2, 0, side, side);
    _progress.frame = _avatarHit.frame;
    /* the dark disc that covers the photo while a new one goes up takes the shape of the avatars; the classic style keeps its circle */
    if (apple) _progress.layer.cornerRadius = side / 2;
    else if (!ExteriaThemeIsClassic()) ExteriaApplyShapeToLayer(_progress.layer, (ExteriaShape)ExteriaAvatarShapeStored(), EXTERIA_IDENTITY_AVATAR, ExteriaAvatarCornerPercent());
    _spinner.center = CGPointMake(side / 2, side / 2);
    _badge.frame = CGRectMake(CGRectGetMaxX(_avatarHit.frame) - BADGE + 4, side - BADGE + 2, BADGE, BADGE);
    _name.frame = CGRectMake(24, side + (apple ? 8 : 22), MAX(0, width - 48), 34 + [self extraHeightForWidth:width]);
    _line.frame = CGRectMake(24, CGRectGetMaxY(_name.frame) + (apple ? 2 : 4), MAX(0, width - 48), 22);
    _sheen.frame = _name.frame;
    [_sheen refreshFromView:_name];
}

@end
