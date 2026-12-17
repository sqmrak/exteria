#import "exteria_qr_editor.h"

#import "exteria_theme.h"
#import "exteria_apple_surface.h"
#import "exteria_emoji_store.h"
#import "exteria_emoji_picker.h"
#import "exteria_gift_backdrop_view.h"
#import "exteria_gift_tiles.h"
#import "exteria_wallpaper.h"

typedef struct {
    uint32_t center, edge;
} ExteriaQrPalette;

static const ExteriaQrPalette ExteriaQrPalettes[] = {
    {0x363738, 0x0e0f0f}, {0x939da7, 0x475465}, {0x87cdf5, 0x3775bc}, {0x8db7ff, 0x4552bd},
    {0xb6a3ff, 0x6a48ad}, {0xe999ef, 0x9b4299}, {0xffacda, 0xc34685}, {0xff939e, 0xc13955},
    {0xffab8b, 0xd65941}, {0xffcd85, 0xcf7532}, {0xffe890, 0xcb9839}, {0xd9ed8d, 0x7d9d36},
    {0x96edab, 0x35964d}, {0x7ce0bb, 0x269479}, {0x86e5e3, 0x288eaa}, {0xbccae4, 0x687598},
    {0xe7be96, 0x996c49}, {0xf1dad8, 0xb87e83}
};
#define PALETTE_COUNT (sizeof(ExteriaQrPalettes) / sizeof(ExteriaQrPalettes[0]))
#define EMOJI_LIMIT 6
#define THEME_SAMPLES 6

@interface ExteriaQrEditor () <ExteriaEmojiPickerDelegate, ExteriaGiftGridDelegate> {
    ExteriaSession *_session;
    UIView *_tabs;
    UIView *_handle;
    UIScrollView *_colors;
    UILabel *_colorTitle;
    NSUInteger _paper;
    ExteriaEmojiPicker *_emoji;
    UIView *_strip;
    ExteriaGiftGridView *_grid;
    UIButton *_status;
    NSMutableArray *_selected;
    NSMutableArray *_tiles;
    NSMutableArray *_gifts;
    NSString *_offset;
    BOOL _loading;
    BOOL _loaded;
    NSUInteger _palette;
    NSInteger _tab;
}
@end

@implementation ExteriaQrEditor

@synthesize gift = _gift;

- (id)initWithSession:(ExteriaSession *)session media:(ExteriaMediaCache *)media {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _session = [session retain];
    _tab = -1;
    _selected = [[NSMutableArray alloc] init];
    _tiles = [[NSMutableArray alloc] init];
    _gifts = [[NSMutableArray alloc] init];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    _paper = (NSUInteger)[defaults integerForKey:@"exteria.qr.wallpaper"];
    if (_paper > THEME_SAMPLES) _paper = 0;
    _palette = (NSUInteger)[defaults integerForKey:@"exteria.qr.palette"];
    if (_palette >= PALETTE_COUNT) _palette = 0;
    for (NSString *text in [defaults stringArrayForKey:@"exteria.qr.emoji"]) {
        unichar units[32];
        size_t entry;
        if (!text.length || text.length > 32) continue;
        [text getCharacters:units range:NSMakeRange(0, text.length)];
        if (exteria_emoji_single(units, text.length, &entry)) [_selected addObject:[NSNumber numberWithUnsignedInteger:entry]];
        if (_selected.count == EMOJI_LIMIT) break;
    }
    self.clipsToBounds = YES;
    UIView *surface = [[[UIView alloc] initWithFrame:self.bounds] autorelease];
    surface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    surface.userInteractionEnabled = NO;
    if (ExteriaThemeIsApple()) ExteriaAppleSurfaceFill(surface, 0.88);
    else surface.backgroundColor = ExteriaColorCard();
    [self addSubview:surface];
    _tabs = [[UIView alloc] init];
    [self addSubview:_tabs];
    NSArray *icons = [NSArray arrayWithObjects:@"apple-qr-color", @"apple-qr-emoji", @"apple-qr-gift", nil];
    NSArray *titles = [NSArray arrayWithObjects:@"profile.qr.colors", @"panel.emoji", @"gifts.title", nil];
    for (NSInteger i = 0; i < 3; ++i) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = i;
        button.frame = CGRectMake(i * 54, 0, 44, 44);
        button.accessibilityLabel = NSLocalizedString([titles objectAtIndex:i], nil);
        [button setImage:ExteriaTintedAssetImage([icons objectAtIndex:i], 30, ExteriaColorTitle()) forState:UIControlStateNormal];
        [button addTarget:self action:@selector(openTab:) forControlEvents:UIControlEventTouchUpInside];
        [_tabs addSubview:button];
    }
    _handle = [[UIView alloc] init];
    _handle.backgroundColor = [ExteriaColorSecondary() colorWithAlphaComponent:0.45];
    _handle.layer.cornerRadius = 2;
    [self addSubview:_handle];
    UIControl *grip = [[[UIControl alloc] initWithFrame:CGRectMake(0, 0, 0, 20)] autorelease];
    grip.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [grip addTarget:self action:@selector(collapse) forControlEvents:UIControlEventTouchUpInside];
    [grip addGestureRecognizer:[[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)] autorelease]];
    [self insertSubview:grip belowSubview:_tabs];
    _colors = [[UIScrollView alloc] init];
    [self addSubview:_colors];
    _colorTitle = [[UILabel alloc] init];
    _colorTitle.backgroundColor = [UIColor clearColor];
    _colorTitle.text = [NSLocalizedString(@"profile.qr.colors", nil) uppercaseString];
    _colorTitle.textColor = ExteriaColorSecondary();
    _colorTitle.font = ExteriaFontSemibold(13);
    [_colors addSubview:_colorTitle];
    for (NSUInteger i = 1; i <= THEME_SAMPLES; ++i) {
        UIControl *button = [[[UIControl alloc] init] autorelease];
        button.tag = -(NSInteger)i;
        button.isAccessibilityElement = YES;
        button.accessibilityLabel = [NSString stringWithFormat:@"%@ %lu", NSLocalizedString(@"chatset.wallpaper.colors", nil), (unsigned long)i];
        UIImageView *sample = [[[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)] autorelease];
        [self drawWallpaper:i view:sample];
        [button addSubview:sample];
        [button addTarget:self action:@selector(pickColor:) forControlEvents:UIControlEventTouchUpInside];
        [_colors addSubview:button];
    }
    for (NSUInteger i = 0; i < PALETTE_COUNT; ++i) {
        UIControl *button = [[[UIControl alloc] init] autorelease];
        button.tag = (NSInteger)i;
        button.isAccessibilityElement = YES;
        button.accessibilityLabel = [NSString stringWithFormat:@"%@ %lu", NSLocalizedString(@"profile.qr.colors", nil), (unsigned long)i + 1];
        ExteriaGiftBackdropView *swatch = [[[ExteriaGiftBackdropView alloc] init] autorelease];
        swatch.centerColor = ExteriaQrPalettes[i].center;
        swatch.edgeColor = ExteriaQrPalettes[i].edge;
        swatch.userInteractionEnabled = NO;
        swatch.clipsToBounds = YES;
        [button addSubview:swatch];
        [button addTarget:self action:@selector(pickColor:) forControlEvents:UIControlEventTouchUpInside];
        [_colors addSubview:button];
    }
    _emoji = [[ExteriaEmojiPicker alloc] initWithFrame:CGRectMake(0, 0, 300, 180)];
    _emoji.session = session;
    _emoji.delegate = self;
    [self addSubview:_emoji];
    _strip = [[UIView alloc] init];
    [self addSubview:_strip];
    _grid = [[ExteriaGiftGridView alloc] initWithMedia:media];
    _grid.delegate = self;
    [self addSubview:_grid];
    _status = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_status setTitleColor:ExteriaColorTitle() forState:UIControlStateNormal];
    _status.titleLabel.numberOfLines = 0;
    _status.titleLabel.textAlignment = ExteriaTextAlignmentCenter;
    [_status addTarget:self action:@selector(loadGifts) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_status];
    return self;
}

- (void)dealloc {
    _grid.delegate = nil;
    _emoji.delegate = nil;
    _emoji.session = nil;
    [_session release];
    [_tabs release];
    [_handle release];
    [_colors release];
    [_colorTitle release];
    [_emoji release];
    [_strip release];
    [_selected release];
    [_grid release];
    [_gifts release];
    [_tiles release];
    [_status release];
    [_offset release];
    [_gift release];
    [super dealloc];
}

- (BOOL)expanded { return _tab >= 0; }
- (uint32_t)centerColor { return _gift ? _gift.backdropCenter : ExteriaQrPalettes[_palette].center; }
- (uint32_t)edgeColor { return _gift ? _gift.backdropEdge : ExteriaQrPalettes[_palette].edge; }

- (void)drawWallpaper:(NSUInteger)paper view:(UIImageView *)view {
    if (paper <= 2) {
        ExteriaApplyAppleWallpaper(view, paper == 2);
    } else {
        ExteriaWallpaperSetting setting = ExteriaWallpaperPreset(paper - 3);
        setting.pattern = 1;
        setting.intensity = 32;
        view.image = ExteriaWallpaperImage(setting, view.bounds.size);
        view.contentMode = UIViewContentModeScaleAspectFill;
        view.clipsToBounds = YES;
    }
}

- (void)applyWallpaper:(UIImageView *)view {
    view.hidden = !_paper || _gift;
    if (!view.hidden) [self drawWallpaper:_paper view:view];
}

- (UIColor *)ink {
    if (_paper && !_gift) return ExteriaColorOfRGB(0x23528a);
    uint32_t color = self.edgeColor;
    return ExteriaColorOfRGB(((color & 0xfefefe) >> 1) + ((color & 0xfcfcfc) >> 2));
}

- (UIColor *)pattern {
    if (!_selected.count || _gift) return nil;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(258, 140), NO, 0);
    for (NSUInteger i = 0; i < 6; ++i) {
        NSNumber *entry = [_selected objectAtIndex:i % _selected.count];
        UIImage *image = ExteriaEmojiImageNow(entry.unsignedIntegerValue);
        [image drawInRect:CGRectMake(2 + (i % 3) * 86 + (i / 3) * 43, 16 + (i / 3) * 70, 38, 38)];
    }
    UIImage *tile = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return tile ? [UIColor colorWithPatternImage:tile] : nil;
}

- (void)openTab:(UIButton *)button {
    _tab = button.tag;
    if (_tab == 2 && !_loaded) [self loadGifts];
    [self sendActionsForControlEvents:UIControlEventEditingDidBegin];
}

- (void)collapse {
    if (!self.expanded) return;
    _tab = -1;
    [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
}

- (void)pan:(UIPanGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateEnded) return;
    if ([gesture translationInView:self].y > 24 || [gesture velocityInView:self].y > 400) [self collapse];
}

- (void)changed {
    NSMutableArray *strings = [NSMutableArray array];
    for (NSNumber *entry in _selected) [strings addObject:ExteriaEmojiString(entry.unsignedIntegerValue)];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:strings forKey:@"exteria.qr.emoji"];
    [defaults setInteger:(NSInteger)_paper forKey:@"exteria.qr.wallpaper"];
    [defaults setInteger:(NSInteger)_palette forKey:@"exteria.qr.palette"];
    [self setNeedsLayout];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)pickColor:(UIControl *)button {
    [_gift release];
    _gift = nil;
    _paper = button.tag < 0 ? (NSUInteger)-button.tag : 0;
    if (!_paper) _palette = (NSUInteger)button.tag;
    [_selected removeAllObjects];
    [self changed];
}

- (void)toggleEmoji:(UIButton *)button {
    [self emojiPicker:_emoji didPickEntry:(size_t)button.tag];
}

- (void)emojiPickerDidCloseSearch:(ExteriaEmojiPicker *)picker {
    [self setNeedsLayout];
}

- (void)emojiPicker:(ExteriaEmojiPicker *)picker didPickEntry:(size_t)index {
    NSNumber *entry = [NSNumber numberWithUnsignedInteger:index];
    if ([_selected containsObject:entry]) [_selected removeObject:entry];
    else {
        if (_selected.count >= EMOJI_LIMIT) [_selected removeObjectAtIndex:0];
        [_selected addObject:entry];
    }
    [_gift release];
    _gift = nil;
    [self changed];
}

- (UIButton *)emojiButton:(NSUInteger)entry {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = (NSInteger)entry;
    button.accessibilityLabel = ExteriaEmojiString(entry);
    button.layer.cornerRadius = 12;
    if ([_selected containsObject:[NSNumber numberWithUnsignedInteger:entry]]) {
        button.backgroundColor = [ExteriaColorAccent() colorWithAlphaComponent:0.21];
        button.accessibilityTraits |= UIAccessibilityTraitSelected;
    }
    [button setImage:ExteriaEmojiImageNow(entry) forState:UIControlStateNormal];
    button.imageView.contentMode = UIViewContentModeScaleAspectFit;
    button.imageEdgeInsets = UIEdgeInsetsMake(6, 6, 6, 6);
    [button addTarget:self action:@selector(toggleEmoji:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)loadGifts {
    if (_loading || (_loaded && !_offset.length)) return;
    _loading = YES;
    [_status setTitle:NSLocalizedString(@"profile.loading", nil) forState:UIControlStateNormal];
    ExteriaDialog *owner = [ExteriaDialog savedMessagesOfUserId:[ExteriaSession accountIdInDirectory:_session.directory]];
    [_session loadSavedGiftsOfDialog:owner offset:_offset completion:^(NSArray *gifts, NSInteger total, NSString *next, NSString *errorName) {
        _loading = NO;
        if (!gifts) {
            [_status setTitle:ExteriaGiftErrorText(errorName) forState:UIControlStateNormal];
            if (_tiles.count) ExteriaGiftAlert(NSLocalizedString(@"gifts.title", nil), ExteriaGiftErrorText(errorName));
            return;
        }
        _loaded = YES;
        for (ExteriaSavedGift *saved in gifts) {
            if (!saved.gift.unique || !saved.gift.hasBackdropColors) continue;
            [_gifts addObject:saved.gift];
            [_tiles addObject:ExteriaTileForSavedGift(saved, NO)];
        }
        NSString *offset = [next isEqualToString:_offset] ? nil : [next copy];
        [_offset release];
        _offset = offset;
        [_grid setTiles:_tiles];
        [_status setTitle:NSLocalizedString(_offset.length ? @"profile.more" : @"gifts.mine.empty", nil) forState:UIControlStateNormal];
        [self setNeedsLayout];
    }];
}

- (void)giftGridReachedEnd:(ExteriaGiftGridView *)grid {
    if (_tab == 2 && _offset.length) [self loadGifts];
}

- (void)giftGrid:(ExteriaGiftGridView *)grid didSelectIndex:(NSUInteger)index {
    if (index >= _gifts.count) return;
    [_gift release];
    _gift = [[_gifts objectAtIndex:index] retain];
    [self changed];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    self.layer.cornerRadius = ExteriaThemeIsClassic() ? 7 : (self.expanded ? 27 : 22);
    _tabs.frame = CGRectMake((width - 152) / 2, 0, 152, 44);
    _tabs.hidden = self.expanded;
    _handle.hidden = !self.expanded;
    _handle.frame = CGRectMake((width - 36) / 2, 7, 36, 4);
    _colors.hidden = _tab != 0;
    _emoji.hidden = _tab != 1;
    _strip.hidden = _tab != 1 || !_selected.count;
    _grid.hidden = _tab != 2 || !_tiles.count;
    _status.hidden = _tab != 2 || _tiles.count;
    if (!self.expanded) return;
    CGRect area = CGRectMake(8, 20, width - 16, MAX(0, height - 20));
    if (_tab == 0) {
        _colors.frame = area;
        CGFloat step = MIN(62, floor(area.size.width / 6));
        CGFloat side = MIN(48, step - 8);
        _colorTitle.frame = CGRectMake(4, 70, area.size.width - 8, 17);
        for (UIView *button in _colors.subviews) {
            if (![button isKindOfClass:[UIControl class]]) continue;
            BOOL paper = button.tag < 0;
            NSInteger index = paper ? -button.tag - 1 : button.tag;
            BOOL selected = !_gift && (paper ? _paper == (NSUInteger)-button.tag : !_paper && _palette == (NSUInteger)index);
            button.frame = CGRectMake((area.size.width - 6 * step) / 2 + index % 6 * step + 1, (paper ? 1 : 100 + index / 6 * 66), step - 2, step - 2);
            button.layer.cornerRadius = (step - 2) / 2;
            button.layer.borderWidth = selected ? 2 : 0;
            button.layer.borderColor = ExteriaColorAccent().CGColor;
            button.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
            UIView *swatch = [button.subviews objectAtIndex:0];
            swatch.frame = CGRectInset(button.bounds, (step - 2 - side) / 2, (step - 2 - side) / 2);
            swatch.layer.cornerRadius = side / 2;
        }
        _colors.contentSize = CGSizeMake(area.size.width, 110 + 66 * ((PALETTE_COUNT + 5) / 6));
    } else if (_tab == 1) {
        if (!_strip.hidden) {
            CGFloat side = MIN(44, floor(area.size.width / _selected.count));
            _strip.frame = CGRectMake((width - side * _selected.count) / 2, 16, side * _selected.count, side);
            for (UIView *view in [[_strip.subviews copy] autorelease]) [view removeFromSuperview];
            NSUInteger i = 0;
            for (NSNumber *entry in _selected) {
                UIButton *button = [self emojiButton:entry.unsignedIntegerValue];
                button.frame = CGRectMake(i++ * side, 0, side, side);
                [_strip addSubview:button];
            }
            area.origin.y += side;
            area.size.height = MAX(0, area.size.height - side);
        }
        area.size.height = MAX(44, area.size.height);
        _emoji.frame = area;
    } else {
        _grid.frame = area;
        _status.frame = area;
    }
}

@end
