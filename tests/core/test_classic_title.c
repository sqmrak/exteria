#include "exteria_classic_title.h"
#include "test_util.h"

int main(void) {
    CHECK(exteria_classic_title_width(320, 1, 0) == 160);
    CHECK(exteria_classic_title_width(320, 1, 38) == 114);
    CHECK(exteria_classic_title_width(480, 1, 0) == 320);
    CHECK(exteria_classic_title_width(320, 0, 0) == 212);
    CHECK(exteria_classic_title_width(768, 1, 38) == 420);
    CHECK(exteria_classic_title_width(100, 1, 38) == 0);
    CHECK(exteria_classic_title_font(17, 0, 160) == 17);
    CHECK(exteria_classic_title_font(17, 160, 160) == 17);
    CHECK(exteria_classic_title_font(17, 180, 160) == 15);
    CHECK(exteria_classic_title_font(20, 600, 160) == 13);
    return test_finish("test_classic_title");
}
