#import "exteria_md3_gallery.h"

#import <QuartzCore/QuartzCore.h>
#import "exteria_platform.h"
#import "exteria_theme.h"

typedef enum { GalleryButtons, GalleryFabs, GallerySegments } GalleryExamples;

@interface ExteriaMD3Button : UIButton {
    UIColor *_fill;
    UIColor *_ink;
    CALayer *_rippleClip;
    CALayer *_ripple;
    BOOL _hovered;
}
- (id)initWithTitle:(NSString *)title fill:(UIColor *)fill ink:(UIColor *)ink radius:(CGFloat)radius;
- (void)setFill:(UIColor *)fill ink:(UIColor *)ink;
@end

@implementation ExteriaMD3Button

- (id)initWithTitle:(NSString *)title fill:(UIColor *)fill ink:(UIColor *)ink radius:(CGFloat)radius {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.layer.cornerRadius = radius;
    self.titleLabel.font = ExteriaFontMedium(14);
    [self setTitle:title forState:UIControlStateNormal];
    [self setFill:fill ink:ink];
    _rippleClip = [CALayer layer];
    _rippleClip.masksToBounds = YES;
    _rippleClip.cornerRadius = radius;
    _ripple = [CALayer layer];
    _ripple.opacity = 0;
    [_rippleClip addSublayer:_ripple];
    [self.layer insertSublayer:_rippleClip atIndex:0];

    Class hoverClass = NSClassFromString(@"UIHoverGestureRecognizer");
    if (hoverClass) {
        UIGestureRecognizer *hover = [[[hoverClass alloc] initWithTarget:self action:@selector(hoverChanged:)] autorelease];
        [self addGestureRecognizer:hover];
    }
    return self;
}

- (void)dealloc {
    [_fill release];
    [_ink release];
    [super dealloc];
}

- (void)setFill:(UIColor *)fill ink:(UIColor *)ink {
    [fill retain];
    [ink retain];
    [_fill release];
    [_ink release];
    _fill = fill;
    _ink = ink;
    [self setTitleColor:ink forState:UIControlStateNormal];
    [self updateFill];
}

- (void)updateFill {
    BOOL clear = CGColorGetAlpha(_fill.CGColor) <= 0;
    if (_hovered && self.enabled) {
        self.backgroundColor = clear ? [_ink colorWithAlphaComponent:0.08] : ExteriaMixedColor(_fill, _ink, 0.08);
    } else {
        self.backgroundColor = _fill;
    }
}

- (void)hoverChanged:(UIGestureRecognizer *)hover {
    _hovered = hover.state == UIGestureRecognizerStateBegan || hover.state == UIGestureRecognizerStateChanged;
    [self updateFill];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _rippleClip.frame = self.bounds;
    [CATransaction commit];
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (![super beginTrackingWithTouch:touch withEvent:event]) return NO;
    CGPoint point = [touch locationInView:self];
    CGFloat x = MAX(point.x, CGRectGetWidth(self.bounds) - point.x);
    CGFloat y = MAX(point.y, CGRectGetHeight(self.bounds) - point.y);
    CGFloat radius = hypot(x, y);
    [_ripple removeAllAnimations];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _ripple.bounds = CGRectMake(0, 0, 2 * radius, 2 * radius);
    _ripple.position = point;
    _ripple.cornerRadius = radius;
    _ripple.backgroundColor = _ink.CGColor;
    [CATransaction commit];

    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[@0.0, @0.12, @0.10, @0.0];
    fade.keyTimes = @[@0.0, @0.12, @0.55, @1.0];
    fade.duration = 0.45;
    [_ripple addAnimation:fade forKey:@"ripple.opacity"];
    if (!ExteriaReduceMotionEnabled()) {
        CABasicAnimation *expand = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        expand.fromValue = @0.08;
        expand.toValue = @1.0;
        expand.duration = 0.45;
        expand.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2f:0:0:1];
        [_ripple addAnimation:expand forKey:@"ripple.scale"];
    }
    return YES;
}

@end

@interface ExteriaMD3Gallery () {
    GalleryExamples _examples;
    NSArray *_buttons;
    UIView *_segmentFrame;
    CALayer *_dividers[2];
    UILabel *_feedback;
    NSUInteger _selectedSegment;
    NSUInteger _selectedListItem;
}
@end

@implementation ExteriaMD3Gallery

- (id)initWithButtons { return [self initWithExamples:GalleryButtons]; }
- (id)initWithFloatingButtons { return [self initWithExamples:GalleryFabs]; }
- (id)initWithSegmentedLists { return [self initWithExamples:GallerySegments]; }

- (id)initWithExamples:(GalleryExamples)examples {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _examples = examples;
    NSMutableArray *buttons = [NSMutableArray array];
    UIColor *primary = ExteriaColorAccent();
    UIColor *surface = ExteriaColorScreen();
    if (examples == GalleryButtons) {
        NSArray *titles = @[@"Filled", @"Filled tonal", @"Outlined", @"Elevated", @"Text"];
        UIColor *surfaceContainerLow = ExteriaMixedColor(surface, ExteriaColorTitle(), 0.04);
        UIColor *onSurfaceVariant = ExteriaMixedColor(ExteriaColorTitle(), ExteriaColorSecondary(), 0.55);
        UIColor *outlineVariant = ExteriaMixedColor(surface, ExteriaColorSecondary(), 0.65);
        NSArray *fills = @[primary, ExteriaMaterialSecondaryContainer(), [UIColor clearColor],
                           surfaceContainerLow, [UIColor clearColor]];
        NSArray *inks = @[ExteriaMaterialOnPrimary(), ExteriaMaterialOnSecondaryContainer(), onSurfaceVariant, primary, primary];
        for (NSUInteger index = 0; index < titles.count; ++index) {
            ExteriaMD3Button *button = [self addButton:[titles objectAtIndex:index] fill:[fills objectAtIndex:index]
                                                 ink:[inks objectAtIndex:index] radius:20 action:@selector(exampleTapped:)];
            if (index == 2) {
                button.layer.borderWidth = 1;
                button.layer.borderColor = outlineVariant.CGColor;
            }
            if (index == 3) [self elevate:button];
            [buttons addObject:button];
        }
    } else if (examples == GalleryFabs) {
        NSArray *labels = @[@"Small FAB", @"FAB", @"Medium FAB", @"Large FAB", @"Extended FAB"];
        const CGFloat radii[] = {12, 16, 20, 28, 16};
        for (NSUInteger index = 0; index < labels.count; ++index) {
            ExteriaMD3Button *button = [self addButton:index == 4 ? @"＋  Extended" : @"＋"
                                                 fill:ExteriaMaterialPrimaryContainer() ink:ExteriaColorTitle()
                                               radius:radii[index] action:@selector(exampleTapped:)];
            button.accessibilityLabel = [labels objectAtIndex:index];
            if (index != 4) button.titleLabel.font = ExteriaFontMedium(index == 3 ? 36 : index == 2 ? 28 : 24);
            [self elevate:button];
            [buttons addObject:button];
        }
    } else {
        _segmentFrame = [[UIView alloc] initWithFrame:CGRectZero];
        _segmentFrame.userInteractionEnabled = NO;
        _segmentFrame.layer.cornerRadius = 20;
        [self outline:_segmentFrame];
        for (NSUInteger i = 0; i < 2; ++i) {
            _dividers[i] = [CALayer layer];
            _dividers[i].backgroundColor = ExteriaColorSecondary().CGColor;
            [_segmentFrame.layer addSublayer:_dividers[i]];
        }
        [self addSubview:_segmentFrame];
        for (NSString *title in @[@"Day", @"Week", @"Month", @"Inbox", @"Mentions", @"Archived"]) {
            NSUInteger index = buttons.count;
            UIButton *button = [self addButton:title fill:surface ink:ExteriaColorTitle() radius:0 action:@selector(segmentTapped:)];
            button.tag = index;
            [buttons addObject:button];
        }
    }
    _buttons = [buttons copy];
    _feedback = [[UILabel alloc] initWithFrame:CGRectZero];
    _feedback.font = ExteriaFontRegular(13);
    _feedback.textColor = ExteriaColorSecondary();
    _feedback.backgroundColor = [UIColor clearColor];
    [self addSubview:_feedback];
    if (examples == GallerySegments) [self updateSelection];
    return self;
}

- (void)dealloc {
    [_buttons release];
    [_segmentFrame release];
    [_feedback release];
    [super dealloc];
}

- (CGFloat)galleryHeight {
    if (_examples == GalleryFabs) return 286;
    if (_examples == GallerySegments) return 254;
    return 270;
}

- (ExteriaMD3Button *)addButton:(NSString *)title fill:(UIColor *)fill ink:(UIColor *)ink
                        radius:(CGFloat)radius action:(SEL)action {
    ExteriaMD3Button *button = [[[ExteriaMD3Button alloc] initWithTitle:title fill:fill ink:ink radius:radius] autorelease];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:button];
    return button;
}

- (void)outline:(UIView *)view {
    view.layer.borderWidth = 1;
    view.layer.borderColor = ExteriaColorSecondary().CGColor;
}

- (void)elevate:(UIView *)view {
    view.layer.shadowColor = [UIColor blackColor].CGColor;
    view.layer.shadowOffset = CGSizeMake(0, 2);
    view.layer.shadowOpacity = 0.22;
    view.layer.shadowRadius = 3;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds), padding = 12;
    _feedback.frame = CGRectMake(padding, self.galleryHeight - 26, MAX(0, width - 24), 22);
    if (_examples == GalleryButtons) {
        for (NSUInteger index = 0; index < _buttons.count; ++index) {
            UIButton *button = [_buttons objectAtIndex:index];
            [button.titleLabel sizeToFit];
            CGFloat preferred = MAX(64, CGRectGetWidth(button.titleLabel.bounds) + 48);
            button.frame = CGRectMake(padding, 8 + index * 46, preferred, 40);
        }
    } else if (_examples == GalleryFabs) {
        const CGRect frames[] = {
            CGRectMake(12, 12, 40, 40), CGRectMake(68, 12, 56, 56), CGRectMake(12, 83, 80, 80),
            CGRectMake(108, 83, 96, 96), CGRectMake(12, 193, 144, 56)
        };
        for (NSUInteger index = 0; index < _buttons.count; ++index) [[_buttons objectAtIndex:index] setFrame:frames[index]];
    } else {
        CGFloat segmentWidth = MAX(0, (width - 26) / 3);
        _segmentFrame.frame = CGRectMake(padding, 12, segmentWidth * 3 + 2, 40);
        for (NSUInteger i = 0; i < 2; ++i) _dividers[i].frame = CGRectMake(segmentWidth * (i + 1) + 0.5, 0, 1, 40);
        for (NSUInteger index = 0; index < _buttons.count; ++index) {
            UIButton *button = [_buttons objectAtIndex:index];
            if (index >= 3) {
                button.frame = CGRectMake(padding, 74 + (index - 3) * 50, MAX(0, width - 24), 48);
            } else {
                button.frame = CGRectMake(padding + 1 + index * segmentWidth, 13, segmentWidth, 38);
            }
            UIRectCorner corners = UIRectCornerAllCorners;
            if (index < 3) corners = index == 0 ? UIRectCornerTopLeft | UIRectCornerBottomLeft :
                index == 2 ? UIRectCornerTopRight | UIRectCornerBottomRight : 0;
            else if (index == 3) corners = UIRectCornerTopLeft | UIRectCornerTopRight;
            else if (index == 5) corners = UIRectCornerBottomLeft | UIRectCornerBottomRight;
            CGFloat radius = index < 3 ? 19 : index == 4 ? 4 : 16;
            CAShapeLayer *mask = [CAShapeLayer layer];
            mask.path = [UIBezierPath bezierPathWithRoundedRect:button.bounds byRoundingCorners:corners
                                                   cornerRadii:CGSizeMake(radius, radius)].CGPath;
            button.layer.mask = mask;
        }
        [self bringSubviewToFront:_segmentFrame];
    }
}

- (void)exampleTapped:(UIButton *)button {
    _feedback.text = button.accessibilityLabel ?: [button titleForState:UIControlStateNormal];
}

- (void)updateSelection {
    NSArray *titles = @[@"Day", @"Week", @"Month", @"Inbox", @"Mentions", @"Archived"];
    for (NSUInteger index = 0; index < _buttons.count; ++index) {
        ExteriaMD3Button *button = [_buttons objectAtIndex:index];
        BOOL selected = index < 3 ? index == _selectedSegment : index - 3 == _selectedListItem;
        NSString *title = [titles objectAtIndex:index];
        [button setTitle:selected ? [@"✓  " stringByAppendingString:title] : title forState:UIControlStateNormal];
        button.accessibilityLabel = title;
        button.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
        UIColor *fill = selected ? ExteriaMaterialSecondaryContainer() : index < 3 ? ExteriaColorCard() : ExteriaColorField();
        [button setFill:fill ink:selected ? ExteriaMaterialOnSecondaryContainer() : ExteriaColorTitle()];
    }
}

- (void)segmentTapped:(UIButton *)button {
    NSUInteger index = (NSUInteger)button.tag;
    if (index < 3) _selectedSegment = index;
    else _selectedListItem = index - 3;
    [self updateSelection];
}

@end
