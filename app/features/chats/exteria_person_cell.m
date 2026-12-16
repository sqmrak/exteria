#import <QuartzCore/QuartzCore.h>
#import "exteria_developers.h"
#import "exteria_name_badge.h"
#import "exteria_emoji_label.h"
#import "exteria_person_cell.h"

#import "exteria_avatar_view.h"
#import "exteria_mutual_icon.h"
#import "exteria_platform.h"
#import "exteria_theme.h"

#define ROW_HEIGHT (ExteriaThemeIsApple() ? 56.0 : 64.0)
#define AVATAR_SIZE (ExteriaThemeIsApple() ? 40.0 : 44.0)
#define SIDE_MARGIN (ExteriaThemeIsApple() ? 15.0 : 14.0)
#define TAG_HEIGHT 26.0
#define TAG_PADDING 12.0

@interface ExteriaPersonCell () {
    ExteriaAvatarView *_avatar;
    ExteriaEmojiLabel *_name;
    ExteriaEmojiLabel *_subtitle;
    UILabel *_trailing;
    UIImageView *_symbolView;
    UIButton *_mutualButton;
    BOOL _mutual;
    UIView *_line;
    NSUInteger _developer;
    BOOL _premium;
    long long _emojiStatus;
    UIColor *_trailingTint;
}
@end

UIColor *ExteriaMemberTagColor(BOOL owner) {
    return owner ? [UIColor colorWithRed:0.49f green:0.43f blue:0.90f alpha:1] : [UIColor colorWithRed:0.25f green:0.75f blue:0.33f alpha:1];
}

@implementation ExteriaPersonCell

@synthesize developer = _developer;
@synthesize premium = _premium;
@synthesize emojiStatus = _emojiStatus;
@synthesize mutual = _mutual;
@synthesize trailingTint = _trailingTint;

+ (CGFloat)rowHeight {
    return ROW_HEIGHT;
}

static ExteriaEmojiLabel *ExteriaPersonEmojiLabel(UIFont *font, NSInteger alignment) {
    ExteriaEmojiLabel *label = [[[ExteriaEmojiLabel alloc] init] autorelease];
    label.font = font;
    label.textAlignment = alignment;
    return label;
}

static UILabel *ExteriaPersonLabel(UIFont *font, NSInteger alignment) {
    UILabel *label = [[[UILabel alloc] init] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.font = font;
    label.textAlignment = alignment;
    return label;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.contentView.backgroundColor = [UIColor clearColor];
    UIView *selected = [[[UIView alloc] init] autorelease];
    selected.backgroundColor = ExteriaColorField();
    self.selectedBackgroundView = selected;
    _avatar = [[ExteriaAvatarView alloc] init];
    if (ExteriaThemeIsApple()) _avatar.circular = YES;
    [self.contentView addSubview:_avatar];
    _name = [ExteriaPersonEmojiLabel(ExteriaThemeIsApple() ? ExteriaFontMedium(17) : ExteriaFontSemibold(16.5), ExteriaTextAlignmentLeft) retain];
    _name.dropsUndrawable = YES;
    [self.contentView addSubview:_name];
    _subtitle = [ExteriaPersonEmojiLabel(ExteriaFontRegular(ExteriaThemeIsApple() ? 13 : 14), ExteriaTextAlignmentLeft) retain];
    [self.contentView addSubview:_subtitle];
    _trailing = [ExteriaPersonLabel(ExteriaFontRegular(13.5), ExteriaTextAlignmentRight) retain];
    _trailing.textColor = ExteriaColorSecondary();
    _trailing.layer.masksToBounds = YES;
    [self.contentView addSubview:_trailing];
    _symbolView = [[UIImageView alloc] init];
    [self.contentView addSubview:_symbolView];
    _mutualButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _mutualButton.hidden = YES;
    [_mutualButton setImage:ExteriaMutualIconImage(24, ExteriaColorSecondary()) forState:UIControlStateNormal];
    _mutualButton.accessibilityLabel = NSLocalizedString(@"contact.mutual", nil);
    [_mutualButton addTarget:self action:@selector(mutualTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:_mutualButton];
    _line = [[UIView alloc] init];
    _line.backgroundColor = ExteriaColorHairline();
    [self.contentView addSubview:_line];
    return self;
}

- (void)dealloc {
    [_trailingTint release];
    [_avatar release];
    [_name release];
    [_subtitle release];
    [_trailing release];
    [_symbolView release];
    [_mutualButton release];
    [_line release];
    [super dealloc];
}

- (void)mutualTapped {
    ExteriaShowMutualNotice();
}

- (BOOL)avatarDeleted {
    return _avatar.deleted;
}

- (void)setAvatarDeleted:(BOOL)deleted {
    _avatar.deleted = deleted;
}

- (void)configureWithName:(NSString *)name initials:(NSString *)initials seed:(NSUInteger)seed
                 subtitle:(NSString *)subtitle subtitleColor:(UIColor *)subtitleColor
                 trailing:(NSString *)trailing symbol:(ExteriaSymbol)symbol showsSymbol:(BOOL)showsSymbol
              nameColor:(UIColor *)nameColor photo:(ExteriaPhoto *)photo avatars:(ExteriaAvatarCache *)avatars {
    _avatar.seed = seed;
    _avatar.initials = initials;
    _avatar.deleted = NO;
    /* a reused cell must not keep the glyph an earlier row put in its picture */
    _avatar.showsSymbol = NO;
    [_avatar setPhoto:photo cache:avatars];
    NSArray *badges = nil;
    _name.text = ExteriaNameWithBadges(name, ExteriaBadgeDocument(_emojiStatus, _premium), _developer, &badges);
    _name.entities = badges;
    _name.dropsUndrawable = YES;
    _developer = 0;
    _premium = NO;
    _emojiStatus = 0;
    _name.textColor = nameColor ? nameColor : ExteriaColorTitle();
    _subtitle.text = subtitle;
    _subtitle.textColor = subtitleColor ? subtitleColor : ExteriaColorSecondary();
    _trailing.text = trailing;
    _trailing.textColor = _trailingTint ? _trailingTint : ExteriaColorSecondary();
    _trailing.backgroundColor = _trailingTint ? [_trailingTint colorWithAlphaComponent:0.18f] : [UIColor clearColor];
    _trailing.layer.cornerRadius = _trailingTint ? TAG_HEIGHT / 2 : 0;
    _trailing.textAlignment = _trailingTint ? ExteriaTextAlignmentCenter : ExteriaTextAlignmentRight;
    self.trailingTint = nil;
    _symbolView.hidden = !showsSymbol;
    if (showsSymbol) _symbolView.image = ExteriaSymbolImage(symbol, 22, ExteriaColorAccent());
    _mutualButton.hidden = !_mutual;
    _mutual = NO;
    self.accessibilityLabel = subtitle.length ? [NSString stringWithFormat:@"%@, %@", name, subtitle] : name;
    [self setNeedsLayout];
}

- (void)showAvatarSymbol:(ExteriaSymbol)symbol {
    _avatar.symbol = symbol;
    _avatar.showsSymbol = YES;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    CGFloat textX = ExteriaThemeIsApple() ? 65 : SIDE_MARGIN * 2 + AVATAR_SIZE - 2;
    CGFloat hairline = 1.0 / ExteriaScreenScale();
    _avatar.frame = CGRectMake(SIDE_MARGIN, (ROW_HEIGHT - AVATAR_SIZE) / 2, AVATAR_SIZE, AVATAR_SIZE);
    CGFloat right = width - SIDE_MARGIN;
    if (!_mutualButton.hidden) {
        /* the two arrows stand at the end of the row, in a square the finger can find */
        _mutualButton.frame = CGRectMake(width - 44, (ROW_HEIGHT - 44) / 2, 44, 44);
        right = width - 44;
    }
    if (!_symbolView.hidden) {
        CGSize size = _symbolView.image.size;
        _symbolView.frame = CGRectMake(right - size.width, (ROW_HEIGHT - size.height) / 2, size.width, size.height);
        right -= size.width + 8;
    }
    if (_trailing.text.length) {
        BOOL tag = _trailing.layer.cornerRadius > 0;
        CGSize size = [_trailing sizeThatFits:CGSizeMake(120, 20)];
        /* a tag is wider than its text by the padding of the pill, and no wider than a third of the row, so a long post gives way to the name */
        CGFloat shown = tag ? MIN(size.width + 2 * TAG_PADDING, width / 3) : size.width;
        CGFloat height = tag ? TAG_HEIGHT : 20;
        _trailing.frame = CGRectMake(right - shown, (ROW_HEIGHT - height) / 2, shown, height);
        right -= shown + 8;
    } else {
        _trailing.frame = CGRectZero;
    }
    CGFloat textWidth = MAX(0, right - textX);
    if (_subtitle.text.length) {
        CGFloat top = floor((ROW_HEIGHT - 42) / 2);
        _name.frame = CGRectMake(textX, top, textWidth, 22);
        _subtitle.frame = CGRectMake(textX, top + 23, textWidth, 19);
    } else {
        _name.frame = CGRectMake(textX, (ROW_HEIGHT - 22) / 2, textWidth, 22);
        _subtitle.frame = CGRectZero;
    }
    _line.frame = CGRectMake(textX, ROW_HEIGHT - hairline, width - textX, hairline);
}

@end
