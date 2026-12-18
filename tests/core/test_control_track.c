#include "exteria_control_track.h"
#include "test_util.h"

int main(void) {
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
