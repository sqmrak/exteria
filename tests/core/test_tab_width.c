#include "exteria_tab_width.h"
#include "test_util.h"

int main(void) {
    const double tabs[] = {50, 90, 150};
    CHECK(exteria_tab_common_width(tabs, 3, 480) == 160);
    CHECK(exteria_tab_common_width(tabs, 3, 300) == 60);
    CHECK(exteria_tab_common_width(tabs, 3, 289) == 0);
    CHECK(exteria_tab_common_width(tabs, 0, 300) == 0);
    CHECK(exteria_tab_common_width(NULL, 2, 300) == 0);
    CHECK(exteria_tab_common_width(tabs, 3, NAN) == 0);
    for (int w = 290; w <= 768; ++w) {
        double share = exteria_tab_common_width(tabs, 3, w);
        double total = 0;
        for (size_t i = 0; i < 3; ++i) total += fmax(share, tabs[i]);
        CHECK(fabs(total - w) < 1e-8);
    }
    return test_finish("test_tab_width");
}
