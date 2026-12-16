#ifndef EXTERIA_GIFT_GRID_H
#define EXTERIA_GIFT_GRID_H

#include <stddef.h>

#define EXTERIA_GIFT_PRICE_LIMIT 24

typedef struct {
    long long values[EXTERIA_GIFT_PRICE_LIMIT];
    size_t count;
} exteria_gift_prices;

void exteria_gift_prices_add(exteria_gift_prices *prices, long long stars);

void exteria_gift_grid_layout(double width, double limit, int *columns, double *tile, double *margin);

#endif
