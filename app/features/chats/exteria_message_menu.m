#import "exteria_message_menu.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_animation.h"
#import "exteria_avatar_view.h"
#import "exteria_person.h"
#import "exteria_dismiss_pan.h"
#import "exteria_blur.h"
#import "exteria_classic_chrome.h"
#import "exteria_emoji_label.h"
#import "exteria_lottie_view.h"
#import "exteria_reaction_artwork.h"
#import "exteria_weak_reference.h"
#import "exteria_platform.h"
#import "exteria_theme.h"
#import "exteria_string_drawing.h"
#import "exteria_apple_surface.h"
#include "exteria_reaction_layout.h"

#define CARD_WIDTH 250.0
#define ROW_HEIGHT 48.0
#define HEADER_HEIGHT 44.0
#define BAND_HEIGHT 7.0
#define ICON_ROW_HEIGHT 56.0
#define PILL_HEIGHT 52.0
#define PILL_ITEM 42.0
#define PILL_PAD 7.0
#define GAP 8.0
#define EDGE 10.0
#define APPLE_PADDING 10.0
#define APPLE_TAIL 12.0
/* how many text rows show before the rest go behind "More" */
#define ROWS_SHOWN 3
#define REACTIONS_SHOWN 7
#define MORE_TAG 0xFFFFu

@implementation ExteriaMenuItem

@synthesize title = _title;
@synthesize symbol = _symbol;
@synthesize tag = _tag;
@synthesize destructive = _destructive;

+ (ExteriaMenuItem *)itemWithTitle:(NSString *)title symbol:(ExteriaSymbol)symbol tag:(NSUInteger)tag destructive:(BOOL)destructive {
    ExteriaMenuItem *item = [[[ExteriaMenuItem alloc] init] autorelease];
    item.title = title;
    item.symbol = symbol;
    item.tag = tag;
    item.destructive = destructive;
    return item;
}

- (void)dealloc {
    [_title release];
    [super dealloc];
}

@end

@interface ExteriaMessageMenu () {
    NSArray *_rows;
    NSArray *_icons;
    NSArray *_reactions;
    NSString *_headerText;
    BOOL _headerRead;
    BOOL _expanded;
    BOOL _closing;
    UIControl *_dim;
    UIScrollView *_litClip;
    UIImageView *_lit;
    CGRect _litOriginalFrame;
    CGFloat _litShift;
    ExteriaMediaCache *_media;
    ExteriaWeakReference *_weak;
    UIView *_pill;
    UIView *_card;
    UIScrollView *_actions;
    UIEdgeInsets _safe;
    CGSize _hostSize;
    /* the parts of the header that a late answer changes in place, so the card does not have to be built again while it is still coming in */
    UIImageView *_headerMark;
    UILabel *_headerLabel;
    UIView *_headerView;
    BOOL _shown;
    CGRect _bubble;
    BOOL _outgoing;
    void (^_pickHandler)(NSUInteger tag);
    void (^_reactionHandler)(ExteriaReaction *reaction);
    void (^_moreReactionsHandler)(void);
    void (^_dismissHandler)(void);
    void (^_headerHandler)(void);
    NSArray *_headerPeople;
    ExteriaAvatarCache *_headerCache;
    /* the line under it that counts the reactions of the message, with the first of those who reacted at its right end */
    NSString *_reactorsText;
    NSArray *_reactorsPeople;
    void (^_reactorsHandler)(void);
}
@end

@implementation ExteriaMessageMenu

@synthesize rows = _rows;
@synthesize icons = _icons;
@synthesize pickHandler = _pickHandler;
@synthesize reactionHandler = _reactionHandler;
@synthesize moreReactionsHandler = _moreReactionsHandler;
@synthesize dismissHandler = _dismissHandler;
@synthesize headerHandler = _headerHandler;
@synthesize reactorsHandler = _reactorsHandler;
@synthesize media = _media;

- (void)dealloc {
    [_weak clear];
    [_weak release];
    [_media release];
    [_rows release];
    [_icons release];
    [_reactions release];
    [_headerText release];
    [_dim release];
    [_sourceView release];
    [_lit release];
    [_litClip release];
    [_pill release];
    [_card release];
    [_headerMark release];
    [_headerLabel release];
    [_headerView release];
    [_pickHandler release];
    [_reactionHandler release];
    [_moreReactionsHandler release];
    [_dismissHandler release];
    [_headerHandler release];
    [_headerPeople release];
    [_headerCache release];
    [_reactorsText release];
    [_reactorsPeople release];
    [_reactorsHandler release];
    [super dealloc];
}

#pragma mark skin

static BOOL ExteriaMenuClassic(void) { return ExteriaThemeIsClassic(); }

/* the classic plate is charcoal on the dark tone, and a pale glossy one on the white tone, where a black plate sat on the light list like a hole */
static BOOL ExteriaMenuCharcoal(void) { return ExteriaMenuClassic() && ExteriaThemeIsDark(); }

static UIColor *ExteriaMenuText(void) { return ExteriaMenuCharcoal() ? ExteriaClassicMenuTextColor() : ExteriaColorTitle(); }
static UIColor *ExteriaMenuRed(void) { return ExteriaMenuCharcoal() ? ExteriaClassicMenuRedColor() : ExteriaColorBadgeRed(); }
static UIColor *ExteriaMenuBand(void) {
    if (ExteriaMenuCharcoal()) return [UIColor colorWithWhite:0 alpha:0.35];
    return ExteriaThemeIsDark() ? [UIColor colorWithWhite:1 alpha:0.07] : [UIColor colorWithWhite:0 alpha:0.06];
}

/* the plate behind the rows: a flat card in the modern style, a glossy charcoal plate with a lit edge in the classic one */
static void ExteriaMenuSkin(UIView *view, CGFloat radius) {
    if (ExteriaMenuClassic()) {
        ExteriaClassicApplyMenuPlate(view, radius);
        return;
    }
    view.layer.cornerRadius = radius;
    view.layer.shadowColor = [UIColor blackColor].CGColor;
    view.layer.shadowOpacity = ExteriaThemeIsDark() ? 0.5 : 0.22;
    view.layer.shadowRadius = 14;
    view.layer.shadowOffset = CGSizeMake(0, 5);
    if (ExteriaThemeIsApple()) ExteriaAppleSurfaceWithAlpha(view, radius, 0.94);
    else view.backgroundColor = ExteriaColorCard();
    ExteriaSetShadowPath(view, radius);
}

#pragma mark content

- (void)setHeaderText:(NSString *)text read:(BOOL)read {
    BOOL hadHeader = _headerText.length > 0;
    [_headerText release];
    _headerText = [text copy];
    _headerRead = read;
    if (!_card) return;
    /* the same line with other words keeps the card as it is; only a header that appears or goes needs the rows moved */
    if (hadHeader && _headerText.length && _headerLabel) {
        _headerLabel.text = _headerText;
        _headerMark.image = ExteriaCheckImage(_headerRead, 18, ExteriaMenuText());
        if (_headerHandler && _headerView.subviews.count < 3) {
            UIButton *button = ExteriaButton();
            button.frame = _headerView.bounds;
            button.accessibilityLabel = _headerText;
            [button addTarget:self action:@selector(headerTapped) forControlEvents:UIControlEventTouchUpInside];
            [_headerView addSubview:button];
        }
        return;
    }
    [self rebuildAnimated:NO];
}

- (void)setHeaderPeople:(NSArray *)people cache:(ExteriaAvatarCache *)cache {
    [_headerPeople release];
    _headerPeople = [people copy];
    [_headerCache release];
    _headerCache = [cache retain];
    if (!_card || !_headerText.length) return;
    [self rebuildAnimated:NO];
}

- (void)setReactorsText:(NSString *)text {
    [_reactorsText release];
    _reactorsText = [text copy];
    if (_card) [self rebuildAnimated:NO];
}

- (void)setReactorsPeople:(NSArray *)people cache:(ExteriaAvatarCache *)cache {
    [_reactorsPeople release];
    _reactorsPeople = [people copy];
    [_headerCache release];
    _headerCache = [cache retain];
    if (!_card || !_reactorsText.length) return;
    [self rebuildAnimated:NO];
}

- (void)setReactions:(NSArray *)reactions {
    [_reactions release];
    _reactions = [reactions copy];
    if (!_card) return;
    if (_closing) return;
    if (!_shown || ExteriaThemeIsApple()) {
        [_pill removeFromSuperview];
        [_pill release];
        _pill = nil;
        [self rebuildAnimated:NO];
        return;
    }
    /* the answer came after the menu was up: the pill grows in beside the card, and the card stays where it is drawn */
    [_pill removeFromSuperview];
    [_pill release];
    _pill = _reactions.count ? [[self buildPill] retain] : nil;
    if (!_pill) return;
    [self addSubview:_pill];
    _pill.alpha = 0;
    _pill.transform = CGAffineTransformMakeTranslation(0, 8);
    [self layoutStack];
    ExteriaAnimateView(_pill, CGAffineTransformIdentity, 1, ExteriaPopupCurve(YES), nil);
}

/* the rows that show now: all of them, or the first few and the entry that opens the rest */
- (NSArray *)visibleRows {
    if (ExteriaThemeIsApple() || _expanded || _rows.count <= ROWS_SHOWN + 1) return _rows;
    NSMutableArray *shown = [NSMutableArray arrayWithArray:[_rows subarrayWithRange:NSMakeRange(0, ROWS_SHOWN)]];
    [shown addObject:[ExteriaMenuItem itemWithTitle:NSLocalizedString(@"chat.msg.more", nil) symbol:ExteriaSymbolEllipsis tag:MORE_TAG destructive:NO]];
    return shown;
}

- (UIView *)bandOfWidth:(CGFloat)width {
    UIView *band = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, BAND_HEIGHT)] autorelease];
    band.backgroundColor = ExteriaMenuBand();
    return band;
}

- (UIButton *)rowForItem:(ExteriaMenuItem *)item width:(CGFloat)width {
    UIButton *row = ExteriaButton();
    BOOL apple = ExteriaThemeIsApple();
    CGFloat height = apple ? 44 : ROW_HEIGHT;
    if (apple) {
        width -= 2 * APPLE_PADDING;
        row.layer.cornerRadius = 20;
    }
    row.frame = CGRectMake(0, 0, width, height);
    row.tag = (NSInteger)item.tag;
    row.accessibilityLabel = item.title;
    [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
    [row addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown];
    [row addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    if (apple) {
        [row addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDragEnter];
        [row addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchDragExit];
    }
    UIColor *color = item.destructive ? ExteriaMenuRed() : ExteriaMenuText();
    UIImageView *icon = [[[UIImageView alloc] initWithImage:ExteriaSymbolImage(item.symbol, 24, color)] autorelease];
    icon.contentMode = UIViewContentModeCenter;
    icon.frame = CGRectMake(apple ? 11 : 14, (height - 28) / 2, 30, 28);
    icon.userInteractionEnabled = NO;
    [row addSubview:icon];
    UILabel *label = [[[UILabel alloc] initWithFrame:CGRectMake(apple ? 50 : 58, 0, width - (apple ? 58 : 70), height)] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = color;
    label.text = item.title;
    if (apple) ExteriaLabelFitToWidth(label, 14);
    label.userInteractionEnabled = NO;
    if (ExteriaMenuClassic()) ExteriaClassicStyleMenuLabel(label, 16);
    else label.font = apple ? [UIFont systemFontOfSize:17] : ExteriaFontMedium(16.5);
    [row addSubview:label];
    return row;
}

- (void)rowDown:(UIButton *)row {
    if (ExteriaThemeIsApple()) {
        row.backgroundColor = [ExteriaColorTitle() colorWithAlphaComponent:0.11];
        return;
    }
    row.backgroundColor = ExteriaMenuClassic() ? ExteriaClassicMenuPressColor() : ExteriaColorField();
}

- (void)rowUp:(UIButton *)row { row.backgroundColor = [UIColor clearColor]; }

/* a line of the top of the card: a mark, a text, and at the right end the first three faces, each over the edge of the one before, as in the other clients; a tap runs action */
- (UIView *)headerLineWithMark:(UIImage *)markImage text:(NSString *)text people:(NSArray *)people action:(SEL)action width:(CGFloat)width
                       outMark:(UIImageView **)outMark outLabel:(UILabel **)outLabel {
    UIView *header = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, HEADER_HEIGHT)] autorelease];
    UIImageView *mark = [[[UIImageView alloc] initWithImage:markImage] autorelease];
    mark.frame = CGRectMake(16, (HEADER_HEIGHT - mark.image.size.height) / 2, mark.image.size.width, mark.image.size.height);
    [header addSubview:mark];
    CGFloat textX = CGRectGetMaxX(mark.frame) + 10;
    NSUInteger faces = MIN(people.count, (NSUInteger)3);
    CGFloat faceSide = 24, faceStep = 16;
    CGFloat facesWidth = faces ? faceSide + (CGFloat)(faces - 1) * faceStep : 0;
    CGFloat textRoom = width - textX - 12 - (faces ? facesWidth + 8 : 0);
    for (NSUInteger i = 0; i < faces; ++i) {
        ExteriaPerson *person = [people objectAtIndex:i];
        ExteriaAvatarView *face = [[[ExteriaAvatarView alloc] initWithFrame:CGRectMake(width - 14 - facesWidth + (CGFloat)i * faceStep, (HEADER_HEIGHT - faceSide) / 2, faceSide, faceSide)] autorelease];
        face.circular = YES;
        face.seed = (NSUInteger)(person.userId % 1000003);
        face.initials = person.initials;
        face.deleted = person.deleted;
        face.userInteractionEnabled = NO;
        [face setPhoto:person.photo cache:_headerCache];
        [header addSubview:face];
    }
    UILabel *label = [[[UILabel alloc] initWithFrame:CGRectMake(textX, 0, textRoom, HEADER_HEIGHT)] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.font = ExteriaMenuClassic() ? [UIFont boldSystemFontOfSize:15] : ExteriaFontMedium(15.5);
    label.textColor = ExteriaMenuText();
    label.text = text;
    label.adjustsFontSizeToFitWidth = YES;
    [header addSubview:label];
    if (action) {
        UIButton *button = ExteriaButton();
        button.frame = header.bounds;
        button.accessibilityLabel = text;
        [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:button];
    }
    if (outMark) *outMark = mark;
    if (outLabel) *outLabel = label;
    return header;
}

/* the card: header, rows and glyph row, with a band between each part, built again whenever its content or the open "More" changes */
- (UIView *)buildCardWithMaxHeight:(CGFloat)maxHeight {
    BOOL apple = ExteriaThemeIsApple();
    CGFloat width = MIN(CARD_WIDTH, self.bounds.size.width - 2 * EDGE);
    if (apple) {
        CGFloat desired = _headerText.length || _reactorsText.length ? 240 : 220;
        for (ExteriaMenuItem *item in _rows) {
            desired = MAX(desired, ceil(ExteriaStringSize(item.title, ExteriaFontRegular(17)).width) + 78);
            if (desired >= 240) break;
        }
        width = MIN(MIN(desired, 240), self.bounds.size.width - _safe.left - _safe.right - 24);
    }
    UIView *content = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 0)] autorelease];
    CGFloat y = apple ? APPLE_PADDING : 0;
    [_headerMark release];
    [_headerLabel release];
    [_headerView release];
    _headerMark = nil;
    _headerLabel = nil;
    _headerView = nil;
    if (_headerText.length) {
        UIImageView *mark = nil;
        UILabel *label = nil;
        UIView *header = [self headerLineWithMark:ExteriaCheckImage(_headerRead, 18, ExteriaMenuText()) text:_headerText people:_headerPeople
                                          action:_headerHandler ? @selector(headerTapped) : NULL width:width outMark:&mark outLabel:&label];
        header.frame = CGRectMake(0, y, width, HEADER_HEIGHT);
        _headerView = [header retain];
        _headerMark = [mark retain];
        _headerLabel = [label retain];
        [content addSubview:header];
        y += HEADER_HEIGHT;
    }
    if (_reactorsText.length) {
        UIView *line = [self headerLineWithMark:ExteriaSymbolImage(ExteriaSymbolHeartOutline, 20, ExteriaMenuText()) text:_reactorsText people:_reactorsPeople
                                        action:_reactorsHandler ? @selector(reactorsTapped) : NULL width:width outMark:NULL outLabel:NULL];
        line.frame = CGRectMake(0, y, width, HEADER_HEIGHT);
        [content addSubview:line];
        y += HEADER_HEIGHT;
    }
    if (_headerText.length || _reactorsText.length) {
        UIView *band = [self bandOfWidth:width];
        band.frame = apple ? CGRectMake(18, y + 4, width - 36, 1) : CGRectMake(0, y, width, BAND_HEIGHT);
        [content addSubview:band];
        y += apple ? 9 : BAND_HEIGHT;
    }
    CGFloat rowHeight = apple ? 44 : ROW_HEIGHT;
    NSArray *visible = [self visibleRows];
    for (ExteriaMenuItem *item in visible) {
        UIButton *row = [self rowForItem:item width:width];
        row.frame = CGRectMake(apple ? APPLE_PADDING : 0, y, row.bounds.size.width, rowHeight);
        [content addSubview:row];
        y += rowHeight;
    }
    if (!apple && visible.count && _icons.count) {
        UIView *band = [self bandOfWidth:width];
        band.frame = CGRectMake(0, y, width, BAND_HEIGHT);
        [content addSubview:band];
        y += BAND_HEIGHT;
    }
    if (!apple && _icons.count) {
        CGFloat each = width / (CGFloat)_icons.count;
        for (NSUInteger i = 0; i < _icons.count; ++i) {
            ExteriaMenuItem *item = [_icons objectAtIndex:i];
            UIButton *button = ExteriaButton();
            button.frame = CGRectMake(each * (CGFloat)i, y, each, ICON_ROW_HEIGHT);
            button.tag = (NSInteger)item.tag;
            button.accessibilityLabel = item.title;
            [button setImage:ExteriaSymbolImage(item.symbol, 26, item.destructive ? ExteriaMenuRed() : ExteriaMenuText()) forState:UIControlStateNormal];
            [button addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
            [button addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown];
            [button addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
            [content addSubview:button];
        }
        y += ICON_ROW_HEIGHT;
    }
    if (apple) y += APPLE_PADDING;
    content.frame = CGRectMake(0, 0, width, y);
    UIView *card = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, width, MIN(y, maxHeight))] autorelease];
    ExteriaMenuSkin(card, ExteriaMenuClassic() ? 10 : (apple ? MIN(30, card.bounds.size.height / 2) : 18));
    UIScrollView *clip = [[[UIScrollView alloc] initWithFrame:card.bounds] autorelease];
    _actions = clip;
    clip.scrollsToTop = NO;
    clip.contentSize = content.bounds.size;
    clip.layer.cornerRadius = card.layer.cornerRadius;
    clip.clipsToBounds = YES;
    clip.showsVerticalScrollIndicator = NO;
    clip.bounces = y > maxHeight;
    [clip addSubview:content];
    [card addSubview:clip];
    return card;
}

/* the reactions of the pill pop in together with the animation the server keeps for each; the still icon stays under it until its
   first frame is drawn and comes back when it has played, and the lottie view leaves as soon as it is done, since a parsed animation costs a few megabytes */
#define APPEAR_SIDE 30.0
/* a reaction under a finger grows by this much */
#define PRESS_SCALE 1.22

- (void)playAppearOfReaction:(ExteriaReaction *)reaction inButton:(UIButton *)button label:(UIView *)label {
    if (reaction.row.kind != EXTERIA_REACTION_EMOJI || !_media || ExteriaReduceMotionEnabled()) return;
    ExteriaReactionArtwork *artwork = [ExteriaReactionArtwork artForEmoji:reaction.emoji];
    if (!artwork) return;
    [ExteriaReactionArtwork attachStillOfArtwork:artwork toButton:button side:APPEAR_SIDE media:_media];
    if (!_weak) _weak = [[ExteriaWeakReference referenceTo:self] retain];
    ExteriaWeakReference *weak = _weak;
    [ExteriaReactionArtwork animationViewForDocument:artwork.appear media:_media completion:^(ExteriaLottieView *view) {
        ExteriaMessageMenu *menu = weak.target;
        if (!view || !menu || menu->_closing || !button.superview) return;
        view.userInteractionEnabled = NO;
        view.frame = CGRectMake(floor((button.bounds.size.width - APPEAR_SIDE) / 2), floor((button.bounds.size.height - APPEAR_SIDE) / 2), APPEAR_SIDE, APPEAR_SIDE);
        view.hidden = YES;
        [button addSubview:view];
        __block ExteriaLottieView *playing = view;
        view.firstFrameHandler = ^{ playing.hidden = NO; label.hidden = YES; [button viewWithTag:EXTERIA_REACTION_STILL_TAG].hidden = YES; };
        view.finishHandler = ^{ [playing removeFromSuperview]; [ExteriaReactionArtwork showRestingViewInButton:button]; };
        [view playOnce];
    }];
}

/* the reaction under the finger swells, and settles back when the finger lifts or leaves it */
- (void)reactionDown:(UIButton *)button {
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.12 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ button.transform = CGAffineTransformMakeScale(PRESS_SCALE, PRESS_SCALE); } completion:nil];
}

- (void)reactionUp:(UIButton *)button {
    [UIView animateWithDuration:ExteriaReduceMotionEnabled() ? 0 : 0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ button.transform = CGAffineTransformIdentity; } completion:nil];
}

/* the pill of reactions: the first of them and an arrow that opens the whole list */
- (UIView *)buildPill {
    BOOL apple = ExteriaThemeIsApple();
    CGFloat arrow = apple ? 32 : 36;
    CGFloat pitch = PILL_ITEM;
    CGFloat width, origin = 0, tail = 0;
    NSUInteger shown = MIN(_reactions.count, (NSUInteger)REACTIONS_SHOWN);
    if (apple) {
        exteria_reaction_bar bar;
        CGFloat anchor = _outgoing ? CGRectGetMaxX(_bubble) : CGRectGetMinX(_bubble);
        if (exteria_reaction_bar_place(_safe.left + 6, self.bounds.size.width - _safe.right - 6, anchor, _outgoing,
                                        _reactions.count, &bar) != EXTERIA_OK) return nil;
        shown = bar.count;
        pitch = bar.pitch;
        width = bar.width;
        origin = bar.x;
        tail = bar.tail;
    } else {
        CGFloat room = self.bounds.size.width - 2 * EDGE - 2 * PILL_PAD - arrow - 6;
        shown = MIN(shown, (NSUInteger)floor(MAX(0, room) / PILL_ITEM));
        width = 2 * PILL_PAD + (CGFloat)shown * PILL_ITEM + 6 + arrow;
    }
    UIView *pill = [[[UIView alloc] initWithFrame:CGRectMake(origin, 0, width, PILL_HEIGHT)] autorelease];
    ExteriaMenuSkin(pill, PILL_HEIGHT / 2);
    if (apple && !self.hidesReactionTail) {
        for (int i = 0; i < 2; ++i) {
            CGFloat side = i ? 8 : 16;
            CGFloat x = tail + (i ? (_outgoing ? 9 : -9) : 0);
            UIView *dot = [[[UIView alloc] initWithFrame:CGRectMake(x - side / 2, PILL_HEIGHT + (i ? 10 : -8), side, side)] autorelease];
            dot.layer.cornerRadius = side / 2;
            dot.backgroundColor = ExteriaColorBar();
            dot.userInteractionEnabled = NO;
            [pill addSubview:dot];
        }
    }
    for (NSUInteger i = 0; i < shown; ++i) {
        ExteriaReaction *reaction = [_reactions objectAtIndex:i];
        UIButton *button = ExteriaButton();
        button.frame = CGRectMake(PILL_PAD + (CGFloat)i * pitch, (PILL_HEIGHT - pitch) / 2, pitch, pitch);
        button.tag = (NSInteger)i;
        button.layer.cornerRadius = pitch / 2;
        if (reaction.chosen) button.backgroundColor = [ExteriaColorAccent() colorWithAlphaComponent:0.35];
        button.accessibilityLabel = reaction.displayText;
        [button addTarget:self action:@selector(reactionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [button addTarget:self action:@selector(reactionDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
        [button addTarget:self action:@selector(reactionUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        ExteriaEmojiLabel *label = [[[ExteriaEmojiLabel alloc] init] autorelease];
        label.text = reaction.displayText;
        label.entities = reaction.displayEntities;
        label.blanksPlainEmoji = !apple && reaction.row.kind != EXTERIA_REACTION_PAID;
        label.font = ExteriaFontRegular(27);
        label.textAlignment = ExteriaTextAlignmentCenter;
        label.frame = button.bounds;
        label.userInteractionEnabled = NO;
        label.tag = EXTERIA_REACTION_LABEL_TAG;
        [button addSubview:label];
        [pill addSubview:button];
        [self playAppearOfReaction:reaction inButton:button label:label];
    }
    UIButton *more = ExteriaButton();
    more.frame = CGRectMake(width - PILL_PAD - arrow, (PILL_HEIGHT - arrow) / 2, arrow, arrow);
    more.layer.cornerRadius = arrow / 2;
    more.backgroundColor = ExteriaMenuCharcoal() ? [UIColor colorWithWhite:1 alpha:0.18] : (ExteriaMenuClassic() ? [UIColor colorWithWhite:0 alpha:0.1] : [UIColor colorWithWhite:0.5 alpha:0.3]);
    if (apple) more.backgroundColor = [ExteriaColorTitle() colorWithAlphaComponent:0.09];
    /* the arrow is the chevron of the lists turned a quarter */
    [more setImage:ExteriaSymbolImage(ExteriaSymbolChevronRight, 18, ExteriaMenuText()) forState:UIControlStateNormal];
    more.imageView.transform = CGAffineTransformMakeRotation(M_PI_2);
    more.accessibilityLabel = NSLocalizedString(@"chat.reactions", nil);
    [more addTarget:self action:@selector(moreReactionsTapped) forControlEvents:UIControlEventTouchUpInside];
    [pill addSubview:more];
    return pill;
}

#pragma mark layout

/* the reaction pill sits above the visible message and the card below it */
- (void)layoutStack {
    CGSize size = self.bounds.size;
    CGFloat top = EDGE + (ExteriaThemeIsClassic() ? 0 : 20), bottom = size.height - EDGE;
    BOOL apple = ExteriaThemeIsApple();
    if (apple) {
        top = MAX(20, _safe.top) + 8;
        bottom = size.height - _safe.bottom - 12;
    }
    CGFloat pillHeight = _pill ? PILL_HEIGHT + (apple && !self.hidesReactionTail ? APPLE_TAIL : 0) : 0;
    CGFloat cardHeight = _card.frame.size.height;
    CGFloat cardY = MIN(CGRectGetMaxY(_bubble) + GAP, bottom - cardHeight);
    CGFloat pillY = top;
    double calculatedPill = 0, calculatedCard = 0, shift = 0;
    if ((_pill || ExteriaThemeIsApple()) && exteria_reaction_menu_stack(top, bottom, CGRectGetMinY(_bubble), CGRectGetMaxY(_bubble), pillHeight, cardHeight, GAP,
                                             &calculatedPill, &calculatedCard, &shift) == EXTERIA_OK) {
        pillY = (CGFloat)calculatedPill;
        cardY = (CGFloat)calculatedCard;
    }
    if (ExteriaThemeIsApple() && _lit) {
        CGFloat start = pillY + pillHeight + GAP;
        CGFloat room = MAX(1, cardY - GAP - start);
        BOOL scroll = _bubble.size.height > room + 1 || _litOriginalFrame.size.height > self.bounds.size.height;
        CGFloat offset = _litClip.contentOffset.y;
        _litClip.userInteractionEnabled = scroll;
        _litClip.scrollEnabled = scroll;
        _litClip.frame = scroll ? CGRectMake(0, start, size.width, room) : self.bounds;
        _litClip.contentSize = CGSizeMake(size.width, scroll ? _litOriginalFrame.size.height : size.height);
        if (scroll) {
            /* keep the visible passage of a message taller than the screen when it is lifted */
            CGFloat initial = MAX(0, start - _litOriginalFrame.origin.y);
            _litClip.contentOffset = CGPointMake(0, MIN(_litOriginalFrame.size.height - room, _shown && offset > 0 ? offset : initial));
            _lit.frame = CGRectOffset(_litOriginalFrame, 0, -_litOriginalFrame.origin.y);
        } else {
            _litClip.contentOffset = CGPointZero;
            [self moveLitBy:(CGFloat)shift];
        }
    } else {
        [self moveLitBy:(CGFloat)shift];
    }
    CGFloat cardX = _outgoing ? CGRectGetMaxX(_bubble) - _card.frame.size.width : CGRectGetMinX(_bubble);
    if (apple) {
        cardX += _outgoing ? -7 : 2;
        cardX = MAX(_safe.left + 12, MIN(cardX, size.width - _safe.right - 12 - _card.bounds.size.width));
    } else {
        cardX = MIN(MAX(EDGE, cardX), size.width - EDGE - _card.frame.size.width);
    }
    _card.frame = CGRectMake(cardX, cardY, _card.frame.size.width, cardHeight);
    if (_pill) {
        if (apple) {
            _pill.center = CGPointMake(_pill.center.x, pillY + PILL_HEIGHT / 2);
        } else {
            CGFloat pillX = _outgoing ? CGRectGetMaxX(_bubble) - _pill.frame.size.width : CGRectGetMinX(_bubble);
            pillX = MIN(MAX(EDGE, pillX), size.width - EDGE - _pill.frame.size.width);
            _pill.frame = CGRectMake(pillX, pillY, _pill.frame.size.width, pillHeight);
        }
    }
}

/* the lit copy of the message makes room for the pill and the card by the shift the layout asks for; once the menu is up it slides there, and it slides back when the menu
   goes, so the message never jumps between the lit copy and the one in the list */
- (void)moveLitBy:(CGFloat)shift {
    if (!_lit) return;
    BOOL changed = shift != _litShift;
    _litShift = shift;
    CGRect target = CGRectOffset(_litOriginalFrame, 0, shift);
    if (!_shown || !changed || ExteriaReduceMotionEnabled()) {
        _lit.frame = target;
        return;
    }
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ _lit.frame = target; } completion:nil];
}

- (void)rebuildAnimated:(BOOL)animated {
    if (_closing) return;
    CGFloat available = self.bounds.size.height - 2 * EDGE - 24 - (_reactions.count ? PILL_HEIGHT + GAP : 0);
    BOOL apple = ExteriaThemeIsApple();
    if (apple) {
        available = self.bounds.size.height - MAX(20, _safe.top) - _safe.bottom - 20;
        if (_reactions.count) available -= PILL_HEIGHT + (self.hidesReactionTail ? 0 : APPLE_TAIL);
        CGFloat reserve = MAX(56, available * 0.42);
        available -= MIN(CGRectGetHeight(_bubble), reserve) + 2 * GAP;
    }
    CGFloat offset = apple && _actions ? _actions.contentOffset.y : 0;
    [_card removeFromSuperview];
    [_card release];
    _card = [[self buildCardWithMaxHeight:MAX(apple ? 44 : 120, available)] retain];
    if (offset > 0) _actions.contentOffset = CGPointMake(0, MIN(offset, _actions.contentSize.height - _actions.bounds.size.height));
    /* late read receipts must not replay the reaction animations */
    if (!apple || !_pill) {
        [_pill removeFromSuperview];
        [_pill release];
        _pill = _reactions.count ? [[self buildPill] retain] : nil;
    }
    [self addSubview:_card];
    if (!apple) ExteriaAddDismissPan(_card, self, @selector(dismiss));
    if (_pill) [self addSubview:_pill];
    [self layoutStack];
    if (animated) {
        _card.alpha = 0;
        [UIView animateWithDuration:0.16 animations:^{ _card.alpha = 1; }];
    }
}

#pragma mark show and close

/* the card opens as the popup of exteraless does: its background grows from the edge that is next to the message while it fades in, and the rows come one after
   another, each from 6 points off, over 150 ms plus 16 ms a row; nothing scales, so there is no overshoot to see */
static void ExteriaRevealCard(UIView *card, BOOL fromTop) {
    UIView *content = nil;
    if (card.subviews.count) {
        UIView *clip = [card.subviews objectAtIndex:0];
        if (clip.subviews.count) content = [clip.subviews objectAtIndex:0];
    }
    NSUInteger count = content.subviews.count;
    CFTimeInterval duration = 0.15 + 0.016 * (CFTimeInterval)count;
    /* the margin keeps the shadow outside the card visible while the mask grows */
    const CGFloat margin = 24;
    CGRect full = CGRectInset(card.bounds, -margin, -margin);
    CGRect start = CGRectMake(full.origin.x, fromTop ? full.origin.y : CGRectGetMaxY(full) - margin, full.size.width, margin);
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = card.bounds;
    mask.fillColor = [UIColor blackColor].CGColor;
    mask.path = [UIBezierPath bezierPathWithRect:full].CGPath;
    card.layer.mask = mask;
    CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ card.layer.mask = nil; }];
    CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"path"];
    grow.fromValue = (id)[UIBezierPath bezierPathWithRect:start].CGPath;
    grow.toValue = (id)[UIBezierPath bezierPathWithRect:full].CGPath;
    grow.duration = duration;
    grow.timingFunction = ease;
    [mask addAnimation:grow forKey:@"exteria.menu.reveal"];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = [NSNumber numberWithFloat:0];
    fade.toValue = [NSNumber numberWithFloat:1];
    fade.duration = duration;
    fade.timingFunction = ease;
    [card.layer addAnimation:fade forKey:@"exteria.menu.fade"];
    [CATransaction commit];
    for (NSUInteger i = 0; i < count; ++i) {
        UIView *row = [content.subviews objectAtIndex:i];
        CFTimeInterval delay = count > 1 ? duration * 0.4 * (CFTimeInterval)i / (CFTimeInterval)(count - 1) : 0;
        CABasicAnimation *rowFade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        rowFade.fromValue = [NSNumber numberWithFloat:0];
        rowFade.toValue = [NSNumber numberWithFloat:1];
        CABasicAnimation *rowMove = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
        rowMove.fromValue = [NSNumber numberWithFloat:fromTop ? -6 : 6];
        rowMove.toValue = [NSNumber numberWithFloat:0];
        CAAnimationGroup *group = [CAAnimationGroup animation];
        group.animations = [NSArray arrayWithObjects:rowFade, rowMove, nil];
        group.duration = duration * 0.6;
        group.beginTime = [row.layer convertTime:CACurrentMediaTime() fromLayer:nil] + delay;
        group.fillMode = kCAFillModeBackwards;
        group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        /* each row fades and moves alone, and a row with a label and a picture is a group that fades off screen on every frame unless it is a bitmap first */
        ExteriaCacheForMotion(row);
        [row.layer addAnimation:group forKey:@"exteria.menu.row"];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((duration + 0.05) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (UIView *row in content.subviews) ExteriaUncacheAfterMotion(row);
    });
}

- (void)willMoveToSuperview:(UIView *)view {
    if (!view && _sourceView) {
        _sourceView.hidden = NO;
        self.sourceView = nil;
    }
    [super willMoveToSuperview:view];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    /* the scroll view spans the row, but only the lifted bubble should scroll */
    if (_litClip && (hit == _litClip || [hit isDescendantOfView:_litClip]) &&
        (point.x < CGRectGetMinX(_bubble) || point.x > CGRectGetMaxX(_bubble))) return _dim;
    return hit;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    /* a rotated chat reflows its rows, so the captured bubble no longer matches */
    if (_shown && !_closing && ExteriaThemeIsApple() && !CGSizeEqualToSize(_hostSize, self.bounds.size)) [self dismiss];
}

- (BOOL)cardOpensDownward {
    return CGRectGetMidY(_card.frame) >= CGRectGetMidY(_bubble);
}

- (CGAffineTransform)collapsedAppleCardTransform {
    /* anchor the reveal to the lifted edge even when half the message is offscreen */
    CGFloat x = _outgoing ? CGRectGetMaxX(_bubble) - 30 : CGRectGetMinX(_bubble) + 30;
    x = MAX(CGRectGetMinX(_card.frame) + 30, MIN(CGRectGetMaxX(_card.frame) - 30, x));
    return CGAffineTransformMake(0.1, 0, 0, 0.1, x - _card.center.x, -_card.bounds.size.height / 2 - GAP);
}

- (void)showInView:(UIView *)host bubble:(CGRect)bubble outgoing:(BOOL)outgoing snapshot:(UIImage *)snapshot snapshotFrame:(CGRect)snapshotFrame clip:(CGRect)clip {
    if (self.superview) return;
    self.frame = host.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _hostSize = host.bounds.size;
    _safe = ExteriaSafeInsets(host);
    _bubble = bubble;
    _outgoing = outgoing;
    _dim = [[UIControl alloc] initWithFrame:self.bounds];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:ExteriaThemeIsApple() ? 0.36 : 0.45];
    _dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_dim addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_dim];
    /* taken before the menu joins the host, so the picture holds the chat and nothing of the menu; it fades in with the dim */
    UIView *blur = ExteriaBlurBackdrop(host, self.bounds);
    if (blur) {
        blur.userInteractionEnabled = NO;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.12];
        [_dim insertSubview:blur atIndex:0];
    }
    if (snapshot) {
        /* only the part of the row that shows in the list stays lit, so it never reaches over the bar above or the field below */
        _litClip = [[UIScrollView alloc] initWithFrame:clip];
        ExteriaScrollViewOwnsInsets(_litClip);
        _litClip.scrollsToTop = NO;
        _litClip.showsVerticalScrollIndicator = NO;
        _litClip.clipsToBounds = YES;
        _litClip.userInteractionEnabled = NO;
        _lit = [[UIImageView alloc] initWithImage:snapshot];
        _lit.frame = CGRectOffset(snapshotFrame, -clip.origin.x, -clip.origin.y);
        _litOriginalFrame = _lit.frame;
        [_litClip addSubview:_lit];
        [self addSubview:_litClip];
    }
    [self rebuildAnimated:NO];
    [host addSubview:self];
    if (_lit && ExteriaThemeIsApple()) {
        /* without live blur on ios 5 the original row would stay visible behind the lifted copy */
        _sourceView.hidden = YES;
        CGPoint target = _lit.center;
        _lit.frame = [_litClip convertRect:_litOriginalFrame fromView:self];
        ExteriaAnimatePosition(_lit, target, EXTERIA_MOTION_APPLE_EXTRACT);
        ExteriaAnimateEnter(_lit, CGAffineTransformMakeScale(0.97, 0.97), 1, EXTERIA_MOTION_APPLE_EXTRACT);
    } else if (_lit && _litShift != 0 && !ExteriaReduceMotionEnabled()) {
        /* it starts where the message is in the list, and rises to the place the layout gave it */
        CGRect target = _lit.frame;
        _lit.frame = _litOriginalFrame;
        [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ _lit.frame = target; } completion:nil];
    }
    _shown = YES;
    _dim.alpha = 0;
    ExteriaAnimateView(_dim, CGAffineTransformIdentity, 1, ExteriaPopupCurve(YES), nil);
    if (ExteriaThemeIsApple()) {
        _card.transform = [self collapsedAppleCardTransform];
        _card.alpha = 0;
        ExteriaAnimateView(_card, CGAffineTransformIdentity, 1, EXTERIA_MOTION_APPLE_EXTRACT, nil);
    } else if (!ExteriaReduceMotionEnabled()) {
        ExteriaRevealCard(_card, [self cardOpensDownward]);
    }
    if (_pill && !ExteriaReduceMotionEnabled()) {
        _pill.alpha = 0;
        BOOL apple = ExteriaThemeIsApple();
        _pill.transform = apple ? CGAffineTransformMakeScale(0.85, 0.85) : CGAffineTransformMakeTranslation(0, 8);
        ExteriaAnimateView(_pill, CGAffineTransformIdentity, 1,
                           apple ? EXTERIA_MOTION_APPLE_EXTRACT : ExteriaPopupCurve(YES), nil);
    }
}

/* the classic card closes the way it opened, backwards: its plate shrinks back into the edge that is next to the message while it fades, and the rows go first. the plate has a
   gloss layer and a shadow, which the fade and the slip of the modern card left as a plain blink */
static void ExteriaConcealCard(UIView *card, BOOL towardTop, void (^done)(void)) {
    UIView *content = nil;
    if (card.subviews.count) {
        UIView *clip = [card.subviews objectAtIndex:0];
        if (clip.subviews.count) content = [clip.subviews objectAtIndex:0];
    }
    CFTimeInterval duration = 0.2;
    const CGFloat margin = 24;
    CGRect full = CGRectInset(card.bounds, -margin, -margin);
    CGRect end = CGRectMake(full.origin.x, towardTop ? full.origin.y : CGRectGetMaxY(full) - margin, full.size.width, margin);
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = card.bounds;
    mask.fillColor = [UIColor blackColor].CGColor;
    mask.path = [UIBezierPath bezierPathWithRect:end].CGPath;
    card.layer.mask = mask;
    CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    card.layer.opacity = 0;
    [CATransaction commit];
    [CATransaction begin];
    [CATransaction setCompletionBlock:done];
    CABasicAnimation *shrink = [CABasicAnimation animationWithKeyPath:@"path"];
    shrink.fromValue = (id)[UIBezierPath bezierPathWithRect:full].CGPath;
    shrink.toValue = (id)[UIBezierPath bezierPathWithRect:end].CGPath;
    shrink.duration = duration;
    shrink.timingFunction = ease;
    [mask addAnimation:shrink forKey:@"exteria.menu.conceal"];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = [NSNumber numberWithFloat:1];
    fade.toValue = [NSNumber numberWithFloat:0];
    fade.duration = duration;
    fade.timingFunction = ease;
    [card.layer addAnimation:fade forKey:@"exteria.menu.fade"];
    for (UIView *row in content.subviews) {
        CABasicAnimation *gone = [CABasicAnimation animationWithKeyPath:@"opacity"];
        gone.fromValue = [NSNumber numberWithFloat:1];
        gone.toValue = [NSNumber numberWithFloat:0];
        gone.duration = duration * 0.6;
        gone.fillMode = kCAFillModeForwards;
        gone.removedOnCompletion = NO;
        [row.layer addAnimation:gone forKey:@"exteria.menu.row.gone"];
    }
    [CATransaction commit];
}

- (void)leaveThen:(void (^)(void))after {
    if (_closing) return;
    _closing = YES;
    self.userInteractionEnabled = NO;
    void (^next)(void) = [after copy];
    [self retain];
    void (^finish)(void) = ^{
        [self removeFromSuperview];
        if (next) next();
        [next release];
        [self release];
    };
    /* the block outlives this call in the animation that runs it */
    finish = [[finish copy] autorelease];
    BOOL still = ExteriaReduceMotionEnabled() || !self.window || ![UIView areAnimationsEnabled];
    /* the lit copy of the message goes back to the place of the one in the list while the menu leaves */
    if (_lit && ExteriaThemeIsApple() && !still) {
        [_lit.layer removeAnimationForKey:@"exteria.enter"];
        CGPoint origin = CGPointMake(CGRectGetMidX(_litOriginalFrame), CGRectGetMidY(_litOriginalFrame));
        ExteriaAnimatePosition(_lit, [_litClip convertPoint:origin fromView:self], EXTERIA_MOTION_POPUP_APPLE_FADE);
    } else if (_lit && _litShift != 0 && !still) {
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ _lit.frame = _litOriginalFrame; } completion:nil];
    }
    ExteriaAnimateView(_dim, CGAffineTransformIdentity, 0, ExteriaPopupCurve(NO), nil);
    if (_pill) {
        ExteriaCacheForMotion(_pill);
        ExteriaAnimateView(_pill, CGAffineTransformMakeTranslation(0, 5), 0, ExteriaPopupCurve(NO), nil);
    }
    if (ExteriaMenuClassic() && !still) {
        /* the dim fades for the same time, and the menu is taken away when the card is gone */
        ExteriaConcealCard(_card, [self cardOpensDownward], finish);
        return;
    }
    ExteriaCacheForMotion(_card);
    CGAffineTransform collapse = ExteriaThemeIsApple() ? [self collapsedAppleCardTransform] :
        CGAffineTransformMakeTranslation(0, [self cardOpensDownward] ? -5 : 5);
    ExteriaAnimateView(_card, collapse, 0, ExteriaPopupCurve(NO), ^(BOOL finished) {
        (void)finished;
        finish();
    });
}

- (void)dismiss {
    [self leaveThen:^{ if (_dismissHandler) _dismissHandler(); }];
}

- (void)rowTapped:(UIButton *)button {
    NSUInteger tag = (NSUInteger)button.tag;
    if (tag == MORE_TAG) {
        _expanded = YES;
        [self rebuildAnimated:YES];
        return;
    }
    void (^handler)(NSUInteger) = [_pickHandler retain];
    [self leaveThen:^{
        if (handler) handler(tag);
        [handler release];
    }];
}

- (void)headerTapped {
    void (^handler)(void) = [_headerHandler retain];
    [self leaveThen:^{ if (handler) handler(); [handler release]; }];
}

- (void)reactorsTapped {
    void (^handler)(void) = [_reactorsHandler retain];
    [self leaveThen:^{ if (handler) handler(); [handler release]; }];
}

- (void)reactionTapped:(UIButton *)button {
    if ((NSUInteger)button.tag >= _reactions.count) return;
    ExteriaReaction *reaction = [[_reactions objectAtIndex:(NSUInteger)button.tag] retain];
    void (^handler)(ExteriaReaction *) = [_reactionHandler retain];
    [self leaveThen:^{
        if (handler) handler(reaction);
        [handler release];
        [reaction release];
    }];
}

- (void)moreReactionsTapped {
    void (^handler)(void) = [_moreReactionsHandler retain];
    [self leaveThen:^{
        if (handler) handler();
        [handler release];
    }];
}

@end
