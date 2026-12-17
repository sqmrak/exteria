#import "exteria_profile_qr_controller.h"

#import <QuartzCore/QuartzCore.h>

#include "exteria_qr.h"
#include "exteria_qr_card.h"
#import "exteria_apple_surface.h"

#import "exteria_gift_backdrop_view.h"
#import "exteria_link_router.h"
#import "exteria_lottie.h"
#import "exteria_qr_editor.h"
#import "exteria_qr_scan_controller.h"
#import "exteria_star_gift.h"
#include "exteria_qr_studio.h"
#import "exteria_platform.h"
#import "exteria_qr_view.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"

@interface ExteriaProfileQrController () {
    NSString *_url;
    NSString *_caption;
    NSString *_missingText;
    UIImageView *_wallpaper;
    UIView *_emojiPattern;
    UIScrollView *_scroll;
    UIView *_card;
    ExteriaQrView *_code;
    UILabel *_link;
    UILabel *_missing;
    UIButton *_share;
    UIButton *_save;
    ExteriaQrEditor *_editor;
    ExteriaGiftBackdropView *_studioBackground;
    UIControl *_dismissEditor;
    BOOL _classic;
    BOOL _apple;
    BOOL _studioVisible;
}
@end

@implementation ExteriaProfileQrController

- (id)initWithSession:(ExteriaSession *)session url:(NSString *)url caption:(NSString *)caption missing:(NSString *)missing avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media {
    self = [super initWithSession:session avatars:avatars media:media];
    if (!self) return nil;
    _url = url.length ? [url copy] : nil;
    _caption = [caption copy];
    _missingText = [missing copy];
    _classic = ExteriaThemeIsClassic();
    _apple = ExteriaThemeIsApple();
    self.showsCloseButton = _apple;
    self.clearBar = YES;
    self.screenTitle = NSLocalizedString(@"profile.qr", nil);
    return self;
}

- (id)initWithSession:(ExteriaSession *)session person:(ExteriaPerson *)person avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media {
    NSString *name = person.username;
    return [self initWithSession:session url:name.length ? [@"https://t.me/" stringByAppendingString:name] : nil
                         caption:name.length ? [@"@" stringByAppendingString:[name uppercaseString]] : @""
                         missing:NSLocalizedString(@"profile.qr.nousername", nil) avatars:avatars media:media];
}

- (id)initWithSession:(ExteriaSession *)session channel:(ExteriaFullChannel *)channel avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media {
    ExteriaDialog *dialog = channel.dialog;
    NSString *caption = channel.username.length ? [@"@" stringByAppendingString:[channel.username uppercaseString]] : [dialog.title uppercaseString];
    return [self initWithSession:session url:channel.webLink caption:caption missing:NSLocalizedString(@"channel.qr.nolink", nil) avatars:avatars media:media];
}

- (void)dealloc {
    [_url release];
    [_caption release];
    [_missingText release];
    [_wallpaper release];
    [_emojiPattern release];
    [_scroll release];
    [_card release];
    [_code release];
    [_link release];
    [_missing release];
    [_share release];
    [_save release];
    [_editor release];
    [_studioBackground release];
    [_dismissEditor release];
    [super dealloc];
}

static UILabel *ExteriaCodeLabel(UIColor *color, UIFont *font, NSInteger alignment) {
    UILabel *label = [[UILabel alloc] init];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = color;
    label.textAlignment = alignment;
    label.font = font;
    return label;
}

- (void)buildBodyInView:(UIView *)root {
    _studioBackground = [[ExteriaGiftBackdropView alloc] init];
    _studioBackground.clipsToBounds = YES;
    [root addSubview:_studioBackground];
    _wallpaper = [[UIImageView alloc] initWithFrame:root.bounds];
    [_studioBackground addSubview:_wallpaper];
    _emojiPattern = [[UIView alloc] init];
    _emojiPattern.userInteractionEnabled = NO;
    [_studioBackground addSubview:_emojiPattern];
    __block ExteriaProfileQrController *owner = self;
    [self setActionSymbol:ExteriaSymbolScanQr label:NSLocalizedString(@"profile.qr.scan", nil) handler:^{ [owner scanProfile]; }];
    /* the card and the photo scroll above the sheet, which stays at the bottom, so a small screen can still bring the whole code
       into view */
    _scroll = [[UIScrollView alloc] init];
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.backgroundColor = [UIColor clearColor];
    [root addSubview:_scroll];

    _card = [[UIView alloc] init];
    _card.backgroundColor = [UIColor whiteColor];
    [_scroll addSubview:_card];
    _code = [[ExteriaQrView alloc] init];
    _code.metallic = _classic;
    [_card addSubview:_code];
    _link = ExteriaCodeLabel([UIColor blackColor], ExteriaFontBold(18), ExteriaTextAlignmentCenter);
    _link.adjustsFontSizeToFitWidth = YES;
    _link.minimumFontSize = 12;
    _link.text = _caption;
    if (_url) {
        _link.userInteractionEnabled = YES;
        _link.accessibilityTraits = UIAccessibilityTraitButton;
        _link.accessibilityHint = NSLocalizedString(@"profile.qr.copy", nil);
        [_link addGestureRecognizer:[[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(copyLink)] autorelease]];
    }
    [_card addSubview:_link];

    _missing = ExteriaCodeLabel(ExteriaColorSecondary(), ExteriaFontRegular(15), ExteriaTextAlignmentCenter);
    _missing.numberOfLines = 0;
    _missing.text = _missingText;
    _missing.hidden = _url != nil;
    [_scroll addSubview:_missing];

    _card.hidden = !_url;
    _card.layer.shadowOpacity = 0.16;
    _card.layer.shadowOffset = CGSizeMake(0, 6);
    _card.layer.shadowRadius = 12;
    _missing.textColor = [UIColor whiteColor];
    if (!_url) {
        _studioBackground.centerColor = 0x363738;
        _studioBackground.edgeColor = 0x0e0f0f;
        return;
    }
    _dismissEditor = [[UIControl alloc] init];
    _dismissEditor.hidden = YES;
    [root addSubview:_dismissEditor];
    _editor = [[ExteriaQrEditor alloc] initWithSession:self.session media:self.media];
    [_editor addTarget:self action:@selector(editorResized) forControlEvents:UIControlEventEditingDidBegin | UIControlEventEditingDidEnd];
    [_editor addTarget:self action:@selector(updateStudio) forControlEvents:UIControlEventValueChanged];
    [_dismissEditor addTarget:_editor action:@selector(collapse) forControlEvents:UIControlEventTouchUpInside];
    [root addSubview:_editor];
    _share = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _share.accessibilityLabel = NSLocalizedString(NSClassFromString(@"UIActivityViewController") ? @"media.share" : @"chat.msg.copy", nil);
    [_share setImage:ExteriaSymbolImage(ExteriaSymbolShare, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
    [_share addTarget:self action:@selector(shareCard) forControlEvents:UIControlEventTouchUpInside];
    _save = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _save.accessibilityLabel = NSLocalizedString(@"media.save", nil);
    [_save setImage:ExteriaSymbolImage(ExteriaSymbolArrowDown, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
    [_save addTarget:self action:@selector(saveCard) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *button in [NSArray arrayWithObjects:_share, _save, nil]) {
        if (_apple) ExteriaAppleSurface(button, 22);
        else {
            button.backgroundColor = ExteriaColorCard();
            button.layer.cornerRadius = _classic ? 7 : 22;
            button.layer.borderColor = ExteriaColorHairline().CGColor;
            button.layer.borderWidth = _classic ? 1 : 0;
        }
    }
    [root addSubview:_share];
    [root addSubview:_save];
    [self updateStudio];
    [self drawCode];
}

- (void)drawCode {
    static uint8_t modules[EXTERIA_QR_MAX_MODULES];
    int side = 0;
    const char *text = _url.UTF8String;
    if (!text || exteria_qr_encode_min_version((const uint8_t *)text, strlen(text), EXTERIA_QR_LOGO_MIN_VERSION, modules, sizeof(modules), &side, NULL) != EXTERIA_OK) {
        NSLog(@"exteria: the profile link did not encode as a QR code");
        _missing.text = NSLocalizedString(@"media.share.failed", nil);
        _missing.hidden = NO;
        _card.hidden = YES;
        _editor.hidden = _share.hidden = _save.hidden = YES;
        return;
    }
    [_code setModules:[NSData dataWithBytes:modules length:(NSUInteger)(side * side)] side:side animated:YES];
}

- (void)copyLink {
    [UIPasteboard generalPasteboard].string = _url;
    ExteriaGiftAlert(self.screenTitle, NSLocalizedString(@"chat.link.copied", nil));
}

- (void)scanProfile {
    if (![ExteriaQrScanController scanningAvailable]) {
        ExteriaGiftAlert(self.screenTitle, NSLocalizedString(@"attach.camera.unavailable", nil));
        return;
    }
    ExteriaQrScanController *scan = [[[ExteriaQrScanController alloc] init] autorelease];
    scan.profileLinks = YES;
    scan.closeHandler = ^{ [self dismissViewControllerAnimated:YES completion:nil]; };
    scan.scanHandler = ^(NSString *link) {
        [self dismissViewControllerAnimated:YES completion:^{
            [[NSNotificationCenter defaultCenter] postNotificationName:ExteriaOpenLinkNotification object:self
                                                              userInfo:[NSDictionary dictionaryWithObject:link forKey:@"url"]];
        }];
    };
    [self presentViewController:scan animated:YES completion:nil];
}

- (void)updatePatternMotion {
    [_emojiPattern.layer removeAnimationForKey:@"qr.drift"];
    BOOL moving = _studioVisible && _emojiPattern.backgroundColor && !ExteriaReduceMotionEnabled();
    CGSize period = _editor.gift ? CGSizeMake(340, 300) : CGSizeMake(258, 140);
    CGRect frame = _studioBackground.bounds;
    if (moving) {
        frame.size.width += period.width;
        frame.size.height += period.height;
    }
    _emojiPattern.frame = frame;
    if (!moving) return;
    /* one whole repeat keeps the seam out of the visible area when the animation loops */
    CABasicAnimation *drift = [CABasicAnimation animationWithKeyPath:@"transform"];
    drift.fromValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    drift.toValue = [NSValue valueWithCATransform3D:CATransform3DMakeTranslation(-period.width, -period.height, 0)];
    drift.duration = _editor.gift ? 108 : 50;
    drift.repeatCount = HUGE_VALF;
    drift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [_emojiPattern.layer addAnimation:drift forKey:@"qr.drift"];
}

- (void)updateStudio {
    _studioBackground.centerColor = _editor.centerColor;
    _studioBackground.edgeColor = _editor.edgeColor;
    [_editor applyWallpaper:_wallpaper];
    _emojiPattern.backgroundColor = _editor.pattern;
    [self updatePatternMotion];
    UIColor *ink = _editor.ink;
    [_code setModuleTopColor:ink bottomColor:ink];
    _code.paperColor = [UIColor whiteColor];
    _link.textColor = ink;
    ExteriaStarGift *gift = _editor.gift;
    if (!gift) return;
    ExteriaGiftLoadPatternSymbol(self.media, gift.patternSticker, gift.backdropPattern, ^(UIImage *symbol) {
        if (_editor.gift != gift) return;
        [self drawGift:gift symbol:symbol model:nil];
        ExteriaRemoteFile *file = gift.sticker.file;
        if (!file) return;
        [self.media loadDataForFile:file completion:^(NSData *data) {
            if (_editor.gift != gift) return;
            ExteriaLottie *model = data ? [ExteriaLottie animationWithPackedData:data key:file.key] : nil;
            if (!model) {
                NSLog(@"exteria: QR gift model could not be loaded");
                return;
            }
            [model renderStillAtSide:188 completion:^(CGImageRef image) {
                if (_editor.gift != gift) return;
                if (image) [self drawGift:gift symbol:symbol model:[UIImage imageWithCGImage:image]];
                else NSLog(@"exteria: QR gift model did not render");
            }];
        }];
    });
}

- (void)drawGift:(ExteriaStarGift *)gift symbol:(UIImage *)symbol model:(UIImage *)model {
    if (_editor.gift != gift || (!symbol && !model)) return;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(340, 300), NO, MIN(2, ExteriaScreenScale()));
    for (NSInteger row = 0; row < 8; ++row) {
        for (NSInteger column = 0; column < 8; ++column) {
            CGRect frame = CGRectMake(1 + column * 42.5 + (row % 2) * 21, 8 + row * 37.5, 20, 20);
            [symbol drawInRect:frame blendMode:kCGBlendModeNormal alpha:0.36];
        }
    }
    [model drawInRect:CGRectMake(12, 28, 94, 94)];
    [model drawInRect:CGRectMake(182, 178, 94, 94)];
    UIImage *tile = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (tile) _emojiPattern.backgroundColor = [UIColor colorWithPatternImage:tile];
    [self updatePatternMotion];
}

- (void)editorResized {
    _dismissEditor.hidden = !_editor.expanded;
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : (_editor.expanded ? 0.42 : 0.34)
                          delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseInOut animations:^{
        [self layoutBody:[self bodyFrame]];
        [_editor layoutIfNeeded];
    } completion:nil];
}

- (UIImage *)cardImage {
    [_card layoutIfNeeded];
    CGSize canvas = CGSizeMake(360, 640);
    UIGraphicsBeginImageContextWithOptions(canvas, YES, 3);
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (context) {
        CGContextSaveGState(context);
        CGFloat scale = MAX(canvas.width / MAX(1, _studioBackground.bounds.size.width), canvas.height / MAX(1, _studioBackground.bounds.size.height));
        CGContextTranslateCTM(context, canvas.width / 2, canvas.height / 2);
        CGContextScaleCTM(context, scale, scale);
        CGContextTranslateCTM(context, -CGRectGetMidX(_studioBackground.bounds), -CGRectGetMidY(_studioBackground.bounds));
        [_studioBackground.layer renderInContext:context];
        CGContextRestoreGState(context);
        CGContextTranslateCTM(context, (canvas.width - _card.bounds.size.width) / 2, (canvas.height - _card.bounds.size.height) / 2 - 29.5);
        [_card.layer renderInContext:context];
    }
    UIImage *image = context ? UIGraphicsGetImageFromCurrentImageContext() : nil;
    UIGraphicsEndImageContext();
    if (!image) ExteriaGiftAlert(self.screenTitle, NSLocalizedString(@"media.share.failed", nil));
    return image;
}

- (void)saveCard {
    UIImage *image = [self cardImage];
    if (!image) return;
    _save.enabled = NO;
    [self retain];
    UIImageWriteToSavedPhotosAlbum(image, self, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)context {
    _save.enabled = YES;
    if (error) NSLog(@"exteria: QR save failed: %@", error);
    if (self.view.window) ExteriaGiftAlert(self.screenTitle, NSLocalizedString(error ? @"media.save.failed" : @"media.saved", nil));
    [self release];
}

- (void)shareCard {
    UIImage *image = [self cardImage];
    if (!image) return;
    Class activityClass = NSClassFromString(@"UIActivityViewController");
    if (!activityClass) {
        /* ios 5 has no activity sheet */
        [UIPasteboard generalPasteboard].image = image;
        ExteriaGiftAlert(self.screenTitle, NSLocalizedString(@"profile.copied", nil));
        return;
    }
    id activity = [[[activityClass alloc] initWithActivityItems:[NSArray arrayWithObject:image] applicationActivities:nil] autorelease];
    SEL selector = NSSelectorFromString(@"popoverPresentationController");
    if ([activity respondsToSelector:selector]) {
        id popover = [activity performSelector:selector];
        [popover setValue:_share forKey:@"sourceView"];
        [popover setValue:[NSValue valueWithCGRect:_share.bounds] forKey:@"sourceRect"];
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (CGRect)layoutTray:(CGRect)body {
    CGFloat width = body.size.width;
    BOOL compact = body.size.height < 330 && width >= 440;
    CGFloat inset = MIN(34, MAX(4, (width - 256) / 2));
    CGFloat y = CGRectGetMaxY(body) - 44 - MIN(34, body.size.height * 0.06);
    _share.frame = CGRectMake(body.origin.x + inset, y, 44, 44);
    _save.frame = CGRectMake(CGRectGetMaxX(body) - inset - 44, y, 44, 44);
    _share.alpha = _save.alpha = _editor.expanded ? 0 : 1;
    _dismissEditor.frame = body;
    if (compact && _editor.expanded) {
        CGFloat panel = MIN(360, width - 212);
        _editor.frame = CGRectMake(CGRectGetMaxX(body) - panel, body.origin.y, panel, body.size.height);
        body.size.width -= panel;
        return body;
    }
    if (_editor.expanded) {
        CGFloat height = exteria_qr_sheet_height(self.view.bounds.size.height, body.size.height);
        CGFloat span = MIN(width, 480);
        y = CGRectGetMaxY(body) - height;
        _editor.frame = CGRectMake(CGRectGetMidX(body) - span / 2, y, span, height);
    } else {
        _editor.frame = CGRectMake(floor(CGRectGetMidX(body) - 76), y, 152, 44);
    }
    body.size.height = MAX(0, y - body.origin.y);
    return body;
}

- (void)layoutBody:(CGRect)body {
    CGFloat width = body.size.width;
    CGRect whole = self.view.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!CGSizeEqualToSize(_studioBackground.bounds.size, whole.size)) {
        _studioBackground.frame = whole;
        [self updatePatternMotion];
    }
    _wallpaper.frame = whole;
    [CATransaction commit];
    _scroll.frame = body;

    CGSize missing = [_missing sizeThatFits:CGSizeMake(width - 64, 200)];
    _missing.frame = CGRectMake(32, 40, width - 64, missing.height);
    if (!_missing.hidden) {
        _scroll.contentSize = body.size;
        return;
    }

    body = [self layoutTray:body];
    _scroll.frame = body;
    exteria_qr_card card = exteria_qr_card_fit(body.size.width, body.size.height);
    CGFloat x = floor((body.size.width - card.width) / 2);
    CGFloat target = CGRectGetMidY(whole) - 29.5 - body.origin.y - card.height / 2;
    CGFloat gap = _editor.expanded ? 35 : 10;
    CGFloat y = MAX(10, floor(MIN(target, body.size.height - card.height - gap)));
    _card.bounds = CGRectMake(0, 0, 300, 319);
    _card.center = CGPointMake(x + card.width / 2, y + card.height / 2);
    _card.transform = CGAffineTransformMakeScale(card.width / 300, card.width / 300);
    _card.layer.cornerRadius = _classic ? 10 : (_apple ? 40 : 24);
    _card.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_card.bounds cornerRadius:_card.layer.cornerRadius].CGPath;
    _code.frame = CGRectMake(50, 50, 200, 200);
    _link.font = ExteriaFontBold(24);
    _link.frame = CGRectMake(20, 250, 260, 69);
    _scroll.contentSize = CGSizeMake(body.size.width, MAX(body.size.height, y + card.height + 10));
}

- (CGRect)bodyFrame {
    if (!_apple) return [super bodyFrame];
    UIEdgeInsets insets = ExteriaLayoutInsets(self);
    insets.top += 52;
    return UIEdgeInsetsInsetRect(self.view.bounds, insets);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _studioVisible = YES;
    [self updatePatternMotion];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _studioVisible = NO;
    [_emojiPattern.layer removeAnimationForKey:@"qr.drift"];
}

@end
