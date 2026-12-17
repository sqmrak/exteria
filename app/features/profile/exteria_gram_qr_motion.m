#import "exteria_gram_qr_motion.h"
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#import "exteria_animation.h"
#import "exteria_platform.h"

/* the eight crown and pavilion facets turn about the vertical axis */
static void draw_diamond(CGContextRef context, CGRect disc, CGFloat yaw) {
    CGFloat r = disc.size.width * 0.46;
    CGContextSaveGState(context);
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillEllipseInRect(context, disc);
    CGContextTranslateCTM(context, CGRectGetMidX(disc), CGRectGetMidY(disc));
    CGContextScaleCTM(context, r, r);
    CGPoint tip = CGPointMake(0, 0.85);
    for (int i = 0; i < 8; ++i) {
        CGFloat a = yaw + i * M_PI_4, b = a + M_PI_4;
        CGFloat normal = (a + b) / 2;
        if (cos(normal) <= 0) continue;
        CGPoint left = CGPointMake(sin(a), -0.24 + 0.10 * cos(a));
        CGPoint right = CGPointMake(sin(b), -0.24 + 0.10 * cos(b));
        CGPoint topLeft = CGPointMake(left.x * 0.64, -0.76 + 0.07 * cos(a));
        CGPoint topRight = CGPointMake(right.x * 0.64, -0.76 + 0.07 * cos(b));
        CGFloat light = 0.5 + 0.5 * cos(normal * 2 + 0.9);
        CGPoint faces[][3] = {{tip, left, right}, {topLeft, left, right}, {topLeft, topRight, right}};
        CGFloat shades[] = {0.14 + 0.43 * light, 0.35 + 0.48 * light, 0.78 + 0.22 * light};
        for (int j = 0; j < 3; ++j) {
            CGFloat t = shades[j];
            CGContextSetRGBFillColor(context, t * t, 0.22 + 0.75 * t, 0.86 + 0.14 * t, 1);
            CGContextAddLines(context, faces[j], 3);
            CGContextClosePath(context);
            CGContextFillPath(context);
        }
    }
    CGContextRestoreGState(context);
}

@implementation ExteriaGramQrMotion {
    CADisplayLink *_link;
    CFTimeInterval _start;
    CTFontRef _font;
    CGGlyph _glyphs[66];
    NSUInteger _count;
    CGRect _disc;
}

- (id)initWithAddress:(NSString *)address {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.opaque = NO;
    self.backgroundColor = [UIColor clearColor];
    self.contentMode = UIViewContentModeRedraw;
    _font = CTFontCreateWithName(CFSTR("Courier"), 11, NULL);
    NSMutableString *ring = [NSMutableString string];
    NSString *upper = address.uppercaseString;
    for (NSUInteger i = 0; i < upper.length && i < 48; ++i) {
        if (i && i % 4 == 0) [ring appendString:@" "];
        unichar c = [upper characterAtIndex:i];
        [ring appendFormat:@"%C", (unichar)(c == '-' || c == '_' ? ' ' : c)];
    }
    [ring appendString:@"   ·   "];
    unichar text[66];
    _count = ring.length;
    [ring getCharacters:text range:NSMakeRange(0, _count)];
    if (!_font || !CTFontGetGlyphsForCharacters(_font, text, _glyphs, _count)) {
        NSLog(@"exteria: QR address font unavailable");
        _count = 0;
    }
    return self;
}

- (void)dealloc {
    [_link invalidate];
    if (_font) CFRelease(_font);
    [super dealloc];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [self setRunning:NO];
}

- (void)setRunning:(BOOL)running {
    [_link invalidate];
    _link = nil;
    if (running && self.window && !ExteriaReduceMotionEnabled()) {
        _start = CACurrentMediaTime();
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        ExteriaSetFrameRate(_link, 30);
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    [self setNeedsDisplay];
}

- (void)step:(CADisplayLink *)link {
    (void)link;
    [self setNeedsDisplay];
}

- (void)layoutAroundPaper:(CGRect)paper code:(CGRect)code {
    self.frame = CGRectInset(paper, -20, -20);
    _disc = CGRectOffset(code, 20, 20);
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef context = UIGraphicsGetCurrentContext();
    double elapsed = _link ? CACurrentMediaTime() - _start : 0;
    if (_link) draw_diamond(context, _disc, elapsed * (2 * M_PI / 18 * 1.70775));
    if (!_count) return;
    CGRect path = CGRectInset(self.bounds, 9, 9);
    CGFloat radius = 31;
    CGFloat w = path.size.width - 2 * radius, h = path.size.height - 2 * radius;
    CGFloat perimeter = 2 * (w + h + M_PI * radius);
    NSUInteger repeats = MAX(1, (NSInteger)round(perimeter / (_count * 6.6)));
    NSUInteger total = _count * repeats;
    CGFloat shift = fmod(elapsed * 24, perimeter);
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CGContextSetRGBFillColor(context, 0, 0.34, 0.69, 0.74);
    /* each side ends with a quarter circle, so the baseline stays tangent at every corner */
    for (NSUInteger i = 0; i < total; ++i) {
        CGFloat d = fmod((i + 0.5) * perimeter / total + perimeter - shift, perimeter);
        for (int side = 0; side < 4; ++side) {
            CGFloat length = side % 2 ? h : w;
            CGFloat span = length + M_PI_2 * radius;
            if (d >= span) {
                d -= span;
                continue;
            }
            CGFloat angle = MAX(0, d - length) / radius;
            CGFloat x = MIN(d, length) - length / 2 + radius * sin(angle);
            CGFloat y = -(side % 2 ? w : h) / 2 - radius * cos(angle);
            CGContextSaveGState(context);
            CGContextTranslateCTM(context, CGRectGetMidX(path), CGRectGetMidY(path));
            CGContextRotateCTM(context, side * M_PI_2);
            CGContextTranslateCTM(context, x, y);
            CGContextRotateCTM(context, angle);
            CGContextScaleCTM(context, 1, -1);
            CGPoint origin = CGPointMake(-3.3, -3.5);
            CTFontDrawGlyphs(_font, &_glyphs[i % _count], &origin, 1, context);
            CGContextRestoreGState(context);
            break;
        }
    }
}
@end
