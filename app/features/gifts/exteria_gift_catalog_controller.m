#import "exteria_loading_indicator.h"
#import "exteria_gift_catalog_controller.h"

#import "exteria_filter_bar.h"
#import "exteria_gift_compose_controller.h"
#include "exteria_gift_grid.h"
#import "exteria_gift_grid_view.h"
#import "exteria_gift_tiles.h"
#import "exteria_star_gift.h"
#import "exteria_theme.h"

@interface ExteriaGiftCatalogController () <ExteriaGiftGridDelegate, ExteriaFilterBarDelegate> {
    ExteriaDialog *_dialog;
    ExteriaGiftGridView *_grid;
    ExteriaActivityIndicator *_spinner;
    UILabel *_status;
    UIButton *_retry;
    UIImageView *_balance;
    NSArray *_gifts;
    NSArray *_visibleGifts;
    ExteriaFilterBar *_filters;
    exteria_gift_prices _prices;
    NSInteger _stockIndex;
    NSInteger _limitedIndex;
    NSInteger _firstPrice;
    BOOL _loading;
    void (^_sentHandler)(void);
}
@end

@implementation ExteriaGiftCatalogController

@synthesize sentHandler = _sentHandler;

- (id)initWithSession:(ExteriaSession *)session dialog:(ExteriaDialog *)dialog avatars:(ExteriaAvatarCache *)avatars media:(ExteriaMediaCache *)media {
    self = [super initWithSession:session avatars:avatars media:media];
    if (!self) return nil;
    _dialog = [dialog retain];
    self.screenTitle = NSLocalizedString(@"gifts.catalog", nil);
    return self;
}

- (void)dealloc {
    _grid.delegate = nil;
    [_dialog release];
    [_grid release];
    [_spinner release];
    [_status release];
    [_retry release];
    [_balance release];
    _filters.delegate = nil;
    [_filters release];
    [_visibleGifts release];
    [_gifts release];
    [_sentHandler release];
    [super dealloc];
}

- (void)buildBodyInView:(UIView *)root {
    _grid = [[ExteriaGiftGridView alloc] initWithMedia:self.media];
    _grid.delegate = self;
    [root addSubview:_grid];
    _balance = [[UIImageView alloc] init];
    _balance.contentMode = UIViewContentModeCenter;
    _balance.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _spinner = [[ExteriaActivityIndicator alloc] initWithActivityIndicatorStyle:ExteriaThemeIsDark() ? UIActivityIndicatorViewStyleWhite : UIActivityIndicatorViewStyleGray];
    _spinner.hidesWhenStopped = YES;
    [root addSubview:_spinner];
    _status = [[UILabel alloc] init];
    _status.backgroundColor = [UIColor clearColor];
    _status.textColor = ExteriaColorSecondary();
    _status.textAlignment = ExteriaTextAlignmentCenter;
    _status.numberOfLines = 0;
    [root addSubview:_status];
    _retry = [ExteriaButton() retain];
    [_retry setTitle:NSLocalizedString(@"list.retry", nil) forState:UIControlStateNormal];
    [_retry setTitleColor:ExteriaColorAccent() forState:UIControlStateNormal];
    [_retry addTarget:self action:@selector(load) forControlEvents:UIControlEventTouchUpInside];
    _retry.hidden = YES;
    [root addSubview:_retry];
}

- (void)layoutBody:(CGRect)body {
    if (_filters) {
        _filters.frame = CGRectMake(body.origin.x, body.origin.y, body.size.width, 44);
        body.origin.y += 44;
        body.size.height = MAX(0, body.size.height - 44);
    }
    _grid.frame = body;
    _spinner.center = CGPointMake(CGRectGetMidX(body), CGRectGetMidY(body));
    _status.frame = CGRectMake(body.origin.x + 24, CGRectGetMidY(body) - 40, body.size.width - 48, 60);
    _retry.frame = CGRectMake(CGRectGetMidX(body) - 70, CGRectGetMidY(body) + 24, 140, 40);
    _balance.frame = CGRectMake(0, 0, body.size.width, ExteriaThemeIsApple() ? 36 : 28);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self load];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadBalance];
}

- (void)loadBalance {
    [self retain];
    [self.session loadStarsBalance:^(long long stars, NSString *errorName) {
        [self autorelease];
        if (errorName) {
            NSLog(@"exteria: star balance not loaded: %@", errorName);
            return;
        }
        _balance.image = ExteriaStarsImage(NSLocalizedString(@"gifts.balance", nil), stars, ExteriaThemeIsApple() ? ExteriaFontSemibold(15) : ExteriaFontRegular(14), ExteriaColorSecondary());
        _grid.headerView = _balance;
    }];
}

- (void)buildFilters {
    NSMutableArray *titles = [NSMutableArray arrayWithObject:NSLocalizedString(@"chats.filter.all", nil)];
    NSUInteger stock = 0, limited = 0;
    for (ExteriaStarGift *gift in _gifts) {
        if (!gift.soldOut) ++stock;
        if (gift.limited) ++limited;
        exteria_gift_prices_add(&_prices, gift.stars);
    }
    _stockIndex = _limitedIndex = -1;
    if (stock && stock < _gifts.count) {
        _stockIndex = (NSInteger)titles.count;
        [titles addObject:NSLocalizedString(@"gifts.filter.stock", nil)];
    }
    if (limited && limited < _gifts.count) {
        _limitedIndex = (NSInteger)titles.count;
        [titles addObject:NSLocalizedString(@"gifts.filter.limited", nil)];
    }
    _firstPrice = (NSInteger)titles.count;
    if (_prices.count > 1) {
        for (size_t i = 0; i < _prices.count; ++i) {
            [titles addObject:[NSString stringWithFormat:@"★ %lld", _prices.values[i]]];
        }
    }
    if (titles.count == 1) return;
    _filters = [[ExteriaFilterBar alloc] initWithTitles:titles];
    _filters.delegate = self;
    [self.view addSubview:_filters];
    [self.view setNeedsLayout];
}

- (void)showFilter:(NSInteger)index {
    NSMutableArray *visible = [NSMutableArray array];
    NSMutableArray *tiles = [NSMutableArray array];
    for (ExteriaStarGift *gift in _gifts) {
        if (index > 0) {
            if (index == _stockIndex && gift.soldOut) continue;
            if (index == _limitedIndex && !gift.limited) continue;
            if (index >= _firstPrice && gift.stars != _prices.values[index - _firstPrice]) continue;
        }
        [visible addObject:gift];
        [tiles addObject:ExteriaTileForCatalogGift(gift)];
    }
    [_visibleGifts release];
    _visibleGifts = [visible copy];
    [_grid setTiles:tiles];
}

- (void)filterBar:(ExteriaFilterBar *)bar didSelectIndex:(NSInteger)index {
    if (bar != _filters || index < 0 || index >= _firstPrice + (NSInteger)_prices.count) return;
    [self showFilter:index];
    [_grid scrollToTop];
}

- (void)load {
    if (_loading || _gifts) return;
    _loading = YES;
    _retry.hidden = YES;
    _status.text = @"";
    [_spinner startAnimating];
    [self retain];
    [self.session loadGiftCatalog:^(NSArray *gifts, NSString *errorName) {
        [self autorelease];
        _loading = NO;
        [_spinner stopAnimating];
        if (!gifts) {
            _status.text = [errorName isEqualToString:@"TIMEOUT"] ? NSLocalizedString(@"error.offline", nil)
                                                                  : [NSString stringWithFormat:NSLocalizedString(@"error.unknown", nil), errorName ? errorName : @"?"];
            _retry.hidden = NO;
            return;
        }
        [_gifts release];
        _gifts = [gifts retain];
        _status.text = gifts.count ? @"" : NSLocalizedString(@"gifts.catalog.empty", nil);
        if (ExteriaThemeIsApple()) [self buildFilters];
        [self showFilter:0];
    }];
}

- (void)giftGrid:(ExteriaGiftGridView *)grid didSelectIndex:(NSUInteger)index {
    (void)grid;
    if (index >= _visibleGifts.count) return;
    ExteriaStarGift *gift = [_visibleGifts objectAtIndex:index];
    if (!gift.canBuy) {
        ExteriaGiftAlert(nil, NSLocalizedString(gift.auction ? @"gifts.auction" : @"gifts.soldout.notice", nil));
        return;
    }
    ExteriaGiftComposeController *compose = [[[ExteriaGiftComposeController alloc] initWithSession:self.session dialog:_dialog gift:gift
                                                                                           avatars:self.avatars media:self.media] autorelease];
    compose.sentHandler = ^{
        if (_sentHandler) _sentHandler();
        /* back to the screen that opened the catalog, past the form and the catalog */
        NSArray *stack = self.navigationController.viewControllers;
        NSUInteger at = [stack indexOfObject:self];
        if (at != NSNotFound && at > 0) [self.navigationController popToViewController:[stack objectAtIndex:at - 1] animated:YES];
    };
    [self.navigationController pushViewController:compose animated:YES];
}

@end
