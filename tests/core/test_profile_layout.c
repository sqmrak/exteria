#include "exteria_profile_layout.h"
#include "test_util.h"

int main(void) {
    static const double first[] = {78, 48, 24};
    for (size_t count = 3; count <= 5; ++count) {
        exteria_profile_buttons row = exteria_profile_button_row(402 - 32, count);
        CHECK(16 + row.left + (row.column - EXTERIA_PROFILE_CIRCLE) / 2 == first[count - 3]);
    }
    for (size_t count = 1; count <= 5; ++count) {
        for (int width = 320; width <= 768; ++width) {
            exteria_profile_buttons row = exteria_profile_button_row(width - 32, count);
            CHECK(row.column >= 54 && row.column <= 74 && row.column <= row.pitch);
            CHECK(16 + row.left >= 0);
            CHECK(fabs(2 * row.left + (double)(count - 1) * row.pitch + row.column - (width - 32)) < 1e-8);
        }
    }
    CHECK(exteria_profile_button_row(54, 1).column == 54);
    CHECK(exteria_profile_button_row(64, 1).left == 0);
    CHECK(exteria_profile_button_row(240, 5).column == 0);
    CHECK(exteria_profile_button_row(320, 0).column == 0);
    CHECK(exteria_profile_button_row(NAN, 4).column == 0);
    return test_finish("profile_layout");
}
