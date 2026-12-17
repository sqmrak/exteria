#include "exteria_tab_order.h"

#include <math.h>

void exteria_tab_order_default(int order[EXTERIA_TAB_SLOTS], int calls, int premium) {
    static const int messenger[] = {EXTERIA_TAB_CHATS, EXTERIA_TAB_CONTACTS, EXTERIA_TAB_SETTINGS, EXTERIA_TAB_PROFILE};
    static const int phone[] = {EXTERIA_TAB_CONTACTS, EXTERIA_TAB_CALLS, EXTERIA_TAB_CHATS, EXTERIA_TAB_SETTINGS};
    static const int news[] = {EXTERIA_TAB_NEWS, EXTERIA_TAB_CHATS, EXTERIA_TAB_SETTINGS, EXTERIA_TAB_PROFILE};
    static const int news_phone[] = {EXTERIA_TAB_CALLS, EXTERIA_TAB_NEWS, EXTERIA_TAB_CHATS, EXTERIA_TAB_SETTINGS};
    const int *layout = premium ? (calls ? news_phone : news) : (calls ? phone : messenger);
    if (!order) return;
    for (size_t i = 0; i < EXTERIA_TAB_SLOTS; ++i) order[i] = layout[i];
}

/* only adjust the in-memory copy, since another account can still use the saved news tab */
void exteria_tab_order_for_account(int order[EXTERIA_TAB_SLOTS], int premium) {
    size_t news = EXTERIA_TAB_SLOTS;
    int contacts = 0;
    if (!order || premium) return;
    for (size_t i = 0; i < EXTERIA_TAB_SLOTS; ++i) {
        if (order[i] == EXTERIA_TAB_NEWS) news = i;
        if (order[i] == EXTERIA_TAB_CONTACTS) contacts = 1;
    }
    if (news < EXTERIA_TAB_SLOTS) order[news] = contacts ? EXTERIA_TAB_PROFILE : EXTERIA_TAB_CONTACTS;
}

int exteria_tab_drag_target(int selected, double distance, double velocity, double width) {
    if (selected < 0 || selected >= EXTERIA_TAB_SLOTS || width <= 0 ||
        !isfinite(width) || !isfinite(distance) || !isfinite(velocity)) return selected;
    double steps = round(distance / width);
    if (steps == 0 && fabs(distance) >= 10 && fabs(velocity) >= 300 && distance * velocity > 0) steps = distance > 0 ? 1 : -1;
    return (int)fmax(0, fmin(EXTERIA_TAB_SLOTS - 1, selected + steps));
}

int exteria_tab_order_valid(const int *order, size_t count) {
    unsigned seen = 0;
    size_t i;
    if (!order || count != EXTERIA_TAB_SLOTS) return 0;
    for (i = 0; i < count; ++i) {
        unsigned bit;
        if (order[i] < 0 || order[i] >= EXTERIA_TAB_KINDS) return 0;
        bit = 1u << (unsigned)order[i];
        if (seen & bit) return 0;
        seen |= bit;
    }
    return (seen & (1u << EXTERIA_TAB_CHATS)) && (seen & (1u << EXTERIA_TAB_SETTINGS));
}

int exteria_tab_order_replace(int order[EXTERIA_TAB_SLOTS], size_t slot, int kind) {
    size_t i;
    int old;
    if (!exteria_tab_order_valid(order, EXTERIA_TAB_SLOTS) || slot >= EXTERIA_TAB_SLOTS || kind < 0 || kind >= EXTERIA_TAB_KINDS) return 0;
    old = order[slot];
    for (i = 0; i < EXTERIA_TAB_SLOTS; ++i) if (order[i] == kind) break;
    if (i == EXTERIA_TAB_SLOTS && (old == EXTERIA_TAB_CHATS || old == EXTERIA_TAB_SETTINGS)) return 0;
    order[slot] = kind;
    if (i < EXTERIA_TAB_SLOTS) order[i] = old;
    return 1;
}

int exteria_tab_order_move(int order[EXTERIA_TAB_SLOTS], size_t from, size_t to) {
    int value;
    size_t i;
    if (!exteria_tab_order_valid(order, EXTERIA_TAB_SLOTS) || from >= EXTERIA_TAB_SLOTS || to >= EXTERIA_TAB_SLOTS) return 0;
    value = order[from];
    if (from < to) for (i = from; i < to; ++i) order[i] = order[i + 1];
    else for (i = from; i > to; --i) order[i] = order[i - 1];
    order[to] = value;
    return 1;
}
