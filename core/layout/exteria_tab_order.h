#ifndef EXTERIA_TAB_ORDER_H
#define EXTERIA_TAB_ORDER_H

#include <stddef.h>

enum { EXTERIA_TAB_CHATS, EXTERIA_TAB_CONTACTS, EXTERIA_TAB_SETTINGS, EXTERIA_TAB_PROFILE, EXTERIA_TAB_CALLS, EXTERIA_TAB_NEWS, EXTERIA_TAB_KINDS };
enum { EXTERIA_TAB_SLOTS = 4 };

static inline int exteria_tab_account(int apple) {
    return apple ? EXTERIA_TAB_SETTINGS : EXTERIA_TAB_PROFILE;
}

void exteria_tab_order_default(int order[EXTERIA_TAB_SLOTS], int calls, int premium);
void exteria_tab_order_for_account(int order[EXTERIA_TAB_SLOTS], int premium);
int exteria_tab_drag_target(int selected, double distance, double velocity, double width);
int exteria_tab_order_valid(const int *order, size_t count);
int exteria_tab_order_replace(int order[EXTERIA_TAB_SLOTS], size_t slot, int kind);
int exteria_tab_order_move(int order[EXTERIA_TAB_SLOTS], size_t from, size_t to);

#endif
