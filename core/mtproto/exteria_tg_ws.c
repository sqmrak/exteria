#include "exteria_tg_ws.h"

#include <pthread.h>
#include <stdio.h>
#include <string.h>

#include "exteria_clock.h"
#include "exteria_mt_msg.h"
#include "exteria_mt_transport.h"
#include "exteria_random.h"

/* decoded pool from byebyedpi-x-tg 72a3f2e, third-party/tg-ws-proxy-rs/src/config.rs */
static const char *const domains[] = {
    "pclead.co.uk", "offshor.co.uk", "cakeisalie.co.uk", "noskomnadzor.co.uk",
    "lovetrue.co.uk", "sorokdva.co.uk", "pyatdesyatdva.co.uk", "kartoshka.co.uk",
    "sorokodin.co.uk", "pyatdesyatodin.co.uk", "notelega.co.uk", "ebally.co.uk",
    "nebally.co.uk", "havegreatday.co.uk", "pomogite.co.uk", "fixtelega.co.uk",
    "sadnews.co.uk", "onedaychamp.co.uk", "stopblocking.co.uk", "nothingthere.co.uk"
};
enum { DOMAIN_COUNT = sizeof(domains) / sizeof(domains[0]) };

/* the media workers and the main link share a preferred domain per dc */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static unsigned preferred[2][6];
static uint64_t failed_until[2][DOMAIN_COUNT];
static uint64_t limited_until[DOMAIN_COUNT];

static uint64_t now_ms(void) {
    return exteria_system_clock.monotonic_ms(NULL);
}

static int left_ms(uint64_t deadline) {
    uint64_t now = now_ms();
    return now < deadline ? (int)(deadline - now) : 0;
}

static void record(unsigned index, unsigned dc, int tls, exteria_status status, unsigned retry_after) {
    uint64_t now = now_ms();
    pthread_mutex_lock(&lock);
    if (status == EXTERIA_OK) {
        preferred[tls][dc] = index + 1;
        failed_until[tls][index] = 0;
    } else if (status == EXTERIA_E_RETRY) {
        if (!retry_after) retry_after = limited_until[index] && now < limited_until[index] + 300000 ? 90 : 45;
        if (retry_after > 300) retry_after = 300;
        limited_until[index] = now + retry_after * 1000u;
    } else {
        failed_until[tls][index] = now + 30000;
    }
    pthread_mutex_unlock(&lock);
}

/* an edge can accept the upgrade and then drop every new mtproto connection */
static void relay_empty(unsigned tag) {
    record(tag % DOMAIN_COUNT, 0, (int)(tag / DOMAIN_COUNT), EXTERIA_E_EOF, 0);
}

exteria_status exteria_tg_ws_connect(int32_t dc, int tls, int timeout_ms, exteria_tg_ws_dial dial, void *ctx) {
    static const int budgets[] = {3000, 3000, 5000, 5000, 10000};
    unsigned order[DOMAIN_COUNT];
    uint8_t entropy[DOMAIN_COUNT];
    if (dc < 1 || dc > 5 || (tls != 0 && tls != 1) || timeout_ms <= 0 || !dial) return EXTERIA_E_ARG;
    uint64_t deadline = now_ms() + (uint64_t)timeout_ms;
    exteria_status status = exteria_random(entropy, sizeof(entropy));
    if (status != EXTERIA_OK) return status;
    for (unsigned i = 0; i < DOMAIN_COUNT; ++i) {
        unsigned j = entropy[i] % (i + 1);
        if (i != j) order[i] = order[j];
        order[j] = i;
    }
    pthread_mutex_lock(&lock);
    unsigned first = preferred[tls][dc];
    pthread_mutex_unlock(&lock);
    for (unsigned i = 1; i < DOMAIN_COUNT; ++i) {
        if (order[i] + 1 == first) {
            order[i] = order[0];
            order[0] = first - 1;
            break;
        }
    }

    unsigned timeouts = 0;
    status = EXTERIA_E_IO;
    for (unsigned i = 0; i < DOMAIN_COUNT && timeouts < sizeof(budgets) / sizeof(budgets[0]); ++i) {
        unsigned index = order[i];
        uint64_t now = now_ms();
        pthread_mutex_lock(&lock);
        int skip = limited_until[index] > now || failed_until[tls][index] > now;
        pthread_mutex_unlock(&lock);
        if (skip) continue;
        int left = left_ms(deadline);
        if (!left) return EXTERIA_E_TIMEOUT;
        char host[64];
        int n = snprintf(host, sizeof(host), "kws%d.%s", (int)dc, domains[index]);
        if (n < 0 || (size_t)n >= sizeof(host)) return EXTERIA_E_LIMIT;
        exteria_ws_endpoint endpoint = {
            .host = host, .port = (uint16_t)(tls ? 443 : 80), .tls_name = tls ? domains[index] : NULL,
            .on_empty = relay_empty, .tag = index + (unsigned)tls * DOMAIN_COUNT
        };
        unsigned retry_after = 0;
        status = dial(ctx, &endpoint, left < budgets[timeouts] ? left : budgets[timeouts], &retry_after);
        switch (status) {
        case EXTERIA_OK:
        case EXTERIA_E_RETRY:
        case EXTERIA_E_TIMEOUT:
        case EXTERIA_E_IO:
        case EXTERIA_E_EOF:
        case EXTERIA_E_UNSUPPORTED:
        case EXTERIA_E_MALFORMED:
        case EXTERIA_E_SECURITY:
            record(index, (unsigned)dc, tls, status, retry_after);
            break;
        default:
            return status;
        }
        if (status == EXTERIA_OK) return status;
        if (status == EXTERIA_E_TIMEOUT) ++timeouts;
    }
    return status == EXTERIA_E_RETRY ? EXTERIA_E_IO : status;
}

/* an http 101 alone is also returned by relays that immediately drop the upstream connection */
exteria_status exteria_tg_ws_probe(exteria_mt_socket *socket, int16_t dc, int timeout_ms) {
    if (!socket || !socket->ws || !dc || timeout_ms <= 0) return EXTERIA_E_ARG;
    uint64_t deadline = now_ms() + (uint64_t)timeout_ms, last_id = 0;
    exteria_mt_transport transport;
    exteria_mt_transport_init(&transport);
    exteria_mt_obfuscation obf = {.enabled = 1, .dc_id = dc};
    exteria_writer plain, wire;
    exteria_writer_init(&plain, 128);
    exteria_writer_init(&wire, 256);
    uint8_t request[20], buf[1024];
    exteria_put_u32le(request, 0xbe7e8ef1u); /* req_pq_multi */
    exteria_status status = exteria_random(request + 4, 16);
    if (status == EXTERIA_OK) status = exteria_mt_transport_start(&transport, EXTERIA_MT_INTERMEDIATE, &obf, &wire);
    if (status == EXTERIA_OK) {
        uint64_t id = exteria_mt_next_msg_id(exteria_system_clock.realtime_ms(NULL), &last_id);
        status = exteria_mt_plain_wrap(id, request, sizeof(request), &plain);
    }
    for (int i = 0; i < 2 && status == EXTERIA_OK; ++i) {
        int left = left_ms(deadline);
        status = left ? exteria_mt_socket_write_all(socket, wire.data, wire.len, left) : EXTERIA_E_TIMEOUT;
        if (!i && status == EXTERIA_OK) {
            wire.len = 0;
            status = exteria_mt_transport_wrap(&transport, plain.data, plain.len, 0, &wire);
        }
    }
    size_t received = 0;
    while (status == EXTERIA_OK) {
        int left = left_ms(deadline);
        size_t got = 0;
        status = left ? exteria_mt_socket_read(socket, buf, sizeof(buf), &got, left) : EXTERIA_E_TIMEOUT;
        if (status != EXTERIA_OK) break;
        received += got;
        if (received > 4096) { status = EXTERIA_E_LIMIT; break; }
        status = exteria_mt_transport_feed(&transport, buf, got);
        if (status != EXTERIA_OK) break;
        exteria_mt_frame frame;
        status = exteria_mt_transport_next(&transport, &frame);
        if (status == EXTERIA_E_TRUNCATED) { status = EXTERIA_OK; continue; }
        if (status != EXTERIA_OK) break;
        const uint8_t *body;
        size_t len;
        uint64_t msg_id;
        if (frame.kind != EXTERIA_MT_FRAME_DATA ||
            exteria_mt_plain_unwrap(frame.data, frame.len, 0, &msg_id, &body, &len) != EXTERIA_OK ||
            len < 36 || exteria_get_u32le(body) != 0x05162463u || memcmp(body + 4, request + 4, 16))
            status = EXTERIA_E_MALFORMED;
        break;
    }
    exteria_writer_free(&wire);
    exteria_writer_free(&plain);
    exteria_mt_transport_free(&transport);
    return status;
}
