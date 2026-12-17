#import "exteria_article_editor.h"
#import <QuartzCore/QuartzCore.h>
#import "exteria_alert.h"
#import "exteria_apple_surface.h"
#import "exteria_classic_chrome.h"
#import "exteria_platform.h"
#import "exteria_symbol.h"
#import "exteria_theme.h"
#include "exteria_rich.h"

@interface ExteriaArticleEditor () <UITextViewDelegate>
@end

@implementation ExteriaArticleEditor {
    NSString *_path;
    BOOL (^_send)(NSString *);
    UIView *_header;
    UIView *_group;
    UIScrollView *_tools;
    UILabel *_title;
    UILabel *_placeholder;
    UITextView *_body;
    UIButton *_close;
    UIButton *_undo;
    UIButton *_redo;
    UIButton *_submit;
    CGFloat _keyboard;
    BOOL _finished;
    NSRegularExpression *_styles;
    BOOL _styling;
}

- (id)initWithDraftPath:(NSString *)path send:(BOOL (^)(NSString *))send {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _path = [path copy];
        _send = [send copy];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _body.delegate = nil;
    [_styles release];
    [_path release];
    [_send release];
    [super dealloc];
}

- (UIButton *)button:(UIView *)parent symbol:(ExteriaSymbol)symbol title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    UIColor *ink = ExteriaThemeIsClassic() || symbol == ExteriaSymbolSendArrow ? [UIColor whiteColor] : ExteriaColorTitle();
    [button setImage:ExteriaSymbolImage(symbol, 21, ink) forState:UIControlStateNormal];
    button.accessibilityLabel = title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [parent addSubview:button];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    BOOL classic = ExteriaThemeIsClassic(), apple = ExteriaThemeIsApple();
    self.view.backgroundColor = classic ? ExteriaColorScreen() : ExteriaColorCard();
    _header = [[[UIView alloc] init] autorelease];
    _header.backgroundColor = apple ? [UIColor clearColor] : ExteriaColorBar();
    [self.view addSubview:_header];
    if (classic) {
        UIImageView *plate = ExteriaClassicStripBackdrop();
        plate.frame = _header.bounds;
        plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_header addSubview:plate];
    }
    _group = [[[UIView alloc] init] autorelease];
    [_header addSubview:_group];
    if (apple) ExteriaAppleSurface(_group, 21);
    _close = [self button:_group symbol:ExteriaSymbolClose title:NSLocalizedString(@"story.close", nil) action:@selector(close)];
    _undo = [self button:_group symbol:ExteriaSymbolUndo title:NSLocalizedString(@"media.undo", nil) action:@selector(undo)];
    _redo = [self button:_group symbol:ExteriaSymbolUndo title:NSLocalizedString(@"article.redo", nil) action:@selector(redo)];
    UIColor *historyInk = classic ? [UIColor whiteColor] : ExteriaColorTitle();
    [_undo setImage:ExteriaTintedAssetImage(@"article-tool-undo", 24, historyInk) forState:UIControlStateNormal];
    [_redo setImage:ExteriaTintedAssetImage(@"article-tool-redo", 24, historyInk) forState:UIControlStateNormal];
    _title = [[[UILabel alloc] init] autorelease];
    _title.backgroundColor = [UIColor clearColor];
    _title.font = ExteriaFontSemibold(17);
    _title.textColor = classic ? [UIColor whiteColor] : ExteriaColorTitle();
    _title.textAlignment = ExteriaTextAlignmentCenter;
    _title.text = NSLocalizedString(@"article.title", nil);
    [_header addSubview:_title];
    _submit = [self button:_header symbol:ExteriaSymbolSendArrow title:NSLocalizedString(@"article.send", nil) action:@selector(send)];
    _submit.backgroundColor = ExteriaColorAccent();
    _submit.layer.cornerRadius = classic ? 9 : 20;

    _body = [[[UITextView alloc] initWithFrame:CGRectZero] autorelease];
    _body.backgroundColor = [UIColor clearColor];
    _body.font = ExteriaFontRegular(18);
    _body.textColor = ExteriaColorTitle();
    _body.keyboardAppearance = ExteriaThemeIsDark() ? UIKeyboardAppearanceAlert : UIKeyboardAppearanceDefault;
    _body.delegate = self;
    ExteriaScrollViewOwnsInsets(_body);
    [self.view addSubview:_body];
    _placeholder = [[[UILabel alloc] init] autorelease];
    _placeholder.backgroundColor = [UIColor clearColor];
    _placeholder.font = _body.font;
    _placeholder.textColor = ExteriaColorSecondary();
    _placeholder.text = NSLocalizedString(@"article.body", nil);
    [_body addSubview:_placeholder];

    _tools = [[[UIScrollView alloc] init] autorelease];
    _tools.backgroundColor = ExteriaColorBar();
    _tools.showsHorizontalScrollIndicator = NO;
    _tools.delaysContentTouches = NO;
    _tools.accessibilityLabel = NSLocalizedString(@"article.format", nil);
    ExteriaScrollViewOwnsInsets(_tools);
    [self.view addSubview:_tools];
    static NSString *const tools[] = {@"h1", @"h2", @"bold", @"italic", @"strike", @"quote", @"list", @"number", @"code", @"link", @"divider"};
    NSUInteger count = sizeof(tools) / sizeof(tools[0]);
    for (NSUInteger i = 0; i < count; ++i) {
        UIButton *key = [UIButton buttonWithType:UIButtonTypeCustom];
        key.tag = i;
        key.frame = CGRectMake(i * 42, 0, 42, 44);
        NSString *asset = [@"article-tool-" stringByAppendingString:tools[i]];
        key.accessibilityLabel = NSLocalizedString([@"article." stringByAppendingString:tools[i]], nil);
        [key setImage:ExteriaTintedAssetImage(asset, 24, ExteriaColorTitle()) forState:UIControlStateNormal];
        [key setImage:ExteriaTintedAssetImage(asset, 24, ExteriaColorAccent()) forState:UIControlStateHighlighted];
        [key addTarget:self action:@selector(format:) forControlEvents:UIControlEventTouchUpInside];
        [_tools addSubview:key];
    }
    _tools.contentSize = CGSizeMake(count * 42, 44);
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [center addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillHideNotification object:nil];
    [center addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    if ([[NSFileManager defaultManager] fileExistsAtPath:_path]) {
        NSError *error = nil;
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:_path error:&error];
        NSString *text = attrs && attrs.fileSize <= EXTERIA_RICH_TEXT_MAX ?
            [NSString stringWithContentsOfFile:_path encoding:NSUTF8StringEncoding error:&error] : nil;
        if (text) _body.text = text;
        else {
            _body.editable = NO;
            ExteriaShowNotice(nil, error.localizedDescription ?: NSLocalizedString(@"article.limit", nil));
        }
    }
    /* text storage arrived in ios 7, older editors keep the same editable Markdown */
    if ([_body respondsToSelector:@selector(textStorage)]) {
        NSError *error = nil;
        _styles = [[NSRegularExpression alloc] initWithPattern:
            @"^(#{1,2}|>) [^\\n]*|\\*\\*[^*\\n]+\\*\\*|\\*[^*\\n]+\\*|~~[^~\\n]+~~|`[^`\\n]+`|\\[[^\\]\\n]*\\]\\([^\\)\\n]+\\)"
            options:NSRegularExpressionAnchorsMatchLines error:&error];
        if (!_styles) NSLog(@"exteria: article formatting unavailable: %@", error);
    }
    [self styleRange:NSMakeRange(0, _body.text.length)];
    [self updateControls];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_body.editable) [_body becomeFirstResponder];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    UIEdgeInsets insets = ExteriaLayoutInsets(self);
    CGRect column = ExteriaContentColumn(size, insets, EXTERIA_COLUMN_PAGE);
    CGFloat x = column.origin.x, width = column.size.width;
    CGFloat top = insets.top + (ExteriaThemeIsApple() ? 8 : 3);
    _header.frame = CGRectMake(0, 0, size.width, top + 46);
    _group.frame = CGRectMake(x + 8, top, 120, 42);
    _close.frame = CGRectMake(0, 0, 40, 42);
    _undo.frame = CGRectMake(40, 0, 40, 42);
    _redo.frame = CGRectMake(80, 0, 40, 42);
    _submit.frame = CGRectMake(x + width - 49, top + 1, 40, 40);
    CGFloat left = MAX(CGRectGetMaxX(_group.frame) + 4, x + width / 2 - 46);
    _title.frame = CGRectMake(left, top, MAX(0, MIN(92, _submit.frame.origin.x - 4 - left)), 42);
    CGFloat bottom = size.height - MAX(insets.bottom, _keyboard);
    CGFloat span = MIN(width - 16, _tools.contentSize.width);
    _tools.frame = CGRectMake(floor(x + (width - span) / 2), bottom - 50, span, 44);
    _tools.layer.cornerRadius = ExteriaThemeIsClassic() ? 7 : 22;
    CGFloat y = CGRectGetMaxY(_header.frame) + 4;
    _body.frame = CGRectMake(x + 12, y, width - 24, MAX(0, bottom - 54 - y));
    _placeholder.frame = CGRectMake(6, 7, width - 40, 23);
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation {
    return ExteriaAllowsOrientation(orientation);
}

- (void)keyboard:(NSNotification *)note {
    if (!self.view.window) return;
    CGRect screen = [[note.userInfo objectForKey:UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect local = [self.view convertRect:[self.view.window convertRect:screen fromWindow:nil] fromView:nil];
    _keyboard = [note.name isEqualToString:UIKeyboardWillHideNotification] ? 0 : MAX(0, self.view.bounds.size.height - local.origin.y);
    [self.view setNeedsLayout];
}

- (void)updateControls {
    _placeholder.hidden = _body.text.length > 0;
    _submit.enabled = [_body.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length > 0;
    _submit.alpha = _submit.enabled ? 1 : 0.35;
    _undo.enabled = _body.undoManager.canUndo;
    _redo.enabled = _body.undoManager.canRedo;
    _undo.alpha = _undo.enabled ? 1 : 0.35;
    _redo.alpha = _redo.enabled ? 1 : 0.35;
}

- (void)styleRange:(NSRange)range {
    if (!_styles || _styling || _body.markedTextRange) return;
    NSMutableAttributedString *storage = [_body performSelector:@selector(textStorage)];
    NSString *text = storage.string;
    if (!text.length || range.location > text.length || range.length > text.length - range.location) return;
    NSRange lines = [text paragraphRangeForRange:range];
    _styling = YES;
    [storage beginEditing];
    [storage setAttributes:[NSDictionary dictionaryWithObjectsAndKeys:ExteriaFontRegular(18), @"NSFont", ExteriaColorTitle(), @"NSColor", nil] range:lines];
    [_styles enumerateMatchesInString:text options:0 range:lines usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
        if (!result) return;
        NSRange run = result.range;
        NSString *token = [text substringWithRange:NSMakeRange(run.location, MIN(2, run.length))];
        if ([token hasPrefix:@"#"]) [storage addAttribute:@"NSFont" value:ExteriaFontBold([token isEqualToString:@"##"] ? 22 : 26) range:run];
        else if ([token isEqualToString:@"**"]) [storage addAttribute:@"NSFont" value:ExteriaFontBold(18) range:run];
        else if ([token hasPrefix:@"*"]) [storage addAttribute:@"NSObliqueness" value:@0.2 range:run];
        else if ([token isEqualToString:@"~~"]) [storage addAttribute:@"NSStrikethrough" value:@1 range:run];
        else if ([token hasPrefix:@"`"]) [storage addAttribute:@"NSFont" value:[UIFont fontWithName:@"Courier" size:17] range:run];
        else [storage addAttribute:@"NSColor" value:ExteriaColorAccent() range:run];
    }];
    [storage endEditing];
    _styling = NO;
}

- (void)textViewDidChange:(UITextView *)textView {
    [self styleRange:textView.selectedRange];
    [self updateControls];
}

- (void)undo {
    [_body.undoManager undo];
    [self updateControls];
}

- (void)redo {
    [_body.undoManager redo];
    [self updateControls];
}

- (BOOL)textView:(UITextView *)view shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    if (range.location > view.text.length || range.length > view.text.length - range.location) return NO;
    if (text.length <= EXTERIA_RICH_TEXT_MAX && [view.text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] -
        [[view.text substringWithRange:range] lengthOfBytesUsingEncoding:NSUTF8StringEncoding] +
        [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= EXTERIA_RICH_TEXT_MAX) return YES;
    ExteriaShowNotice(nil, NSLocalizedString(@"article.limit", nil));
    return NO;
}

- (void)wrap:(NSRange)range prefix:(NSString *)prefix suffix:(NSString *)suffix {
    if (range.location > _body.text.length || range.length > _body.text.length - range.location) return;
    NSString *selection = [_body.text substringWithRange:range];
    NSString *change = [NSString stringWithFormat:@"%@%@%@", prefix, selection, suffix];
    if (![self textView:_body shouldChangeTextInRange:range replacementText:change]) return;
    [_body becomeFirstResponder];
    _body.selectedRange = range;
    [_body insertText:change];
    [self styleRange:NSMakeRange(range.location, change.length)];
    _body.selectedRange = NSMakeRange(range.location + prefix.length, range.length);
    [_body scrollRangeToVisible:_body.selectedRange];
    [self updateControls];
}

- (void)format:(UIButton *)key {
    if (!_body.editable) return;
    NSRange range = _body.selectedRange;
    if (range.location == NSNotFound) range = NSMakeRange(_body.text.length, 0);
    if (key.tag == 9) {
        ExteriaPromptText(NSLocalizedString(@"article.link", nil), nil, @"", @"https://", ^(NSString *text) {
            NSURL *url = [NSURL URLWithString:text];
            NSString *scheme = url.scheme.lowercaseString;
            if (!url.host.length || (![scheme isEqualToString:@"https"] && ![scheme isEqualToString:@"http"])) {
                ExteriaShowNotice(nil, NSLocalizedString(@"article.badlink", nil));
                return;
            }
            NSString *address = [text stringByReplacingOccurrencesOfString:@")" withString:@"%29"];
            [self wrap:range prefix:@"[" suffix:[NSString stringWithFormat:@"](%@)", address]];
        });
        return;
    }
    NSArray *markers = [NSArray arrayWithObjects:@"# ", @"## ", @"**", @"*", @"~~", @"> ", @"- ", @"1. ", @"`", @"", @"---\n", nil];
    NSString *marker = [markers objectAtIndex:key.tag];
    BOOL inlineStyle = (key.tag >= 2 && key.tag <= 4) || key.tag == 8;
    if (!inlineStyle && key.tag != 10) {
        NSRange line = [_body.text paragraphRangeForRange:range];
        NSUInteger length = _body.text.length;
        [self wrap:NSMakeRange(line.location, 0) prefix:marker suffix:@""];
        if (_body.text.length == length + marker.length)
            _body.selectedRange = NSMakeRange(range.location + marker.length, range.length);
        return;
    } else if (key.tag == 10 && range.location && [_body.text characterAtIndex:range.location - 1] != '\n') {
        marker = [@"\n" stringByAppendingString:marker];
    }
    [self wrap:range prefix:marker suffix:inlineStyle ? marker : @""];
}

- (BOOL)store:(NSString *)text {
    NSError *error = nil;
    if (text.length) {
        if ([text writeToFile:_path atomically:YES encoding:NSUTF8StringEncoding error:&error]) return YES;
    } else if (![[NSFileManager defaultManager] fileExistsAtPath:_path] ||
               [[NSFileManager defaultManager] removeItemAtPath:_path error:&error]) return YES;
    NSLog(@"exteria: article draft: %@", error);
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) ExteriaShowNotice(nil, error.localizedDescription);
    return NO;
}

- (void)background:(NSNotification *)note {
    if (!_finished && _body.editable) [self store:_body.text];
}

- (void)finish {
    _finished = YES;
    [_body resignFirstResponder];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)close {
    if (!_body.editable || (!_body.text.length && [self store:nil])) {
        [self finish];
        return;
    }
    NSArray *actions = [NSArray arrayWithObjects:NSLocalizedString(@"picker.cancel", nil), NSLocalizedString(@"article.save", nil),
                        NSLocalizedString(@"article.discard", nil), nil];
    ExteriaShowAlert(NSLocalizedString(@"article.ask", nil), nil, actions, 0, NO, ^(NSInteger index, NSString *unused) {
        if (index > 0 && [self store:index == 1 ? _body.text : nil]) [self finish];
    });
}

- (void)send {
    if (_finished || !_submit.enabled || !_send(_body.text)) return;
    [self store:nil];
    [self finish];
}
@end
