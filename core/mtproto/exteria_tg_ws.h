#ifndef EXTERIA_TG_WS_H
#define EXTERIA_TG_WS_H

#include "exteria_mt_socket.h"

/* a dial includes name resolution and, for the test button, a telegram round trip */
typedef exteria_status (*exteria_tg_ws_dial)(void *ctx, const exteria_ws_endpoint *endpoint,
                                            int timeout_ms, unsigned *retry_after);

exteria_status exteria_tg_ws_connect(int32_t dc, int tls, int timeout_ms, exteria_tg_ws_dial dial, void *ctx);
/* consumes a dedicated connection without using an account or creating an auth key */
exteria_status exteria_tg_ws_probe(exteria_mt_socket *socket, int16_t dc, int timeout_ms);

#endif
