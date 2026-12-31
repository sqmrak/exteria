#import "exteria_rich_document.h"
#import "exteria_bot_markup.h"
#include "exteria_tl_ids.h"

#import "exteria_message.h"

static NSString *ExteriaPageString(const exteria_tl_value *web, const char *key, size_t limit) {
    const uint8_t *bytes;
    size_t length;
    if (exteria_tl_get_bytes(web, key, &bytes, &length) != EXTERIA_OK || !length || length > limit || memchr(bytes, 0, length)) return nil;
    return [[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] autorelease];
}

@implementation ExteriaWebPage
@synthesize url = _url, site = _site, title = _title, summary = _summary, photo = _photo;

+ (ExteriaWebPage *)pageOfMessage:(const exteria_tl_value *)message {
    const exteria_tl_value *web = exteria_web_page(message);
    if (!web) return nil;
    NSString *url = ExteriaPageString(web, "url", 4096);
    NSURL *target = url.length ? [NSURL URLWithString:url] : nil;
    NSString *scheme = [target.scheme lowercaseString];
    if (!target.host.length || (![scheme isEqualToString:@"https"] && ![scheme isEqualToString:@"http"])) return nil;
    ExteriaWebPage *page = [[[ExteriaWebPage alloc] init] autorelease];
    page->_url = [url copy];
    page->_site = [ExteriaPageString(web, "site_name", 512) copy];
    page->_title = [ExteriaPageString(web, "title", 2048) copy];
    page->_summary = [ExteriaPageString(web, "description", 8192) copy];
    const exteria_tl_value *photo = exteria_tl_get(web, "photo");
    if (photo) {
        exteria_media_info info;
        exteria_photo_read(photo, 800, &info);
        ExteriaMedia *image = [ExteriaMedia mediaWithInfo:&info];
        if (image.width > 0 && image.height > 0 && image.file) page->_photo = [image retain];
    }
    return page.site || page.title || page.summary || page.photo ? page : nil;
}

- (void)dealloc {
    [_url release];
    [_site release];
    [_title release];
    [_summary release];
    [_photo release];
    [super dealloc];
}
@end

@implementation ExteriaRichBlock

@synthesize kind = _kind;
@synthesize level = _level;
@synthesize buttons = _buttons;
@synthesize indent = _indent;
@synthesize quote = _quote;
@synthesize flags = _flags;
@synthesize row = _row;
@synthesize column = _column;
@synthesize colspan = _colspan;
@synthesize rowspan = _rowspan;
@synthesize label = _label;
@synthesize text = _text;
@synthesize entities = _entities;
@synthesize media = _media;

- (id)initWithBlock:(const exteria_rich_block *)block doc:(const exteria_rich_doc *)doc {
    self = [super init];
    if (!self) return nil;
    _kind = (exteria_rich_kind)block->kind;
    if (block->button_row) _buttons = [[ExteriaMarkup markupWithRow:block->button_row - 1 inMarkup:&doc->buttons] retain];
    _level = block->level;
    _indent = block->indent;
    _quote = block->quote;
    _flags = block->flags;
    _row = block->row;
    _column = block->column;
    _colspan = block->colspan;
    _rowspan = block->rowspan;
    _label = [[NSString alloc] initWithUTF8String:block->label];
    /* the core wrote valid UTF-8, so the string has the UTF-16 units the entity offsets count */
    _text = [[NSString alloc] initWithBytes:doc->text + block->text_offset length:block->text_length encoding:NSUTF8StringEncoding];
    if (!_text || !_label) {
        [self release];
        return nil;
    }
    _entities = [ExteriaTextEntities(_text, doc->entities + block->entity_start, block->entity_count, doc->urls) retain];
    if (_kind == EXTERIA_RICH_MEDIA && block->media < doc->media_count) _media = [[ExteriaMedia mediaWithInfo:&doc->media[block->media]] retain];
    return self;
}

- (void)dealloc {
    [_buttons release];
    [_label release];
    [_text release];
    [_entities release];
    [_media release];
    [super dealloc];
}

@end

@implementation ExteriaRichDocument

@synthesize hasButtons = _hasButtons;
@synthesize blocks = _blocks;
@synthesize rtl = _rtl;
@synthesize truncated = _truncated, partial = _partial, pageURL = _pageURL;

+ (ExteriaRichDocument *)documentOfMessage:(const exteria_tl_value *)message {
    const exteria_tl_value *content = exteria_rich_content(message);
    if (!content) return nil;
    /* a few hundred kilobytes at most, so it lives on the heap and only while it is read */
    exteria_rich_doc *doc = calloc(1, sizeof(*doc));
    if (!doc) return nil;
    exteria_status status = exteria_rich_read(message, doc);
    if (status != EXTERIA_OK) {
        if (status != EXTERIA_E_NOTFOUND) NSLog(@"exteria: article not shown: %s", exteria_status_name(status));
        free(doc);
        return nil;
    }
    NSMutableArray *blocks = [NSMutableArray arrayWithCapacity:doc->block_count];
    for (uint16_t i = 0; i < doc->block_count; ++i) {
        ExteriaRichBlock *block = [[ExteriaRichBlock alloc] initWithBlock:&doc->blocks[i] doc:doc];
        if (block) [blocks addObject:block];
        [block release];
    }
    ExteriaRichDocument *document = nil;
    if (blocks.count) {
        document = [[[ExteriaRichDocument alloc] init] autorelease];
        document->_hasButtons = doc->buttons.row_count > 0;
        document->_blocks = [blocks copy];
        document->_partial = exteria_tl_has(content, "part");
        if (exteria_tl_is(content, EXTERIA_TL_ID_page)) {
            const uint8_t *url;
            size_t length;
            if (exteria_tl_get_bytes(content, "url", &url, &length) == EXTERIA_OK && length && length <= 4096 && !memchr(url, 0, length))
                document->_pageURL = [[NSString alloc] initWithBytes:url length:length encoding:NSUTF8StringEncoding];
            if (!document->_pageURL) return nil;
        }
        document->_rtl = doc->rtl != 0;
        document->_truncated = doc->truncated != 0;
        if (doc->truncated) NSLog(@"exteria: article cut at %u blocks, %u bytes of text", (unsigned)doc->block_count, (unsigned)doc->text_length);
    }
    free(doc);
    return document;
}

- (void)dealloc {
    [_blocks release];
    [_pageURL release];
    [super dealloc];
}

@end
