#include "exteria_qr_studio.h"
#include "test_util.h"

int main(void) {
    CHECK(exteria_qr_sheet_height(874, 800) == 342);
    CHECK(exteria_qr_sheet_height(320, 180) == 100);
    CHECK(exteria_qr_sheet_height(320, 60) == 0);
    const char *valid = "https://t.me/Ab_123";
    CHECK(exteria_qr_profile_link(valid, strlen(valid)));
    CHECK(!exteria_qr_profile_link(valid, strlen(valid) + 1));
    const char *bad[] = {"", "tg://login?token=abc", "https://t.me/", "https://t.me.evil/a",
                         "https://t.me/a/b", "https://t.me/a?start=x", "https://t.me/abcdefghijklmnopqrstuvwxyz1234567"};
    for (size_t i = 0; i < sizeof(bad) / sizeof(*bad); ++i) CHECK(!exteria_qr_profile_link(bad[i], strlen(bad[i])));
    return test_finish("test_qr_studio");
}
