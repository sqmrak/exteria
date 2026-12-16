#include "exteria_qr_card.h"
#include "test_util.h"

int main(void) {
    exteria_qr_card card = exteria_qr_card_fit(768, 840);
    CHECK(card.width == 300 && card.height == 319 && card.code == 200);
    for (int width = 212; width <= 768; width += 12) {
        for (int height = 100; height <= 600; height += 10) {
            card = exteria_qr_card_fit(width, height);
            CHECK(card.width <= width - 32 && card.code >= 120);
            CHECK(card.width == card.code + 2 * card.inset);
            CHECK(card.height <= height - 20 || card.code == 120);
            CHECK(card.height - card.inset - card.code >= 40);
        }
    }
    return test_finish("test_qr_card");
}
