#include "exteria_tg_ws.h"
#include "test_util.h"

typedef struct attempts {
    int tls;
    int count;
    int failures;
    exteria_status error;
    char hosts[20][64];
    int budgets[20];
    void (*empty)(unsigned);
    unsigned tag;
} attempts;

static exteria_status dial(void *ctx, const exteria_ws_endpoint *endpoint, int timeout, unsigned *delay) {
    attempts *a = ctx;
    int i = a->count++;
    if (i >= 20) return EXTERIA_E_LIMIT;
    CHECK(timeout > 0);
    CHECK(!strncmp(endpoint->host, "kws2.", 5));
    CHECK(!strstr(endpoint->host, "telegram.org"));
    CHECK_EQ_INT(endpoint->port, a->tls ? 443 : 80);
    if (a->tls) CHECK(endpoint->tls_name && !strcmp(endpoint->tls_name, endpoint->host + 5));
    else CHECK(!endpoint->tls_name);
    for (int j = 0; j < i; ++j) CHECK(strcmp(endpoint->host, a->hosts[j]));
    snprintf(a->hosts[i], sizeof(a->hosts[i]), "%s", endpoint->host);
    a->budgets[i] = timeout;
    a->empty = endpoint->on_empty;
    a->tag = endpoint->tag;
    if (i >= a->failures) return EXTERIA_OK;
    if (a->error == EXTERIA_E_RETRY) *delay = 60;
    return a->error;
}

int main(void) {
    attempts first = {0};
    CHECK_EQ_INT(exteria_tg_ws_connect(0, 0, 1000, dial, &first), EXTERIA_E_ARG);
    CHECK_EQ_INT(exteria_tg_ws_connect(6, 0, 1000, dial, &first), EXTERIA_E_ARG);
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 0, 0, dial, &first), EXTERIA_E_ARG);
    CHECK_EQ_INT(first.count, 0);
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 0, 800, dial, &first), EXTERIA_OK);
    CHECK_EQ_INT(first.count, 1);
    CHECK(first.budgets[0] <= 800);

    attempts limited = {.failures = 1, .error = EXTERIA_E_RETRY};
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 0, 5000, dial, &limited), EXTERIA_OK);
    CHECK_EQ_INT(limited.count, 2);
    CHECK(!strcmp(limited.hosts[0], first.hosts[0]));
    attempts media = {0};
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 0, 5000, dial, &media), EXTERIA_OK);
    CHECK(!strcmp(media.hosts[0], limited.hosts[1]));
    CHECK(media.empty);
    if (media.empty) media.empty(media.tag);

    attempts timeouts = {.failures = 10, .error = EXTERIA_E_TIMEOUT};
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 0, 30000, dial, &timeouts), EXTERIA_E_TIMEOUT);
    CHECK_EQ_INT(timeouts.count, 5);
    const int expected[] = {3000, 3000, 5000, 5000, 10000};
    for (int i = 0; i < 5; ++i) {
        CHECK(strcmp(timeouts.hosts[i], first.hosts[0]));
        CHECK(strcmp(timeouts.hosts[i], media.hosts[0]));
        CHECK_EQ_INT(timeouts.budgets[i], expected[i]);
    }

    /* 429 applies to both ports; a failed plain dial leaves TLS available */
    attempts tls = {.tls = 1, .failures = 20, .error = EXTERIA_E_SECURITY};
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 1, 5000, dial, &tls), EXTERIA_E_SECURITY);
    CHECK_EQ_INT(tls.count, 19);
    for (int i = 0; i < 19; ++i) CHECK(strcmp(tls.hosts[i], first.hosts[0]));
    attempts cancelled = {.failures = 1, .error = EXTERIA_E_STATE};
    CHECK_EQ_INT(exteria_tg_ws_connect(2, 0, 5000, dial, &cancelled), EXTERIA_E_STATE);
    CHECK_EQ_INT(cancelled.count, 1);
    return test_finish("test_tg_ws");
}
