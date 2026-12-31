#import "exteria_rich_layout.h"
#import <QuartzCore/QuartzCore.h>

#import "exteria_chat_item.h"
#import "exteria_message.h"
#import "exteria_media_cache.h"
#import "exteria_platform.h"
#import "exteria_rich_document.h"
#import "exteria_bot_markup.h"
#import "exteria_symbol.h"
#import "exteria_text_layout.h"
#import "exteria_theme.h"

#define RICH_GAP 8.0
#define RICH_GAP_HEADING 12.0
#define RICH_GAP_TIGHT 4.0
#define RICH_INDENT 16.0
#define RICH_QUOTE_INDENT 12.0
#define RICH_LABEL_GAP 6.0
#define RICH_MEDIA_HEIGHT_MAX 360.0
#define RICH_MEDIA_HEIGHT_MIN 60.0
#define RICH_MEDIA_RADIUS 8.0
#define RICH_CELL_PAD 6.0
#define RICH_DIVIDER_HEIGHT 9.0
/* a spoiler picture is drawn from a copy this many pixels wide, scaled back up, so its shapes show and its content does not */
#define RICH_SPOILER_PIXELS 12.0

typedef enum {
    ExteriaRichPieceText,
    ExteriaRichPieceFill,
    ExteriaRichPieceStroke,
    ExteriaRichPieceMedia
} ExteriaRichPieceKind;

@interface ExteriaRichPiece : NSObject {
@public
    ExteriaRichPieceKind kind;
    CGRect frame;
    ExteriaTextLayout *layout;
    UIColor *color;
    NSUInteger media;
    NSUInteger slides;
    NSUInteger current;
    CGFloat radius;
}
@end

@implementation ExteriaRichPiece
- (void)dealloc {
    [layout release];
    [color release];
    [super dealloc];
}
@end

@interface ExteriaRichSlideshow : UIScrollView
- (id)initWithPiece:(ExteriaRichPiece *)piece layout:(ExteriaRichLayout *)layout cache:(ExteriaMediaCache *)cache;
@end

@implementation ExteriaRichButtonRow
- (void)dealloc {
    [markup release];
    [buttons release];
    [super dealloc];
}
@end

@implementation ExteriaRichLayout
@synthesize buttonRows = _buttonRows;

@synthesize size = _size;
@synthesize trailingLineWidth = _trailingLineWidth;
@synthesize spoilersRevealed = _spoilersRevealed;

- (ExteriaRichPiece *)addPiece:(ExteriaRichPieceKind)kind frame:(CGRect)frame {
    ExteriaRichPiece *piece = [[[ExteriaRichPiece alloc] init] autorelease];
    piece->kind = kind;
    piece->frame = frame;
    [_pieces addObject:piece];
    return piece;
}

- (ExteriaRichPiece *)addFill:(CGRect)frame color:(UIColor *)color radius:(CGFloat)radius {
    ExteriaRichPiece *piece = [self addPiece:ExteriaRichPieceFill frame:frame];
    piece->color = [color retain];
    piece->radius = radius;
    return piece;
}

- (void)addStroke:(CGRect)frame color:(UIColor *)color {
    ExteriaRichPiece *piece = [self addPiece:ExteriaRichPieceStroke frame:frame];
    piece->color = [color retain];
}

- (ExteriaTextLayout *)addText:(ExteriaTextLayout *)layout at:(CGPoint)origin {
    ExteriaRichPiece *piece = [self addPiece:ExteriaRichPieceText frame:CGRectMake(origin.x, origin.y, layout.size.width, layout.size.height)];
    piece->layout = [layout retain];
    layout.spoilersRevealed = _spoilersRevealed;
    return layout;
}

static UIFont *ExteriaRichFont(ExteriaRichBlock *block, CGFloat textSize) {
    switch (block.kind) {
    case EXTERIA_RICH_HEADING:
        switch (block.level) {
        case 1: return ExteriaFontBold(textSize + 7);
        case 2: return ExteriaFontBold(textSize + 4);
        case 3: return ExteriaFontSemibold(textSize + 2);
        default: return ExteriaFontSemibold(textSize);
        }
    case EXTERIA_RICH_SUBTITLE: return ExteriaFontMedium(textSize - 1);
    case EXTERIA_RICH_FOOTER:
    case EXTERIA_RICH_CAPTION: return ExteriaFontRegular(textSize - 3);
    case EXTERIA_RICH_PULLQUOTE: return ExteriaFontMedium(textSize + 1);
    case EXTERIA_RICH_DETAILS: return ExteriaFontSemibold(textSize);
    default: return ExteriaFontRegular(textSize);
    }
}

/* the entities of a block, with a quote over the words of a quoted block and a code block over preformatted ones, so they are drawn the way a message draws them */
static NSArray *ExteriaRichEntities(ExteriaRichBlock *block) {
    NSRange whole = NSMakeRange(0, block.text.length);
    NSMutableArray *entities = [NSMutableArray arrayWithArray:block.entities];
    if (block.kind == EXTERIA_RICH_PREFORMATTED) {
        [entities insertObject:[[[ExteriaTextEntity alloc] initWithStyle:ExteriaTextStylePre range:whole url:nil] autorelease] atIndex:0];
    } else if (block.quote > 0 || block.kind == EXTERIA_RICH_PULLQUOTE) {
        [entities insertObject:[[[ExteriaTextEntity alloc] initWithStyle:ExteriaTextStyleQuote range:whole url:nil] autorelease] atIndex:0];
    }
    if (block.kind == EXTERIA_RICH_PULLQUOTE) [entities addObject:[[[ExteriaTextEntity alloc] initWithStyle:ExteriaTextStyleItalic range:whole url:nil] autorelease]];
    return entities;
}

+ (ExteriaRichLayout *)layoutWithColor:(UIColor *)color revealed:(BOOL)revealed {
    ExteriaRichLayout *layout = [[[ExteriaRichLayout alloc] init] autorelease];
    layout->_pieces = [[NSMutableArray alloc] init];
    layout->_media = [[NSMutableArray alloc] init];
    layout->_captions = [[NSMutableArray alloc] init];
    layout->_zooms = [[NSMutableArray alloc] init];
    layout->_details = [[NSMutableArray alloc] init];
    layout->_spoilersRevealed = revealed;
    layout->_placeholder = [[color colorWithAlphaComponent:0.12f] retain];
    return layout;
}

+ (ExteriaRichLayout *)layoutForPage:(ExteriaWebPage *)page width:(CGFloat)width textSize:(CGFloat)size color:(UIColor *)color accent:(UIColor *)accent {
    if (!page || width < 40) return nil;
    ExteriaRichLayout *layout = [self layoutWithColor:color revealed:NO];
    CGFloat inner = width - 14, y = 5;
    NSString *lines[] = {page.site, page.title, page.summary};
    NSUInteger limits[] = {1, 3, 5};
    ExteriaRichPiece *background = [layout addFill:CGRectZero color:[accent colorWithAlphaComponent:0.14f] radius:5];
    ExteriaRichPiece *stripe = [layout addFill:CGRectZero color:accent radius:1];
    for (NSUInteger i = 0; i < 3; ++i) {
        if (!lines[i].length) continue;
        UIFont *font = i == 2 ? ExteriaFontRegular(size - 1) : ExteriaFontSemibold(size - 1);
        ExteriaTextLayout *text = [ExteriaTextLayout layoutForText:lines[i] entities:nil font:font color:i ? color : accent
                                                       linkColor:accent width:inner maxLines:limits[i] flush:0];
        [layout addText:text at:CGPointMake(9, y)];
        y += text.size.height + 2;
    }
    if (page.photo) {
        CGFloat height = round(MIN(RICH_MEDIA_HEIGHT_MAX, MAX(RICH_MEDIA_HEIGHT_MIN, inner * page.photo.height / page.photo.width)));
        if (y > 5) y += 3;
        ExteriaRichPiece *piece = [layout addPiece:ExteriaRichPieceMedia frame:CGRectMake(9, y, inner, height)];
        piece->slides = 1;
        piece->media = 0;
        [layout->_media addObject:page.photo];
        [layout->_captions addObject:@""];
        [layout->_zooms addObject:[NSNumber numberWithInt:0]];
        y += height + 2;
    }
    y += 3;
    background->frame = CGRectMake(0, 0, width, y);
    stripe->frame = CGRectMake(0, 0, 2, y);
    layout->_size = CGSizeMake(width, y);
    layout->_trailingLineWidth = -1;
    return layout;
}

+ (ExteriaRichLayout *)layoutForDocument:(ExteriaRichDocument *)document width:(CGFloat)width textSize:(CGFloat)textSize color:(UIColor *)color
                               secondary:(UIColor *)secondary linkColor:(UIColor *)linkColor revealed:(BOOL)revealed interactive:(BOOL)interactive toggled:(NSIndexSet *)toggled {
    if (!document.blocks.count || width < 40) return nil;
    ExteriaRichLayout *layout = [self layoutWithColor:color revealed:revealed];
    [layout layoutBlocks:document.blocks width:width textSize:textSize color:color secondary:secondary linkColor:linkColor rtl:document.rtl interactive:interactive toggled:toggled];
    return layout;
}

- (void)dealloc {
    [_buttonRows release];
    [_pieces release];
    [_media release];
    [_captions release];
    [_zooms release];
    [_details release];
    [_placeholder release];
    [super dealloc];
}

- (CGFloat)gapBefore:(ExteriaRichBlock *)block after:(ExteriaRichBlock *)previous {
    if (!previous) return 0;
    if (block.kind == EXTERIA_RICH_CAPTION) return RICH_GAP_TIGHT;
    if (block.kind == EXTERIA_RICH_HEADING) return RICH_GAP_HEADING;
    if (previous.kind == EXTERIA_RICH_HEADING) return RICH_GAP_TIGHT;
    if (block.kind == EXTERIA_RICH_LIST_ITEM && previous.kind == EXTERIA_RICH_LIST_ITEM) return RICH_GAP_TIGHT;
    if (block.indent > previous.indent && (previous.kind == EXTERIA_RICH_LIST_ITEM || previous.kind == EXTERIA_RICH_DETAILS)) return RICH_GAP_TIGHT;
    return RICH_GAP;
}

- (void)layoutBlocks:(NSArray *)blocks width:(CGFloat)width textSize:(CGFloat)textSize color:(UIColor *)color secondary:(UIColor *)secondary
           linkColor:(UIColor *)linkColor rtl:(BOOL)rtl interactive:(BOOL)interactive toggled:(NSIndexSet *)toggled {
    CGFloat y = 0, right = 0;
    ExteriaRichBlock *previous = nil;
    ExteriaRichPiece *last = nil;
    CGFloat lastFlush = 0;
    NSUInteger count = blocks.count;
    for (NSUInteger i = 0; i < count; ++i) {
        ExteriaRichBlock *block = [blocks objectAtIndex:i];
        /* a cell outside a table has no grid to stand in */
        if (block.kind == EXTERIA_RICH_CELL) continue;
        BOOL open = block.kind == EXTERIA_RICH_DETAILS && (((block.flags & EXTERIA_RICH_OPEN) != 0) != [toggled containsIndex:i]);
        BOOL textual = block.kind != EXTERIA_RICH_MEDIA && block.kind != EXTERIA_RICH_DIVIDER && block.kind != EXTERIA_RICH_TABLE;
        CGFloat x = MIN(width - 40, block.indent * RICH_INDENT + (textual ? MAX(0, block.quote - 1) : block.quote) * RICH_QUOTE_INDENT);
        CGFloat avail = width - x;
        y += [self gapBefore:block after:previous];
        previous = block;
        last = nil;
        if (interactive && block.buttons) {
            CGFloat height = 0;
            NSData *frames = [block.buttons framesForWidth:avail rowHeight:38 gap:6 height:&height];
            if (frames.length) {
                ExteriaRichButtonRow *row = [[[ExteriaRichButtonRow alloc] init] autorelease];
                row->frame = CGRectMake(x, y, avail, height);
                row->buttons = [frames retain];
                row->markup = [block.buttons retain];
                if (!_buttonRows) _buttonRows = [[NSMutableArray alloc] init];
                [_buttonRows addObject:row];
                y += height;
                right = width;
                continue;
            }
        }
        switch (block.kind) {
        case EXTERIA_RICH_DIVIDER: {
            CGFloat hair = 1.0 / ExteriaScreenScale();
            [self addFill:CGRectMake(x, y + floor(RICH_DIVIDER_HEIGHT / 2), avail, hair) color:[secondary colorWithAlphaComponent:0.35f] radius:0];
            y += RICH_DIVIDER_HEIGHT;
            right = MAX(right, width);
            break;
        }
        case EXTERIA_RICH_MEDIA: {
            ExteriaMedia *media = block.media;
            BOOL file = media.kind == EXTERIA_PREVIEW_FILE;
            if (!media || (!file && (media.width <= 0 || media.height <= 0))) break;
            CGFloat height = file ? 52 : round(MIN(RICH_MEDIA_HEIGHT_MAX, MAX(RICH_MEDIA_HEIGHT_MIN, avail * media.height / media.width)));
            ExteriaRichPiece *piece = [self addPiece:ExteriaRichPieceMedia frame:CGRectMake(x, y, avail, height)];
            piece->media = _media.count;
            piece->radius = RICH_MEDIA_RADIUS;
            if (file && avail >= 64) {
                NSString *name = media.name.length ? media.name : NSLocalizedString(@"preview.file", nil);
                ExteriaTextLayout *title = [ExteriaTextLayout layoutForText:name entities:nil font:ExteriaFontSemibold(textSize - 1)
                    color:color linkColor:color width:avail - 54 maxLines:1 flush:0];
                ExteriaTextLayout *size = [ExteriaTextLayout layoutForText:ExteriaFileSizeText(media.size) entities:nil font:ExteriaFontRegular(textSize - 3)
                    color:secondary linkColor:secondary width:avail - 54 maxLines:1 flush:0];
                CGFloat top = y + floor((height - title.size.height - size.size.height) / 2);
                [self addText:title at:CGPointMake(x + 46, top)];
                [self addText:size at:CGPointMake(x + 46, top + title.size.height)];
            }
            NSUInteger first = i;
            while (i + 1 < count) {
                ExteriaRichBlock *next = [blocks objectAtIndex:i + 1];
                if (next.kind != EXTERIA_RICH_MEDIA || !(next.flags & EXTERIA_RICH_NEXT_SLIDE) || !next.media) break;
                ++i;
            }
            piece->slides = i - first + 1;

            /* the captions that follow a picture are its words in the viewer */
            NSMutableArray *words = [NSMutableArray array];
            for (NSUInteger k = i + 1; k < count && ((ExteriaRichBlock *)[blocks objectAtIndex:k]).kind == EXTERIA_RICH_CAPTION; ++k) [words addObject:((ExteriaRichBlock *)[blocks objectAtIndex:k]).text];
            NSString *caption = [words componentsJoinedByString:@"\n"];
            for (NSUInteger k = first; k <= i; ++k) {
                [_media addObject:((ExteriaRichBlock *)[blocks objectAtIndex:k]).media];
                [_zooms addObject:[NSNumber numberWithInt:media.kind == EXTERIA_PREVIEW_LOCATION ? block.level : 0]];
                [_captions addObject:caption];
            }
            y += height;
            right = MAX(right, width);
            break;
        }
        case EXTERIA_RICH_TABLE: {
            NSUInteger end = i + 1;
            while (end < count && ((ExteriaRichBlock *)[blocks objectAtIndex:end]).kind == EXTERIA_RICH_CELL) ++end;
            y = [self layoutTable:block cells:[blocks subarrayWithRange:NSMakeRange(i + 1, end - i - 1)] x:x y:y width:avail textSize:textSize
                            color:color secondary:secondary linkColor:linkColor];
            right = MAX(right, width);
            i = end - 1;
            break;
        }
        case EXTERIA_RICH_LIST_ITEM:
        case EXTERIA_RICH_DETAILS: {
            UIFont *font = ExteriaRichFont(block, textSize);
            NSString *mark = block.kind == EXTERIA_RICH_DETAILS ? (open ? @"▾" : @"▸") : ((block.flags & EXTERIA_RICH_CHECKBOX) ? ((block.flags & EXTERIA_RICH_CHECKED) ? @"☑" : @"☐") : block.label);
            ExteriaTextLayout *label = [ExteriaTextLayout layoutForText:mark entities:nil font:font color:secondary linkColor:secondary width:MAX(1, avail / 3) maxLines:1 flush:0];
            CGFloat labelWidth = MAX(ceil(label.size.width), 10);
            CGFloat textX = x + labelWidth + RICH_LABEL_GAP;
            CGFloat height = label.size.height;
            if (block.text.length) {
                ExteriaTextLayout *text = [ExteriaTextLayout layoutForText:block.text entities:ExteriaRichEntities(block) font:font color:color linkColor:linkColor
                                                                     width:MAX(20, width - textX) maxLines:0 flush:rtl ? 1 : 0];
                [self addText:text at:CGPointMake(textX, y)];
                last = [_pieces lastObject];
                lastFlush = rtl ? 1 : 0;
                height = MAX(height, text.size.height);
                right = MAX(right, textX + text.size.width);
            }
            [self addText:label at:CGPointMake(x, y)];
            if (block.kind == EXTERIA_RICH_DETAILS) {
                [_details addObject:[NSArray arrayWithObjects:[NSValue valueWithCGRect:CGRectMake(x, y, width - x, height)], [NSNumber numberWithUnsignedInteger:i], nil]];
                /* a closed summary hides the blocks under it, which stand deeper than it */
                if (!open) {
                    while (i + 1 < count && ((ExteriaRichBlock *)[blocks objectAtIndex:i + 1]).indent > block.indent) ++i;
                }
            }
            y += height;
            break;
        }
        default: {
            if (!block.text.length) break;
            CGFloat flush = block.kind == EXTERIA_RICH_PULLQUOTE ? 0.5 : (rtl ? 1 : 0);
            BOOL quiet = block.kind == EXTERIA_RICH_SUBTITLE || block.kind == EXTERIA_RICH_FOOTER || block.kind == EXTERIA_RICH_CAPTION;
            ExteriaTextLayout *text = [ExteriaTextLayout layoutForText:block.text entities:ExteriaRichEntities(block) font:ExteriaRichFont(block, textSize)
                                                                 color:quiet ? secondary : color linkColor:linkColor width:avail maxLines:0 flush:flush];
            /* centered and right aligned words take the whole column, so the flush has room to act */
            CGFloat textX = flush > 0 ? x + floor((avail - text.size.width) * flush) : x;
            [self addText:text at:CGPointMake(textX, y)];
            last = [_pieces lastObject];
            lastFlush = flush;
            y += text.size.height;
            right = MAX(right, textX + text.size.width);
            break;
        }
        }
    }
    _size = CGSizeMake(ceil(MIN(width, right)), ceil(y));
    _trailingLineWidth = -1;
    if (last && lastFlush == 0 && last->frame.origin.x == 0 && fabs(CGRectGetMaxY(last->frame) - y) < 0.5) _trailingLineWidth = last->layout.lastLineWidth;
}

/* the grid of a table: equal columns over the width, each row as tall as its tallest cell, and a cell that spans rows as tall as those rows together */
- (CGFloat)layoutTable:(ExteriaRichBlock *)table cells:(NSArray *)cells x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width textSize:(CGFloat)textSize
                 color:(UIColor *)color secondary:(UIColor *)secondary linkColor:(UIColor *)linkColor {
    if (table.text.length) {
        ExteriaTextLayout *title = [ExteriaTextLayout layoutForText:table.text entities:table.entities font:ExteriaFontSemibold(textSize - 1) color:color
                                                          linkColor:linkColor width:width maxLines:0 flush:0];
        [self addText:title at:CGPointMake(x, y)];
        y += title.size.height + RICH_GAP_TIGHT;
    }
    NSUInteger columns = MAX(1, table.column), rows = table.row;
    if (!cells.count || !rows) return y;
    CGFloat columnWidth = floor(width / columns);
    UIFont *regular = ExteriaFontRegular(textSize - 2), *header = ExteriaFontSemibold(textSize - 2);
    CGFloat lineHeight = ceil(regular.lineHeight) + 2 * RICH_CELL_PAD;
    CGFloat *heights = calloc(rows, sizeof(CGFloat));
    if (!heights) return y;
    for (NSUInteger r = 0; r < rows; ++r) heights[r] = lineHeight;
    NSMutableArray *layouts = [NSMutableArray arrayWithCapacity:cells.count];
    for (ExteriaRichBlock *cell in cells) {
        CGFloat cellWidth = columnWidth * MIN(cell.colspan, columns - MIN(cell.column, columns - 1)) - 2 * RICH_CELL_PAD;
        CGFloat flush = (cell.flags & EXTERIA_RICH_ALIGN_RIGHT) ? 1 : ((cell.flags & EXTERIA_RICH_ALIGN_CENTER) ? 0.5 : 0);
        ExteriaTextLayout *text = cell.text.length && cell.column < columns && cell.row < rows ?
            [ExteriaTextLayout layoutForText:cell.text entities:cell.entities font:(cell.flags & EXTERIA_RICH_HEADER_CELL) ? header : regular color:color
                                   linkColor:linkColor width:MAX(10, cellWidth) maxLines:0 flush:flush] : nil;
        [layouts addObject:text ? (id)text : (id)[NSNull null]];
        if (text && cell.rowspan <= 1) heights[cell.row] = MAX(heights[cell.row], ceil(text.size.height) + 2 * RICH_CELL_PAD);
    }
    /* a tall cell that needs more than its rows give grows the last of them */
    for (NSUInteger k = 0; k < cells.count; ++k) {
        ExteriaRichBlock *cell = [cells objectAtIndex:k];
        id text = [layouts objectAtIndex:k];
        if (cell.rowspan <= 1 || text == [NSNull null]) continue;
        NSUInteger lastRow = MIN(rows, (NSUInteger)cell.row + cell.rowspan) - 1;
        CGFloat have = 0;
        for (NSUInteger r = cell.row; r <= lastRow; ++r) have += heights[r];
        CGFloat need = ceil(((ExteriaTextLayout *)text).size.height) + 2 * RICH_CELL_PAD;
        if (need > have) heights[lastRow] += need - have;
    }
    CGFloat *tops = calloc(rows + 1, sizeof(CGFloat));
    if (!tops) {
        free(heights);
        return y;
    }
    tops[0] = y;
    for (NSUInteger r = 0; r < rows; ++r) tops[r + 1] = tops[r] + heights[r];
    CGFloat tableWidth = columnWidth * columns;
    if (table.flags & EXTERIA_RICH_STRIPED) {
        for (NSUInteger r = 1; r < rows; r += 2) [self addFill:CGRectMake(x, tops[r], tableWidth, heights[r]) color:[color colorWithAlphaComponent:0.05f] radius:0];
    }
    UIColor *rule = [secondary colorWithAlphaComponent:(table.flags & EXTERIA_RICH_BORDERED) ? 0.45f : 0.25f];
    for (NSUInteger k = 0; k < cells.count; ++k) {
        ExteriaRichBlock *cell = [cells objectAtIndex:k];
        if (cell.column >= columns || cell.row >= rows) continue;
        NSUInteger lastRow = MIN(rows, (NSUInteger)cell.row + cell.rowspan) - 1;
        NSUInteger span = MIN(cell.colspan, columns - cell.column);
        CGRect box = CGRectMake(x + columnWidth * cell.column, tops[cell.row], columnWidth * span, tops[lastRow + 1] - tops[cell.row]);
        if (cell.flags & EXTERIA_RICH_HEADER_CELL) [self addFill:box color:[color colorWithAlphaComponent:0.08f] radius:0];
        if (table.flags & EXTERIA_RICH_BORDERED) [self addStroke:box color:rule];
        id text = [layouts objectAtIndex:k];
        if (text == [NSNull null]) continue;
        ExteriaTextLayout *words = text;
        CGFloat inner = box.size.width - 2 * RICH_CELL_PAD;
        CGFloat flush = (cell.flags & EXTERIA_RICH_ALIGN_RIGHT) ? 1 : ((cell.flags & EXTERIA_RICH_ALIGN_CENTER) ? 0.5 : 0);
        [self addText:words at:CGPointMake(box.origin.x + RICH_CELL_PAD + floor((inner - words.size.width) * flush), box.origin.y + RICH_CELL_PAD)];
    }
    /* a table without borders keeps its rows apart with a thin line under each */
    if (!(table.flags & EXTERIA_RICH_BORDERED)) {
        CGFloat hair = 1.0 / ExteriaScreenScale();
        for (NSUInteger r = 1; r < rows; ++r) [self addFill:CGRectMake(x, tops[r], tableWidth, hair) color:rule radius:0];
    }
    y = tops[rows];
    free(tops);
    free(heights);
    return y;
}

- (void)setSpoilersRevealed:(BOOL)revealed {
    _spoilersRevealed = revealed;
    for (ExteriaRichPiece *piece in _pieces) if (piece->kind == ExteriaRichPieceText) piece->layout.spoilersRevealed = revealed;
}

static CGRect ExteriaAspectFill(CGSize image, CGRect box) {
    if (image.width <= 0 || image.height <= 0) return box;
    CGFloat scale = MAX(box.size.width / image.width, box.size.height / image.height);
    CGSize size = CGSizeMake(image.width * scale, image.height * scale);
    return CGRectMake(box.origin.x + (box.size.width - size.width) / 2, box.origin.y + (box.size.height - size.height) / 2, size.width, size.height);
}

- (void)drawMedia:(NSUInteger)index frame:(CGRect)frame image:(UIImage *)image context:(CGContextRef)context {
    ExteriaMedia *media = [_media objectAtIndex:index];
    CGContextSaveGState(context);
    [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:RICH_MEDIA_RADIUS] addClip];
    [_placeholder setFill];
    CGContextFillRect(context, frame);
    if (media.kind == EXTERIA_PREVIEW_FILE) {
        UIImage *glyph = ExteriaSymbolImage(ExteriaSymbolArrowDown, 22, ExteriaColorAccent());
        [glyph drawAtPoint:CGPointMake(frame.origin.x + 12, CGRectGetMidY(frame) - glyph.size.height / 2)];
    } else if (image) {
        BOOL covered = media.spoiler && !_spoilersRevealed;
        if (covered) {
            /* drawn from a few pixels and smoothed back up: a blur the old devices make without a filter */
            CGFloat side = RICH_SPOILER_PIXELS;
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side * frame.size.height / frame.size.width), YES, 1);
            [image drawInRect:ExteriaAspectFill(image.size, CGRectMake(0, 0, side, side * frame.size.height / frame.size.width))];
            UIImage *small = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
            [small drawInRect:frame];
        } else {
            [image drawInRect:ExteriaAspectFill(image.size, frame)];
        }
    }
    if (media.kind == EXTERIA_PREVIEW_VIDEO || media.kind == EXTERIA_PREVIEW_GIF) {
        CGFloat side = 44;
        CGRect disc = CGRectMake(CGRectGetMidX(frame) - side / 2, CGRectGetMidY(frame) - side / 2, side, side);
        [[UIColor colorWithWhite:0 alpha:0.45f] setFill];
        CGContextFillEllipseInRect(context, disc);
        UIImage *glyph = ExteriaSymbolImage(ExteriaSymbolPlay, 22, [UIColor whiteColor]);
        [glyph drawAtPoint:CGPointMake(CGRectGetMidX(disc) - glyph.size.width / 2, CGRectGetMidY(disc) - glyph.size.height / 2)];
    }
    CGContextRestoreGState(context);
}

- (void)appendSpoilerRects:(NSMutableArray *)rects atPoint:(CGPoint)origin {
    if (_spoilersRevealed) return;
    for (ExteriaRichPiece *piece in _pieces) {
        CGRect frame = CGRectOffset(piece->frame, origin.x, origin.y);
        if (piece->kind == ExteriaRichPieceText) [piece->layout appendSpoilerRects:rects atPoint:frame.origin];
        if (piece->kind == ExteriaRichPieceMedia && piece->slides == 1 && [self mediaAtIndex:piece->media].spoiler)
            [rects addObject:[NSValue valueWithCGRect:frame]];
    }
}

- (void)drawAtPoint:(CGPoint)origin images:(NSDictionary *)images {
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context) return;
    CGRect clip = CGContextGetClipBoundingBox(context);
    for (ExteriaRichPiece *piece in _pieces) {
        CGRect frame = CGRectOffset(piece->frame, origin.x, origin.y);
        if (!CGRectIntersectsRect(frame, clip)) continue;
        switch (piece->kind) {
        case ExteriaRichPieceFill:
            [piece->color setFill];
            if (piece->radius > 0) [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:piece->radius] fill];
            else CGContextFillRect(context, frame);
            break;
        case ExteriaRichPieceStroke: {
            CGFloat hair = 1.0 / ExteriaScreenScale();
            [piece->color setStroke];
            CGContextSetLineWidth(context, hair);
            CGContextStrokeRect(context, CGRectInset(frame, hair / 2, hair / 2));
            break;
        }
        case ExteriaRichPieceMedia:
            if (piece->slides > 1) break;
            [self drawMedia:piece->media frame:frame image:[images objectForKey:[NSNumber numberWithUnsignedInteger:piece->media]] context:context];
            break;
        case ExteriaRichPieceText:
            [piece->layout drawAtPoint:frame.origin];
            break;
        }
    }
}

- (NSString *)linkAtPoint:(CGPoint)point {
    for (ExteriaRichPiece *piece in _pieces) {
        if (piece->kind != ExteriaRichPieceText || !CGRectContainsPoint(piece->frame, point)) continue;
        NSString *url = [piece->layout linkAtPoint:CGPointMake(point.x - piece->frame.origin.x, point.y - piece->frame.origin.y)];
        if (url) return url;
    }
    return nil;
}

- (NSUInteger)mediaCount {
    return _media.count;
}

- (ExteriaMedia *)mediaAtIndex:(NSUInteger)index {
    return index < _media.count ? [_media objectAtIndex:index] : nil;
}

- (NSUInteger)slideCountAtIndex:(NSUInteger)index {
    for (ExteriaRichPiece *piece in _pieces) if (piece->kind == ExteriaRichPieceMedia && piece->media == index) return piece->slides;
    return 0;
}

- (UIScrollView *)slideshowAtIndex:(NSUInteger)index cache:(ExteriaMediaCache *)cache {
    for (ExteriaRichPiece *piece in _pieces) {
        if (piece->kind == ExteriaRichPieceMedia && piece->media == index && piece->slides > 1)
            return [[[ExteriaRichSlideshow alloc] initWithPiece:piece layout:self cache:cache] autorelease];
    }
    return nil;
}

- (CGRect)frameOfMediaAtIndex:(NSUInteger)index {
    for (ExteriaRichPiece *piece in _pieces) if (piece->kind == ExteriaRichPieceMedia && index >= piece->media && index - piece->media < piece->slides) return piece->frame;
    return CGRectZero;
}

- (NSString *)captionOfMediaAtIndex:(NSUInteger)index {
    return index < _captions.count ? [_captions objectAtIndex:index] : @"";
}

- (int)zoomOfMediaAtIndex:(NSUInteger)index {
    return index < _zooms.count ? [[_zooms objectAtIndex:index] intValue] : 0;
}

- (NSUInteger)detailsAtPoint:(CGPoint)point {
    for (NSArray *row in _details) {
        if (CGRectContainsPoint([[row objectAtIndex:0] CGRectValue], point)) return [[row objectAtIndex:1] unsignedIntegerValue];
    }
    return NSNotFound;
}

- (NSUInteger)mediaIndexAtPoint:(CGPoint)point {
    for (ExteriaRichPiece *piece in _pieces) if (piece->kind == ExteriaRichPieceMedia && CGRectContainsPoint(piece->frame, point)) return piece->media + piece->current;
    return NSNotFound;
}

@end

@interface ExteriaRichSlide : UIView
@property (nonatomic, retain) ExteriaRichLayout *article;
@property (nonatomic, retain) UIImage *image;
@end

@implementation ExteriaRichSlide

- (void)dealloc {
    [_article release];
    [_image release];
    [super dealloc];
}

- (void)drawRect:(CGRect)rect {
    [_article drawMedia:(NSUInteger)self.tag frame:self.bounds image:_image context:UIGraphicsGetCurrentContext()];
}

@end

@implementation ExteriaRichSlideshow {
    ExteriaRichPiece *_piece;
    ExteriaRichLayout *_article;
    ExteriaMediaCache *_cache;
    UILabel *_counter;
    NSMutableArray *_pages;
}

- (id)initWithPiece:(ExteriaRichPiece *)piece layout:(ExteriaRichLayout *)layout cache:(ExteriaMediaCache *)cache {
    self = [super initWithFrame:piece->frame];
    if (!self) return nil;
    _piece = piece;
    _article = [layout retain];
    _cache = [cache retain];
    _pages = [[NSMutableArray alloc] init];
    self.pagingEnabled = YES;
    self.scrollsToTop = NO;
    self.showsHorizontalScrollIndicator = NO;
    self.layer.cornerRadius = RICH_MEDIA_RADIUS;
    self.contentSize = CGSizeMake(piece->frame.size.width * piece->slides, piece->frame.size.height);
    self.contentOffset = CGPointMake(piece->current * piece->frame.size.width, 0);
    _counter = [[UILabel alloc] init];
    _counter.font = ExteriaFontSemibold(12);
    _counter.textColor = [UIColor whiteColor];
    _counter.textAlignment = ExteriaTextAlignmentCenter;
    _counter.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    _counter.layer.cornerRadius = 10;
    _counter.clipsToBounds = YES;
    [self addSubview:_counter];
    return self;
}

- (void)dealloc {
    [_pages release];
    [_counter release];
    [_article release];
    [_cache release];
    [super dealloc];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_counter || self.bounds.size.width <= 0) return;
    CGFloat width = self.bounds.size.width;
    NSInteger current = MIN((NSInteger)_piece->slides - 1, MAX(0, (NSInteger)round(self.contentOffset.x / width)));
    _piece->current = (NSUInteger)current;
    _counter.frame = CGRectMake(CGRectGetMaxX(self.bounds) - 56, 8, 48, 20);
    if (_counter.tag == current + 1) return;
    _counter.tag = current + 1;
    _counter.text = [NSString stringWithFormat:@"%ld / %lu", (long)current + 1, (unsigned long)_piece->slides];
    /* keep only the visible page and its neighbours decoded */
    NSInteger center = (NSInteger)_piece->media + current;
    for (ExteriaRichSlide *page in [[_pages copy] autorelease]) {
        if (labs(page.tag - center) <= 1) continue;
        [page removeFromSuperview];
        [_pages removeObject:page];
    }
    for (NSInteger i = MAX(0, current - 1); i <= current + 1 && i < (NSInteger)_piece->slides; ++i) {
        NSUInteger index = _piece->media + (NSUInteger)i;
        BOOL found = NO;
        for (ExteriaRichSlide *page in _pages) if ((NSUInteger)page.tag == index) found = YES;
        if (found) continue;
        ExteriaRichSlide *page = [[[ExteriaRichSlide alloc] initWithFrame:CGRectMake(i * width, 0, width, self.bounds.size.height)] autorelease];
        page.opaque = NO;
        page.tag = (NSInteger)index;
        page.article = _article;
        [_pages addObject:page];
        [self insertSubview:page belowSubview:_counter];
        ExteriaMedia *media = [_article mediaAtIndex:index];
        ExteriaRemoteFile *file = media.kind == EXTERIA_PREVIEW_PHOTO ? media.file : media.previewFile;
        if (!file) continue;
        CGFloat side = MAX(width, self.bounds.size.height) * ExteriaScreenScale();
        page.image = [_cache cachedImageForFile:file maxSide:side];
        if (!page.image) [_cache loadImageForFile:file maxSide:side completion:^(UIImage *image) {
            if (!page.superview || !image) return;
            page.image = image;
            [page setNeedsDisplay];
        }];
    }
}

@end
