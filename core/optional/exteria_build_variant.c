#include "exteria_build_variant.h"

bool exteria_build_is_minimal(void) {
#ifdef EXTERIA_MINIMAL_BUILD
    return true;
#else
    return false;
#endif
}
