#include "exteria_gift_grid.h"
#include <math.h>
#include <limits.h>

void exteria_gift_grid_layout(double width, double limit, int *columns, double *tile, double *margin) {
    if (!isfinite(width) || width < 0) width = 0;
    double content = limit > 0 && limit < width ? limit : width;
    double wanted = floor((content - 8.0) / 104.0);
    int count = wanted > INT_MAX ? INT_MAX : (int)wanted;
    if (count < 2) count = 2;
    double side = (content - 8.0 * ((double)count + 1.0)) / count;
    if (side < 0) side = 0;
    if (side > 128) side = 128;
    if (columns) *columns = count;
    if (tile) *tile = side;
    if (margin) *margin = floor((width - side * count - 8.0 * (count - 1)) / 2.0);
}

/* keep the lowest distinct prices in order without creating a tab for every catalog entry */
void exteria_gift_prices_add(exteria_gift_prices *prices, long long stars) {
    if (!prices || stars <= 0 || prices->count > EXTERIA_GIFT_PRICE_LIMIT) return;
    size_t at = 0;
    while (at < prices->count && prices->values[at] < stars) ++at;
    if (at == EXTERIA_GIFT_PRICE_LIMIT || (at < prices->count && prices->values[at] == stars)) return;
    if (prices->count < EXTERIA_GIFT_PRICE_LIMIT) ++prices->count;
    for (size_t i = prices->count - 1; i > at; --i) prices->values[i] = prices->values[i - 1];
    prices->values[at] = stars;
}
