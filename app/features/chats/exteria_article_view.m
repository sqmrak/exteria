#import "exteria_article_view.h"
#import <QuartzCore/QuartzCore.h>

#import "exteria_apple_surface.h"
#import "exteria_chat_settings.h"
#import "exteria_map_view.h"
#import "exteria_media_cache.h"
#import "exteria_message.h"
#import "exteria_platform.h"
#import "exteria_rich_document.h"
#import "exteria_rich_layout.h"
#import "exteria_text_layout.h"
#import "exteria_theme.h"
#import "exteria_weak_reference.h"

/* a single backing store as tall as an article can exhaust an armv7 process */
@interface ExteriaArticleCanvas : UIView
@property (nonatomic, retain) ExteriaRichLayout *layout;
@property (nonatomic, retain) NSMutableDictionary *images;
@end

@implementation ExteriaArticleCanvas
@synthesize layout = _layout, images = _images;
- (void)drawRect:(CGRect)rect {
    [_layout drawAtPoint:CGPointMake(0, -self.frame.origin.y) images:_images];
}
- (void)dealloc {
    [_layout release];
    [_images release];
    [super dealloc];
}
@end

@interface ExteriaArticleView () <UIScrollViewDelegate>
@end

@implementation ExteriaArticleView {
    ExteriaRichDocument *_document;
    ExteriaMediaCache *_cache;
    ExteriaWeakReference *_weak;
    UIScrollView *_scroll;
    ExteriaArticleCanvas *_canvas;
    NSMutableIndexSet *_toggled;
    NSMutableIndexSet *_requested;
    NSMutableDictionary *_widgets;
    UIView *_bar;
    UIView *_progress;
    UILabel *_title;
    UILabel *_notice;
    UIButton *_close;
    UIButton *_size;
    CGFloat _width;
    CGFloat _fontSize;
    BOOL _revealed;
    NSUInteger _generation;
}
@synthesize closeHandler = _closeHandler, openLink = _openLink, openMedia = _openMedia, insets = _insets;

- (id)initWithDocument:(ExteriaRichDocument *)document cache:(ExteriaMediaCache *)cache {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _weak = [[ExteriaWeakReference referenceTo:self] retain];
    _document = [document retain];
    _cache = [cache retain];
    _toggled = [[NSMutableIndexSet alloc] init];
    _requested = [[NSMutableIndexSet alloc] init];
    _widgets = [[NSMutableDictionary alloc] init];
    _fontSize = MIN(24, MAX(16, ExteriaChatTextSize() + 1));
    self.accessibilityViewIsModal = YES;
    self.backgroundColor = ExteriaThemeIsClassic() ? ExteriaColorScreen() : ExteriaColorCard();
    _scroll = [[[UIScrollView alloc] init] autorelease];
    _scroll.delegate = self;
    _scroll.alwaysBounceVertical = YES;
    [self addSubview:_scroll];
    _canvas = [[[ExteriaArticleCanvas alloc] init] autorelease];
    _canvas.backgroundColor = self.backgroundColor;
    _canvas.images = [NSMutableDictionary dictionary];
    [_scroll addSubview:_canvas];
    [_scroll addGestureRecognizer:[[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)] autorelease]];
    _notice = [[[UILabel alloc] init] autorelease];
    _notice.text = NSLocalizedString(@"article.partial", nil);
    _notice.font = ExteriaFontRegular(14);
    _notice.textColor = ExteriaColorSecondary();
    _notice.backgroundColor = [UIColor clearColor];
    _notice.numberOfLines = 0;
    [_scroll addSubview:_notice];
    _bar = [[[UIView alloc] init] autorelease];
    _bar.backgroundColor = ExteriaColorBar();
    [self addSubview:_bar];
    _title = [[[UILabel alloc] init] autorelease];
    _title.backgroundColor = [UIColor clearColor];
    _title.font = ExteriaFontSemibold(17);
    _title.textColor = ExteriaColorTitle();
    _title.textAlignment = ExteriaTextAlignmentCenter;
    _title.text = document.pageURL ? [[NSURL URLWithString:document.pageURL] host] : NSLocalizedString(@"article.title", nil);
    [_bar addSubview:_title];
    _close = [UIButton buttonWithType:UIButtonTypeCustom];
    _size = [UIButton buttonWithType:UIButtonTypeCustom];
    [_close setTitle:NSLocalizedString(@"story.close", nil) forState:UIControlStateNormal];
    [_size setTitle:@"Aa" forState:UIControlStateNormal];
    [_close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [_size addTarget:self action:@selector(changeSize) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *button in [NSArray arrayWithObjects:_size, _close, nil]) {
        [button setTitleColor:ExteriaColorAccent() forState:UIControlStateNormal];
        button.titleLabel.font = ExteriaFontSemibold(15);
        button.titleLabel.adjustsFontSizeToFitWidth = YES;
        [_bar addSubview:button];
        if (ExteriaThemeIsApple()) ExteriaAppleSurface(button, 19);
    }
    _progress = [[[UIView alloc] init] autorelease];
    _progress.backgroundColor = ExteriaColorAccent();
    [self addSubview:_progress];
    return self;
}

- (void)dealloc {
    [_weak clear];
    [_weak release];
    _scroll.delegate = nil;
    [_closeHandler release];
    [_openLink release];
    [_openMedia release];
    [_cache release];
    [_document release];
    [_toggled release];
    [_requested release];
    [_widgets release];
    [super dealloc];
}

- (void)replaceDocument:(ExteriaRichDocument *)document {
    if (!document || _document == document) return;
    [_document release];
    _document = [document retain];
    [_toggled removeAllIndexes];
    _width = 0;
    [self setNeedsLayout];
}

- (void)close {
    [self retain];
    if (_closeHandler) _closeHandler();
    [self removeFromSuperview];
    [self release];
}

- (void)changeSize {
    _fontSize = _fontSize >= 23 ? 15 : _fontSize + 2;
    _width = 0;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect body = UIEdgeInsetsInsetRect(self.bounds, _insets);
    CGFloat barHeight = ExteriaThemeIsApple() ? 52 : 44;
    _bar.frame = CGRectMake(body.origin.x, body.origin.y, body.size.width, barHeight);
    _close.frame = CGRectMake(8, (barHeight - 38) / 2, 84, 38);
    _size.frame = CGRectMake(body.size.width - 60, (barHeight - 38) / 2, 52, 38);
    _title.frame = CGRectMake(94, 0, MAX(0, body.size.width - 188), barHeight);
    CGFloat width = MIN(656, body.size.width - (ExteriaThemeIsClassic() ? 28 : 40));
    if (width <= 0) return;
    CGFloat height = MAX(0, body.size.height - barHeight);
    CGFloat oldHeight = _scroll.contentSize.height;
    CGFloat offset = _scroll.contentOffset.y;
    _scroll.frame = CGRectMake(floor(CGRectGetMidX(body) - width / 2), CGRectGetMaxY(_bar.frame), width, height);
    if (_width != width) {
        ++_generation;
        _width = width;
        for (UIView *view in _widgets.allValues) [view removeFromSuperview];
        [_widgets removeAllObjects];
        [_requested removeAllIndexes];
        [_canvas.images removeAllObjects];
        _canvas.layout = [ExteriaRichLayout layoutForDocument:_document width:width textSize:_fontSize color:ExteriaColorTitle()
            secondary:ExteriaColorSecondary() linkColor:ExteriaColorAccent() revealed:_revealed toggled:_toggled];
        _notice.hidden = !_document.truncated && !_document.partial;
        _notice.frame = CGRectMake(0, _canvas.layout.size.height + 8, width, 54);
        CGFloat length = _canvas.layout.size.height + (_notice.hidden ? 24 : 70);
        _scroll.contentSize = CGSizeMake(width, length);
        if (oldHeight > 0) _scroll.contentOffset = CGPointMake(0, MIN(MAX(0, length - height), MAX(0, offset * length / oldHeight)));
    }
    [self scrollViewDidScroll:_scroll];
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    ExteriaRichLayout *layout = _canvas.layout;
    if (!layout || !_width) return;
    CGRect visible = scroll.bounds;
    visible.origin.y = floor(visible.origin.y);
    _canvas.frame = visible;
    [_canvas setNeedsDisplay];
    CGFloat fraction = MIN(1, MAX(0, CGRectGetMaxY(visible) / MAX(1, scroll.contentSize.height)));
    _progress.frame = CGRectMake(_bar.frame.origin.x, CGRectGetMaxY(_bar.frame) - 2, fraction * _bar.bounds.size.width, 2);
    CGRect nearby = CGRectInset(visible, 0, -120);
    for (NSUInteger i = 0; i < layout.mediaCount; ++i) {
        NSUInteger slides = [layout slideCountAtIndex:i];
        CGRect box = [layout frameOfMediaAtIndex:i];
        NSNumber *key = [NSNumber numberWithUnsignedInteger:i];
        ExteriaMedia *media = [layout mediaAtIndex:i];
        if (!CGRectIntersectsRect(box, nearby)) {
            [_canvas.images removeObjectForKey:key];
            UIView *widget = [_widgets objectForKey:key];
            if (widget) {
                [widget removeFromSuperview];
                [_widgets removeObjectForKey:key];
            }
        } else if (slides > 1 || media.kind == EXTERIA_PREVIEW_LOCATION) {
            if (![_widgets objectForKey:key]) {
                UIView *widget = nil;
                if (slides > 1) widget = [layout slideshowAtIndex:i cache:_cache];
                else if (media.location.valid) {
                    ExteriaMapView *map = [[[ExteriaMapView alloc] initWithFrame:box] autorelease];
                    map.compact = YES;
                    map.userInteractionEnabled = NO;
                    [map showLocation:media.location zoom:[layout zoomOfMediaAtIndex:i]];
                    widget = map;
                }
                if (widget) {
                    widget.frame = box;
                    [scroll addSubview:widget];
                    [_widgets setObject:widget forKey:key];
                }
            }
        } else if (![_canvas.images objectForKey:key] && ![_requested containsIndex:i] && media.kind != EXTERIA_PREVIEW_FILE) {
            ExteriaRemoteFile *file = media.kind == EXTERIA_PREVIEW_PHOTO ? media.file : media.previewFile;
            if (file) {
                [_requested addIndex:i];
                NSUInteger generation = _generation;
                ExteriaWeakReference *weak = _weak;
                CGFloat side = MIN(1280, MAX(box.size.width, box.size.height) * ExteriaScreenScale());
                [_cache loadImageForFile:file maxSide:side completion:^(UIImage *image) {
                    ExteriaArticleView *reader = weak.target;
                    if (!reader || reader->_generation != generation) return;
                    if (!image) {
                        NSLog(@"exteria: article image unavailable");
                        return;
                    }
                    [reader->_requested removeIndex:i];
                    if (CGRectIntersectsRect(box, CGRectInset(reader->_scroll.bounds, 0, -120))) {
                        [reader->_canvas.images setObject:image forKey:key];
                        [reader->_canvas setNeedsDisplay];
                    }
                }];
            }
        }
        if (slides > 1) i += slides - 1;
    }
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    CGPoint point = [tap locationInView:_scroll];
    ExteriaRichLayout *layout = _canvas.layout;
    NSString *link = [layout linkAtPoint:point];
    NSUInteger media = [layout mediaIndexAtPoint:point];
    NSUInteger details = [layout detailsAtPoint:point];
    if ([link isEqualToString:ExteriaSpoilerTarget] || (!_revealed && media != NSNotFound && [layout mediaAtIndex:media].spoiler)) {
        _revealed = layout.spoilersRevealed = YES;
        [_canvas setNeedsDisplay];
    } else if (link.length && _openLink) _openLink(link);
    else if (details != NSNotFound) {
        if ([_toggled containsIndex:details]) [_toggled removeIndex:details];
        else [_toggled addIndex:details];
        _width = 0;
        [self setNeedsLayout];
    } else if (media != NSNotFound && _openMedia) _openMedia(layout, media);
}
@end
