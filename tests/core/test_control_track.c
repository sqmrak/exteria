#include "exteria_control_track.h"
#include "test_util.h"

int main(void) {
    CHECK(exteria_track_grab(90, 100, 19) == -10);
    CHECK(exteria_track_grab(120, 100, 19) == 0);
    CHECK(exteria_track_grab(119, 100, 19) == 19);
    CHECK(exteria_track_hue(360) == 360);
    CHECK(exteria_track_hue(0) == 0);
    CHECK(exteria_track_hue(-1) == 359);
    CHECK(exteria_track_hue(361) == 1);
    CHECK(exteria_track_fraction(-10, 128, 14) == 0);
    CHECK(exteria_track_fraction(14, 128, 14) == 0);
    CHECK(exteria_track_fraction(64, 128, 14) == 0.5);
    CHECK(exteria_track_fraction(114, 128, 14) == 1);
    CHECK(exteria_track_fraction(130, 128, 14) == 1);
    CHECK(exteria_track_fraction(10, 20, 14) == 0);
    CHECK(exteria_track_fraction(NAN, 128, 14) == 0);
    CHECK(exteria_track_step(0, 1) == 0.05);
    CHECK(exteria_track_step(-1, 1) == 0.1);
    CHECK(fabs(exteria_track_step(0.003, 0.06) - 0.00285) < 1e-8);
    CHECK(exteria_track_step(5, 5) == 0);
    CHECK(exteria_track_step(0, NAN) == 0);
    for (int width = 27; width <= 32; ++width) {
        CHECK(exteria_switch_thumb_left(51, width, 2, 0) == 2);
        CHECK(exteria_switch_thumb_left(51, width, 2, 1) + width == 49);
        CHECK(exteria_switch_thumb_left(51, width, 2, 0.5) + width / 2.0 == 25.5);
        for (int step = -10; step <= 30; ++step) {
            double x = exteria_switch_thumb_left(51, width, 2, step / 20.0);
            CHECK(x >= 2 && x + width <= 49);
        }
    }
    CHECK(exteria_switch_target(0, 0, 20));
    CHECK(!exteria_switch_target(1, 3, 20));
    CHECK(!exteria_switch_target(0, 4, 20));
    CHECK(exteria_switch_target(1, -9, 20));
    CHECK(exteria_switch_target(0, 10, 20));
    CHECK(!exteria_switch_target(1, -10, 20));
    CHECK(exteria_switch_target(1, 80, 20));
    CHECK(!exteria_switch_target(0, -80, 20));
    return test_finish("test_control_track");
}
