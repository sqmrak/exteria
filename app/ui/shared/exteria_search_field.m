#import "exteria_search_field.h"
#import "exteria_centered_hint_field.h"

#import <QuartzCore/QuartzCore.h>

#import "exteria_string_drawing.h"
#import "exteria_symbol.h"
#import "exteria_apple_surface.h"
#import "exteria_theme.h"
#import "exteria_imported_theme.h"

static const CGFloat ExteriaSearchIconWidth = 38.0;

@implementation ExteriaSearchField

+ (ExteriaSearchField *)fieldWithPlaceholder:(NSString *)placeholder height:(CGFloat)height {
    ExteriaSearchField *field = [[[ExteriaSearchField alloc] init] autorelease];
    field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    BOOL apple = ExteriaThemeIsApple();
    BOOL material = ExteriaThemeIsMaterial();
    if (apple || material) field.keyboardAppearance = ExteriaThemeIsDark() ? UIKeyboardAppearanceAlert : UIKeyboardAppearanceDefault;
    if (apple) {
        ExteriaAppleSurface(field, height / 2);
    } else {
        UIColor *surface = material ? ExteriaMixedColor(ExteriaColorCard(), ExteriaColorTitle(), 0.08) : ExteriaColorField();
        field.backgroundColor = ExteriaImportedThemeColor("root.searchBar.inputFill") ?: surface;
        field.layer.cornerRadius = height / 2;
    }
    field.placeholder = placeholder;
    field.font = ExteriaFontRegular(apple ? 17 : 16);
    field.textColor = ExteriaImportedThemeColor("root.searchBar.inputText") ?: ExteriaColorTitle();
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    UIColor *ink = ExteriaImportedThemeColor("root.searchBar.inputIcon") ?: ExteriaColorMuted();
    UIImage *icon = apple ? ExteriaTintedAssetImage(@"apple-list-search", 14, ink) : ExteriaSymbolImage(ExteriaSymbolMagnifier, material ? MIN(24, height - 10) : 16, ink);
    UIImageView *glass = [[[UIImageView alloc] initWithImage:icon] autorelease];
    glass.contentMode = UIViewContentModeCenter;
    glass.frame = CGRectMake(0, 0, ExteriaSearchIconWidth, height);
    field.leftView = glass;
    field.leftViewMode = UITextFieldViewModeAlways;
    return field;
}

+ (UITextField *)listFieldWithPlaceholder:(NSString *)placeholder {
    UITextField *field;
    if (!ExteriaThemeIsClassic()) {
        field = [self fieldWithPlaceholder:placeholder height:36];
    } else {
        field = [[[ExteriaCenteredHintField alloc] init] autorelease];
        field.font = ExteriaFontRegular(16);
        field.textColor = ExteriaColorTitle();
        field.placeholder = placeholder;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
        field.keyboardAppearance = ExteriaThemeIsDark() ? UIKeyboardAppearanceAlert : UIKeyboardAppearanceDefault;
        field.backgroundColor = ExteriaColorField();
        field.layer.cornerRadius = 12;
        field.leftView = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 10)] autorelease];
        field.leftViewMode = UITextFieldViewModeAlways;
    }
    field.returnKeyType = UIReturnKeySearch;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    return field;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (ExteriaThemeIsMaterial()) self.layer.cornerRadius = self.bounds.size.height / 2;
}

- (CGFloat)iconWidth {
    return ExteriaThemeIsMaterial() ? 48 : ExteriaSearchIconWidth;
}

- (CGRect)textRectForBounds:(CGRect)bounds {
    return CGRectMake([self iconWidth], 0, MAX(0, bounds.size.width - [self iconWidth] - 30), bounds.size.height);
}

- (CGRect)editingRectForBounds:(CGRect)bounds {
    return [self textRectForBounds:bounds];
}

- (CGRect)placeholderRectForBounds:(CGRect)bounds {
    return [self textRectForBounds:bounds];
}

- (void)drawPlaceholderInRect:(CGRect)rect {
    [(ExteriaImportedThemeColor("root.searchBar.inputPlaceholderText") ?: ExteriaColorSecondary()) set];
    CGFloat height = ceil(self.font.lineHeight);
    rect.origin.y += floor((rect.size.height - height) / 2);
    rect.size.height = height;
    ExteriaDrawStringIn(self.placeholder, self.font, rect, ExteriaStringTailTruncate, ExteriaTextAlignmentLeft);
}

- (CGRect)leftViewRectForBounds:(CGRect)bounds {
    return CGRectMake(0, 0, [self iconWidth], bounds.size.height);
}

- (CGRect)clearButtonRectForBounds:(CGRect)bounds {
    return CGRectMake(bounds.size.width - 30, 0, 30, bounds.size.height);
}

@end

