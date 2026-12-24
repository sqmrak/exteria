#include "exteria_https.h"

#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <openssl/rand.h>

#include <openssl/bio.h>
#include <openssl/err.h>
#include <openssl/pem.h>
#include <openssl/ssl.h>
#include <openssl/x509.h>
#include <openssl/x509_vfy.h>
#include <openssl/x509v3.h>

#include "exteria_bytes.h"
#include "exteria_clock.h"
#include "exteria_hello.h"
#include "exteria_http.h"
#include "exteria_mt_socket.h"

#define SPLIT_PIECE 6u
#define SPLIT_PIECES 23u
#define SPLIT_GAP_MS 12
#define REQUEST_MAX 16384u
#define READ_STEP 4096u

typedef struct io {
    exteria_mt_socket socket;
    SSL *ssl;
    BIO *rbio, *wbio;
    uint64_t deadline;
    int eof;
    int split;
    const exteria_https_request *request;
} io;

static int time_left(const io *c) {
    if (c->request && c->request->is_cancelled && c->request->is_cancelled(c->request->cancel_ctx)) return 0;
    uint64_t now = exteria_system_clock.monotonic_ms(NULL);
    return now >= c->deadline ? 0 : (int)(c->deadline - now > 0x7FFFFFFFu ? 0x7FFFFFFFu : c->deadline - now);
}

static void pause_ms(int ms) {
    (void)poll(NULL, 0, ms);
}

/* every byte OpenSSL has queued for the peer goes out; the very first batch (the hello) may be cut up when asked */
static exteria_status flush(io *c) {
    uint8_t buf[16384];
    for (;;) {
        size_t pending = BIO_ctrl_pending(c->wbio), n, sent = 0;
        int got;
        if (pending == 0) return EXTERIA_OK;
        n = pending < sizeof(buf) ? pending : sizeof(buf);
        got = BIO_read(c->wbio, buf, (int)n);
        if (got <= 0) return EXTERIA_E_IO;
        n = (size_t)got;
        if (c->split >= EXTERIA_HELLO_RECORD && c->split <= EXTERIA_HELLO_RECORD_MIDDLE) {
            /* the hello is one record, cut into two inside the name, and the stream is cut at the same place and after the first byte, so a filter that reads one
               record or one segment never has the whole name. a flight that is not one hello record goes out whole */
            uint8_t cut_out[sizeof(buf) + EXTERIA_HELLO_GROWTH];
            size_t out_len = 0, cut = 0;
            int one = 1;
            int middle = c->split == EXTERIA_HELLO_RECORD_MIDDLE;
            c->split = 0;
            if (pending <= sizeof(buf) && exteria_hello_split(buf, n, cut_out, sizeof(cut_out), &out_len, &cut, middle) == EXTERIA_OK) {
                (void)setsockopt(c->socket.fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
                if (time_left(c) == 0) return EXTERIA_E_TIMEOUT;
                if (exteria_mt_socket_write_all(&c->socket, cut_out, 1, time_left(c)) != EXTERIA_OK) return EXTERIA_E_IO;
                if (time_left(c) == 0) return EXTERIA_E_TIMEOUT;
                if (exteria_mt_socket_write_all(&c->socket, cut_out + 1, cut - 1, time_left(c)) != EXTERIA_OK) return EXTERIA_E_IO;
                if (time_left(c) == 0) return EXTERIA_E_TIMEOUT;
                if (exteria_mt_socket_write_all(&c->socket, cut_out + cut, out_len - cut, time_left(c)) != EXTERIA_OK) return EXTERIA_E_IO;
            } else {
                exteria_status s;
                if (time_left(c) == 0) return EXTERIA_E_TIMEOUT;
                s = exteria_mt_socket_write_all(&c->socket, buf, n, time_left(c));
                if (s != EXTERIA_OK) return s == EXTERIA_E_TIMEOUT ? s : EXTERIA_E_IO;
            }
        } else if (c->split == EXTERIA_HELLO_PIECES && n > SPLIT_PIECE) {
            size_t piece, pieces = 0;
            c->split = 0;
            while (sent < n) {
                piece = sent + SPLIT_PIECE < n && pieces < SPLIT_PIECES ? SPLIT_PIECE : n - sent;
                if (time_left(c) == 0) return EXTERIA_E_TIMEOUT;
                if (exteria_mt_socket_write_all(&c->socket, buf + sent, piece, time_left(c)) != EXTERIA_OK) return EXTERIA_E_IO;
                sent += piece;
                ++pieces;
                if (sent < n) pause_ms(SPLIT_GAP_MS);
            }
        } else {
            exteria_status s;
            c->split = 0;
            if (time_left(c) == 0) return EXTERIA_E_TIMEOUT;
            s = exteria_mt_socket_write_all(&c->socket, buf, n, time_left(c));
            if (s != EXTERIA_OK) return s == EXTERIA_E_TIMEOUT ? s : EXTERIA_E_IO;
        }
    }
}

/* one read from the socket into OpenSSL's input */
static exteria_status fill_with_poll(io *c, int poll_only) {
    uint8_t buf[READ_STEP];
    size_t got = 0;
    int left = time_left(c);
    exteria_status s;
    if (c->eof) return EXTERIA_E_EOF;
    if (left == 0 && !poll_only) return EXTERIA_E_TIMEOUT;
    do {
        s = exteria_mt_socket_read(&c->socket, buf, sizeof(buf), &got, poll_only ? 0 : (left > 100 ? 100 : left));
        left = time_left(c);
    } while (!poll_only && s == EXTERIA_E_TIMEOUT && left > 0);
    if (s == EXTERIA_E_EOF) {
        c->eof = 1;
        return EXTERIA_E_EOF;
    }
    if (s != EXTERIA_OK) return s == EXTERIA_E_TIMEOUT ? s : EXTERIA_E_IO;
    if (BIO_write(c->rbio, buf, (int)got) != (int)got) return EXTERIA_E_IO;
    return EXTERIA_OK;
}

static exteria_status fill(io *c) {
    return fill_with_poll(c, 0);
}

static int load_roots(SSL_CTX *ctx, const char *pem, size_t len) {
    BIO *bio;
    X509_STORE *store = SSL_CTX_get_cert_store(ctx);
    int added = 0;
    if (!pem || len == 0 || len > 0x7FFFFFFF) return 0;
    bio = BIO_new_mem_buf(pem, (int)len);
    if (!bio) return 0;
    for (;;) {
        X509 *cert = PEM_read_bio_X509(bio, NULL, NULL, NULL);
        if (!cert) break;
        if (X509_STORE_add_cert(store, cert) == 1) ++added;
        X509_free(cert);
    }
    ERR_clear_error();
    BIO_free(bio);
    return added;
}

static int has_line_break(const char *s) {
    return s && (strchr(s, '\r') || strchr(s, '\n'));
}

static exteria_status build_request(const exteria_https_request *r, const char *method, char *out, size_t cap, size_t *len) {
    size_t n = 0, i;
    int w;
    w = snprintf(out, cap, "%s %s HTTP/1.1\r\nHost: %s\r\n", method, r->path, r->host);
    if (w < 0 || (size_t)w >= cap) return EXTERIA_E_ARG;
    n = (size_t)w;
    for (i = 0; r->headers && r->headers[i]; ++i) {
        if (has_line_break(r->headers[i]) || !strchr(r->headers[i], ':')) return EXTERIA_E_ARG;
        w = snprintf(out + n, cap - n, "%s\r\n", r->headers[i]);
        if (w < 0 || (size_t)w >= cap - n) return EXTERIA_E_ARG;
        n += (size_t)w;
    }
    w = snprintf(out + n, cap - n, "Content-Length: %zu\r\nConnection: close\r\n\r\n", r->body_len);
    if (w < 0 || (size_t)w >= cap - n) return EXTERIA_E_ARG;
    n += (size_t)w;
    *len = n;
    return EXTERIA_OK;
}

/* the reply so far, as a response when it is complete; on success the body buffer passes to the response */
static exteria_status take_response(const uint8_t *in, size_t in_len, int eof, uint8_t **body, exteria_https_response *response, size_t limit) {
    exteria_http_response parsed;
    exteria_status status = exteria_http_parse_response(in, in_len, eof, &parsed, *body, limit);
    uint8_t *shrunk;
    if (status != EXTERIA_OK) return status;
    shrunk = (uint8_t *)realloc(*body, parsed.body_len ? parsed.body_len : 1);
    response->body = shrunk ? shrunk : *body;
    *body = NULL;
    response->status = parsed.status;
    response->body_len = parsed.body_len;
    for (size_t i = 0; i + 3 < in_len && i < sizeof(response->headers) - 4; ++i) {
        if (!memcmp(in + i, "\r\n\r\n", 4)) {
            memcpy(response->headers, in, i + 2);
            response->headers[i + 2] = 0;
            break;
        }
    }
    return EXTERIA_OK;
}

static void close_io(io *c) {
    if (c->ssl) SSL_free(c->ssl);   /* frees both BIOs */
    exteria_mt_socket_close(&c->socket);
    c->ssl = NULL;
}

static exteria_status tls_write(io *c, const uint8_t *data, size_t len) {
    while (len) {
        ERR_clear_error();
        int n = SSL_write(c->ssl, data, (int)len);
        int err = n > 0 ? SSL_ERROR_NONE : SSL_get_error(c->ssl, n);
        exteria_status status = flush(c);
        if (status != EXTERIA_OK) return status;
        if (n > 0) {
            data += n;
            len -= (size_t)n;
        } else if (err == SSL_ERROR_WANT_READ) {
            status = fill(c);
            if (status != EXTERIA_OK) return status;
        } else if (err != SSL_ERROR_WANT_WRITE) {
            return EXTERIA_E_IO;
        }
    }
    return EXTERIA_OK;
}

static exteria_status write_request(io *c, const char *head, size_t head_len, const uint8_t *body, size_t body_len) {
    if (!body_len) return tls_write(c, (const uint8_t *)head, head_len);
    size_t total = head_len + body_len;
    uint8_t *all = malloc(total);
    if (!all) return EXTERIA_E_NOMEM;
    memcpy(all, head, head_len);
    memcpy(all + head_len, body, body_len);
    exteria_status status = tls_write(c, all, total);
    exteria_wipe(all, total);
    free(all);
    return status;
}

static exteria_status open_tls(const exteria_https_request *request, int upgrade, io *c) {
    SSL_CTX *ctx = NULL;
    exteria_status status;
    int rc;
    memset(c, 0, sizeof(*c));
    c->request = request;
    exteria_mt_socket_init(&c->socket);
    c->deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)request->timeout_ms;
    c->split = request->split_hello;
    if (!time_left(c)) return EXTERIA_E_TIMEOUT;

    ctx = SSL_CTX_new(TLS_client_method());
    if (!ctx) return EXTERIA_E_CRYPTO;
    if (SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION) != 1) {
        SSL_CTX_free(ctx);
        return EXTERIA_E_CRYPTO;
    }
    if (upgrade) {
        static const unsigned char alpn[] = "\x08http/1.1";
        if (SSL_CTX_set_alpn_protos(ctx, alpn, sizeof(alpn) - 1) != 0) {
            SSL_CTX_free(ctx);
            return EXTERIA_E_CRYPTO;
        }
    }
    SSL_CTX_set_verify(ctx, SSL_VERIFY_PEER, NULL);
    if (load_roots(ctx, request->roots_pem, request->roots_len) == 0) {
        SSL_CTX_free(ctx);
        return EXTERIA_E_ARG;
    }
    c->ssl = SSL_new(ctx);
    SSL_CTX_free(ctx);
    if (!c->ssl) return EXTERIA_E_CRYPTO;
    c->rbio = BIO_new(BIO_s_mem());
    c->wbio = BIO_new(BIO_s_mem());
    if (!c->rbio || !c->wbio) {
        BIO_free(c->rbio);
        BIO_free(c->wbio);
        SSL_free(c->ssl);
        c->ssl = NULL;
        return EXTERIA_E_NOMEM;
    }
    /* the SSL object owns the BIOs from here on */
    SSL_set_bio(c->ssl, c->rbio, c->wbio);
    SSL_set_connect_state(c->ssl);
    SSL_set_hostflags(c->ssl, X509_CHECK_FLAG_NO_PARTIAL_WILDCARDS);
    if (SSL_set1_host(c->ssl, request->host) != 1 || SSL_set_tlsext_host_name(c->ssl, request->host) != 1) {
        close_io(c);
        return EXTERIA_E_CRYPTO;
    }

    status = (request->connect_socket ? request->connect_socket : exteria_mt_socket_connect)(
        &c->socket, request->connect_ip ? request->connect_ip : request->host, request->port, time_left(c) ? time_left(c) : 1);
    if (status != EXTERIA_OK) {
        close_io(c);
        return status == EXTERIA_E_TIMEOUT ? status : EXTERIA_E_IO;
    }

    for (;;) {
        int err;
        ERR_clear_error();
        rc = SSL_do_handshake(c->ssl);
        err = rc == 1 ? SSL_ERROR_NONE : SSL_get_error(c->ssl, rc);
        status = flush(c);
        if (status != EXTERIA_OK) goto fail;
        if (rc == 1) break;
        if (err == SSL_ERROR_WANT_READ) {
            status = fill(c);
            if (status == EXTERIA_E_EOF) status = EXTERIA_E_IO;
            if (status != EXTERIA_OK) goto fail;
        } else if (err != SSL_ERROR_WANT_WRITE) {
            /* a certificate or a name that does not check out is a security failure and is told apart from a network one */
            long verify = SSL_get_verify_result(c->ssl);
            unsigned long e = ERR_peek_last_error();
            status = (verify != X509_V_OK || ERR_GET_LIB(e) == ERR_LIB_X509 || ERR_GET_REASON(e) == SSL_R_UNSUPPORTED_PROTOCOL ||
                      ERR_GET_REASON(e) == SSL_R_TLSV1_ALERT_PROTOCOL_VERSION || ERR_GET_REASON(e) == SSL_R_WRONG_SSL_VERSION)
                         ? EXTERIA_E_SECURITY
                         : EXTERIA_E_IO;
            goto fail;
        }
    }
    if (SSL_get_verify_result(c->ssl) != X509_V_OK) {
        status = EXTERIA_E_SECURITY;
        goto fail;
    }
    return EXTERIA_OK;
fail:
    close_io(c);
    return status;
}

static exteria_status open_request(const exteria_https_request *request, const char *method, io *c, int *request_started) {
    char head[REQUEST_MAX];
    size_t head_len = 0;
    if (!request || !request->host || !request->host[0] || !request->path || request->path[0] != '/' || request->port == 0 ||
        request->timeout_ms <= 0 || (request->body_len && !request->body) || request->body_len > REQUEST_MAX || has_line_break(request->host) ||
        has_line_break(request->path) || strchr(request->host, ' ') || strchr(request->path, ' ')) {
        return EXTERIA_E_ARG;
    }
    exteria_status status = build_request(request, method, head, sizeof(head), &head_len);
    if (status != EXTERIA_OK) return status;
    status = open_tls(request, 0, c);
    if (status != EXTERIA_OK) return status;
    if (request->post_claim && !__sync_bool_compare_and_swap(request->post_claim, 0, 1)) {
        status = EXTERIA_E_STATE;
        goto fail;
    }
    if (request_started) *request_started = 1;
    status = write_request(c, head, head_len, request->body, request->body_len);
    if (status != EXTERIA_OK) goto fail;
    return EXTERIA_OK;
fail:
    close_io(c);
    return status;
}

static exteria_status execute(const exteria_https_request *request, exteria_https_response *response, const char *method) {
    io c;
    size_t in_len = 0;
    uint8_t *in = NULL, *body = NULL;
    exteria_status status;
    size_t limit;
    if (response) memset(response, 0, sizeof(*response));
    if (!response || (request && request->max_response > EXTERIA_HTTPS_MAX_RESPONSE_LIMIT)) return EXTERIA_E_ARG;
    status = open_request(request, method, &c, &response->request_started);
    if (status != EXTERIA_OK) return status;
    limit = request->max_response ? request->max_response : EXTERIA_HTTPS_MAX_RESPONSE;

    in = (uint8_t *)malloc(limit);
    body = (uint8_t *)malloc(limit);
    if (!in || !body) {
        status = EXTERIA_E_NOMEM;
        goto fail;
    }
    for (;;) {
        int got, err;
        ERR_clear_error();
        got = SSL_read(c.ssl, in + in_len, (int)(limit - in_len));
        if (got > 0) {
            in_len += (size_t)got;
            status = take_response(in, in_len, 0, &body, response, limit);
            if (status == EXTERIA_OK) goto done;
            if (status != EXTERIA_E_TRUNCATED) goto fail;
            if (in_len >= limit) {
                status = EXTERIA_E_LIMIT;
                goto fail;
            }
            continue;
        }
        err = SSL_get_error(c.ssl, got);
        if (err == SSL_ERROR_WANT_READ) {
            status = fill(&c);
            if (status == EXTERIA_OK) continue;
            if (status != EXTERIA_E_EOF) goto fail;
        } else if (err != SSL_ERROR_ZERO_RETURN) {
            status = EXTERIA_E_IO;
            goto fail;
        }
        /* the server closed, which ends a reply that has no length of its own; one that had a length and was cut short stays incomplete */
        status = take_response(in, in_len, 1, &body, response, limit);
        if (status == EXTERIA_E_TRUNCATED) status = EXTERIA_E_IO;
        if (status == EXTERIA_OK) goto done;
        goto fail;
    }
fail:
    if (response->body) {
        free(response->body);
        response->body = NULL;
    }
done:
    if (in) {
        exteria_wipe(in, in_len);
        free(in);
    }
    free(body);
    close_io(&c);
    return status;
}

exteria_status exteria_https_get_stream(const exteria_https_request *request, exteria_https_head *head, exteria_https_sink sink, void *sink_ctx) {
    io c;
    uint8_t buf[READ_STEP];
    size_t in_len = 0;
    uint64_t remaining = 0;
    exteria_http_head parsed;
    exteria_status status;
    if (head) memset(head, 0, sizeof(*head));
    if (!request || !head || !sink || request->body_len || !request->max_response) return EXTERIA_E_ARG;
    status = open_request(request, "GET", &c, NULL);
    if (status != EXTERIA_OK) return status;

    /* the head is read into a bounded buffer; whatever body bytes came with it are handed on first */
    {
        uint8_t *in = (uint8_t *)malloc(EXTERIA_HTTP_MAX_HEADERS + READ_STEP);
        if (!in) {
            close_io(&c);
            return EXTERIA_E_NOMEM;
        }
        for (;;) {
            int got, err;
            ERR_clear_error();
            if (in_len >= EXTERIA_HTTP_MAX_HEADERS + READ_STEP) {
                status = EXTERIA_E_LIMIT;
                break;
            }
            got = SSL_read(c.ssl, in + in_len, (int)(EXTERIA_HTTP_MAX_HEADERS + READ_STEP - in_len < READ_STEP ? EXTERIA_HTTP_MAX_HEADERS + READ_STEP - in_len : READ_STEP));
            if (got > 0) {
                in_len += (size_t)got;
                status = exteria_http_parse_head(in, in_len, 0, &parsed);
                if (status != EXTERIA_E_TRUNCATED) break;
                continue;
            }
            err = SSL_get_error(c.ssl, got);
            if (err == SSL_ERROR_WANT_READ) {
                status = fill(&c);
                if (status == EXTERIA_OK) continue;
                if (status == EXTERIA_E_EOF) status = EXTERIA_E_IO;
                break;
            }
            status = EXTERIA_E_IO;
            break;
        }
        if (status == EXTERIA_OK) {
            head->status = parsed.status;
            head->content_length = parsed.has_length ? (uint64_t)parsed.content_length : 0;
            memcpy(head->location, parsed.location, sizeof(head->location));
            /* only a 200 with a length is a body to keep: the size is checked before a byte reaches the sink, and a chunked or unframed
               reply cannot be bounded that way */
            if (parsed.status == 200) {
                if (parsed.chunked || !parsed.has_length) status = EXTERIA_E_UNSUPPORTED;
                else if (parsed.content_length > request->max_response) status = EXTERIA_E_LIMIT;
                else if (in_len - parsed.body_start > parsed.content_length) status = EXTERIA_E_MALFORMED;
                else {
                    remaining = parsed.content_length;
                    if (in_len > parsed.body_start) {
                        status = sink(sink_ctx, in + parsed.body_start, in_len - parsed.body_start);
                        remaining -= in_len - parsed.body_start;
                    }
                }
            }
        }
        exteria_wipe(in, in_len);
        free(in);
    }
    if (status != EXTERIA_OK || head->status != 200) {
        close_io(&c);
        return status;
    }
    while (remaining > 0) {
        size_t want = remaining < sizeof(buf) ? (size_t)remaining : sizeof(buf);
        int got, err;
        ERR_clear_error();
        got = SSL_read(c.ssl, buf, (int)want);
        if (got > 0) {
            status = sink(sink_ctx, buf, (size_t)got);
            if (status != EXTERIA_OK) break;
            remaining -= (uint64_t)got;
            continue;
        }
        err = SSL_get_error(c.ssl, got);
        if (err == SSL_ERROR_WANT_READ) {
            status = fill(&c);
            if (status == EXTERIA_OK) continue;
            if (status == EXTERIA_E_EOF) status = EXTERIA_E_IO;
            break;
        }
        /* a close before the whole length arrived is a cut file, not a short one */
        status = EXTERIA_E_IO;
        break;
    }
    close_io(&c);
    return status;
}

exteria_status exteria_https_post(const exteria_https_request *request, exteria_https_response *response) {
    return execute(request, response, "POST");
}

exteria_status exteria_https_get(const exteria_https_request *request, exteria_https_response *response) {
    if (request && request->body_len) {
        if (response) memset(response, 0, sizeof(*response));
        return EXTERIA_E_ARG;
    }
    return execute(request, response, "GET");
}

void exteria_https_response_free(exteria_https_response *response) {
    if (!response) return;
    if (response->body) {
        exteria_wipe(response->body, response->body_len);
        free(response->body);
    }
    memset(response, 0, sizeof(*response));
}

#define WS_FRAME_MAX (4u * 1024u * 1024u)

struct exteria_mt_ws {
    io stream;
    uint8_t header[10];
    size_t header_len;
    size_t remaining;
    int fragmented;
    int opcode;
    uint8_t ping[125];
    size_t ping_len;
    void (*on_empty)(unsigned tag);
    unsigned tag;
    int sent;
};

static exteria_status ws_write(io *c, const uint8_t *data, size_t len) {
    if (c->ssl) return tls_write(c, data, len);
    int left = time_left(c);
    return left ? exteria_mt_socket_write_all(&c->socket, data, len, left) : EXTERIA_E_TIMEOUT;
}

static exteria_status ws_read(io *c, uint8_t *out, size_t cap, size_t *got, int poll_only) {
    if (!c->ssl) {
        int left = poll_only ? 0 : time_left(c);
        if (!poll_only && !left) return EXTERIA_E_TIMEOUT;
        return exteria_mt_socket_read(&c->socket, out, cap, got, left);
    }
    for (;;) {
        ERR_clear_error();
        int n = SSL_read(c->ssl, out, (int)cap);
        int err = n > 0 ? SSL_ERROR_NONE : SSL_get_error(c->ssl, n);
        exteria_status status = flush(c);
        if (status != EXTERIA_OK) return status;
        if (n > 0) {
            *got = (size_t)n;
            return EXTERIA_OK;
        }
        if (err == SSL_ERROR_ZERO_RETURN) return EXTERIA_E_EOF;
        if (err != SSL_ERROR_WANT_READ) return EXTERIA_E_IO;
        status = fill_with_poll(c, poll_only);
        if (status != EXTERIA_OK) return status;
    }
}

static int header_has_token(const char *value, const char *token) {
    size_t n = strlen(token);
    while (*value) {
        const char *end = strchr(value, ',');
        if (!end) end = value + strlen(value);
        while (value < end && (*value == ' ' || *value == '\t')) ++value;
        const char *trim = end;
        while (trim > value && (trim[-1] == ' ' || trim[-1] == '\t')) --trim;
        if ((size_t)(trim - value) == n && !strncasecmp(value, token, n)) return 1;
        value = *end ? end + 1 : end;
    }
    return 0;
}

static exteria_status check_upgrade(char *head, const char *accept, unsigned *retry_after) {
    char *end = strstr(head, "\r\n");
    unsigned seen = 0;
    if (retry_after && end && !strncmp(head, "HTTP/1.1 429", 12) && (head[12] == ' ' || head[12] == '\r')) {
        for (const char *line = end + 2; *line != '\r'; line = end + 2) {
            end = strstr(line, "\r\n");
            if (!end) break;
            if (strncasecmp(line, "Retry-After:", 12)) continue;
            const char *p = line + 12;
            while (*p == ' ' || *p == '\t') ++p;
            unsigned delay = 0;
            while (*p >= '0' && *p <= '9') {
                if (delay < 300) delay = delay * 10 + (unsigned)(*p - '0');
                ++p;
            }
            if (p == end) *retry_after = delay > 300 ? 300 : delay;
            break;
        }
        return EXTERIA_E_RETRY;
    }
    if (!end || strncmp(head, "HTTP/1.1 101", 12) || (head[12] != ' ' && head[12] != '\r'))
        return EXTERIA_E_UNSUPPORTED;
    for (char *line = end + 2; *line != '\r'; line = end + 2) {
        end = strstr(line, "\r\n");
        if (!end) return EXTERIA_E_MALFORMED;
        *end = 0;
        char *value = strchr(line, ':');
        if (!value) return EXTERIA_E_MALFORMED;
        *value++ = 0;
        while (*value == ' ' || *value == '\t') ++value;
        char *last = end;
        while (last > value && (last[-1] == ' ' || last[-1] == '\t')) *--last = 0;
        unsigned field;
        int valid;
        if (!strcasecmp(line, "Upgrade")) {
            field = 1;
            valid = header_has_token(value, "websocket");
        } else if (!strcasecmp(line, "Connection")) {
            field = 2;
            valid = header_has_token(value, "upgrade");
        } else if (!strcasecmp(line, "Sec-WebSocket-Accept")) {
            field = 4;
            valid = !strcmp(value, accept);
        } else if (!strcasecmp(line, "Sec-WebSocket-Protocol")) {
            field = 8;
            valid = !strcmp(value, "binary");
        } else if (!strcasecmp(line, "Sec-WebSocket-Extensions")) {
            return EXTERIA_E_MALFORMED;
        } else {
            continue;
        }
        if (!valid || (seen & field)) return EXTERIA_E_MALFORMED;
        seen |= field;
    }
    return seen == 15 ? EXTERIA_OK : EXTERIA_E_MALFORMED;
}

exteria_status exteria_mt_socket_connect_ws(exteria_mt_socket *socket, const char *host, const char *address, uint16_t port,
                                          const char *roots, size_t roots_len, int timeout_ms) {
    if (!host) return EXTERIA_E_ARG;
    exteria_ws_endpoint endpoint = {
        .host = host, .address = address, .port = port, .tls_name = host, .roots = roots, .roots_len = roots_len
    };
    return exteria_mt_socket_upgrade(socket, &endpoint, timeout_ms, NULL);
}

exteria_status exteria_mt_socket_upgrade(exteria_mt_socket *socket, const exteria_ws_endpoint *endpoint,
                                         int timeout_ms, unsigned *retry_after) {
    static const char guid[] = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
    uint8_t nonce[16], digest[20];
    char key[25], input[sizeof(key) + sizeof(guid)], accept[29], head[4097];
    unsigned digest_len = 0;
    size_t len = 0;
    if (retry_after) *retry_after = 0;
    if (!socket || socket->fd >= 0 || !endpoint || !endpoint->host || !*endpoint->host ||
        strpbrk(endpoint->host, "\r\n \t") || !endpoint->port || timeout_ms <= 0 ||
        (endpoint->tls_name && (!*endpoint->tls_name || strpbrk(endpoint->tls_name, "\r\n \t"))) ||
        (!endpoint->tls_name && (endpoint->roots || endpoint->roots_len))) return EXTERIA_E_ARG;
    if (RAND_bytes(nonce, sizeof(nonce)) != 1) return EXTERIA_E_CRYPTO;
    EVP_EncodeBlock((unsigned char *)key, nonce, sizeof(nonce));
    snprintf(input, sizeof(input), "%s%s", key, guid);
    if (EVP_Digest(input, strlen(input), digest, &digest_len, EVP_sha1(), NULL) != 1 || digest_len != sizeof(digest))
        return EXTERIA_E_CRYPTO;
    EVP_EncodeBlock((unsigned char *)accept, digest, sizeof(digest));

    int n = snprintf(head, sizeof(head),
                     "GET /apiws HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                     "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Protocol: binary\r\n\r\n",
                     endpoint->host, key);
    if (n <= 0 || (size_t)n >= sizeof(head)) return EXTERIA_E_ARG;
    struct exteria_mt_ws *ws = calloc(1, sizeof(*ws));
    if (!ws) return EXTERIA_E_NOMEM;
    exteria_mt_socket_init(&ws->stream.socket);
    const char *address = endpoint->address ? endpoint->address : endpoint->host;
    exteria_status status;
    if (endpoint->tls_name) {
        exteria_https_request request = {
            .host = endpoint->tls_name, .connect_ip = address, .port = endpoint->port,
            .roots_pem = endpoint->roots, .roots_len = endpoint->roots_len, .timeout_ms = timeout_ms
        };
        status = open_tls(&request, 1, &ws->stream);
        ws->stream.request = NULL;
    } else {
        ws->stream.deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout_ms;
        status = exteria_mt_socket_connect(&ws->stream.socket, address, endpoint->port, timeout_ms);
    }
    if (status == EXTERIA_OK) status = ws_write(&ws->stream, (const uint8_t *)head, (size_t)n);
    if (status == EXTERIA_OK) {
        do {
            size_t got = 0;
            status = ws_read(&ws->stream, (uint8_t *)head + len, 1, &got, 0);
            if (status != EXTERIA_OK) break;
            if (head[len++] == 0) { status = EXTERIA_E_MALFORMED; break; }
            if (len >= 4 && !memcmp(head + len - 4, "\r\n\r\n", 4)) {
                head[len] = 0;
                status = check_upgrade(head, accept, retry_after);
                if (status == EXTERIA_OK) {
                    ws->on_empty = endpoint->on_empty;
                    ws->tag = endpoint->tag;
                    socket->ws = ws;
                    socket->fd = ws->stream.socket.fd;
                    return EXTERIA_OK;
                }
                break;
            }
        } while (len < sizeof(head) - 1);
    }
    exteria_mt_ws_close(ws);
    return status == EXTERIA_OK ? EXTERIA_E_LIMIT : status;
}

int exteria_mt_socket_pending(const exteria_mt_socket *socket) {
    return socket->ws && socket->ws->stream.ssl &&
        (SSL_pending(socket->ws->stream.ssl) || BIO_ctrl_pending(socket->ws->stream.rbio));
}

void exteria_mt_ws_close(struct exteria_mt_ws *ws) {
    if (ws->on_empty && ws->sent) ws->on_empty(ws->tag);
    close_io(&ws->stream);
    free(ws);
}

static exteria_status ws_write_frame(struct exteria_mt_ws *ws, uint8_t opcode, const uint8_t *data, size_t len) {
    uint8_t header[14], chunk[4096];
    size_t pos = 2;
    if (len > WS_FRAME_MAX) return EXTERIA_E_LIMIT;
    header[0] = (uint8_t)(0x80 | opcode);
    header[1] = (uint8_t)(0x80 | (len < 126 ? len : len <= 65535 ? 126 : 127));
    size_t length_bytes = len < 126 ? 0 : len <= 65535 ? 2 : 8;
    for (size_t i = length_bytes; i > 0; --i)
        header[pos++] = (uint8_t)((uint64_t)len >> ((i - 1) * 8));
    uint8_t *mask = header + pos;
    if (RAND_bytes(mask, 4) != 1) return EXTERIA_E_CRYPTO;
    exteria_status status = ws_write(&ws->stream, header, pos + 4);
    for (size_t offset = 0; status == EXTERIA_OK && offset < len;) {
        size_t n = len - offset < sizeof(chunk) ? len - offset : sizeof(chunk);
        for (size_t i = 0; i < n; ++i) chunk[i] = data[offset + i] ^ mask[(offset + i) & 3];
        status = ws_write(&ws->stream, chunk, n);
        offset += n;
    }
    return status;
}

exteria_status exteria_mt_ws_write(struct exteria_mt_ws *ws, const uint8_t *data, size_t len, int timeout_ms) {
    if (!len) return EXTERIA_OK;
    ws->sent = 1;
    ws->stream.deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout_ms;
    return ws_write_frame(ws, 2, data, len);
}

static exteria_status ws_header(struct exteria_mt_ws *ws, int poll_only) {
    size_t need = 2;
    for (;;) {
        if (ws->header_len >= 2) {
            size_t tag = ws->header[1] & 127u;
            need = tag < 126 ? 2 : tag == 126 ? 4 : 10;
            if (ws->header_len == need) break;
        }
        size_t got = 0;
        exteria_status status = ws_read(&ws->stream, ws->header + ws->header_len, need - ws->header_len, &got, poll_only);
        if (status != EXTERIA_OK) return status;
        ws->header_len += got;
    }
    const uint8_t *h = ws->header;
    int fin = h[0] & 128;
    int opcode = h[0] & 15;
    uint64_t len = h[1] & 127u;
    if ((h[0] & 0x70) || (h[1] & 128)) return EXTERIA_E_MALFORMED;
    if (need > 2) {
        len = 0;
        for (size_t i = 2; i < need; ++i) len = (len << 8) | h[i];
        if (len < (need == 4 ? 126u : 65536u)) return EXTERIA_E_MALFORMED;
    }
    if (len > WS_FRAME_MAX) return EXTERIA_E_LIMIT;
    ws->opcode = opcode;
    if (opcode >= 8) {
        if (!fin || len > 125 || opcode > 10 || (opcode == 8 && len == 1)) return EXTERIA_E_MALFORMED;
        if (opcode == 8) return EXTERIA_E_EOF;
        ws->ping_len = 0;
    } else {
        if (opcode != (ws->fragmented ? 0 : 2)) return EXTERIA_E_MALFORMED;
        ws->fragmented = !fin;
    }
    ws->remaining = (size_t)len;
    ws->header_len = 0;
    return EXTERIA_OK;
}

exteria_status exteria_mt_ws_read(struct exteria_mt_ws *ws, uint8_t *buf, size_t cap, size_t *got, int timeout_ms) {
    ws->stream.deadline = exteria_system_clock.monotonic_ms(NULL) + (uint64_t)timeout_ms;
    for (unsigned i = 0; i < 64; ++i) {
        if (!ws->remaining) {
            exteria_status status = ws_header(ws, !timeout_ms);
            if (status != EXTERIA_OK) return status;
        }
        if (ws->remaining) {
            uint8_t discard[125];
            uint8_t *dest = ws->opcode == 9 ? ws->ping + ws->ping_len : ws->opcode == 10 ? discard : buf;
            size_t want = ws->opcode >= 8 || cap > ws->remaining ? ws->remaining : cap;
            size_t count = 0;
            exteria_status status = ws_read(&ws->stream, dest, want, &count, !timeout_ms);
            if (status != EXTERIA_OK) return status;
            ws->remaining -= count;
            if (ws->opcode < 8) {
                ws->on_empty = NULL;
                *got = count;
                return EXTERIA_OK;
            }
            if (ws->opcode == 9) ws->ping_len += count;
        }
        if (ws->opcode == 9 && !ws->remaining) {
            uint64_t deadline = ws->stream.deadline;
            /* polling reads still need a small write window for the reply to a gateway ping */
            if (!timeout_ms) ws->stream.deadline = exteria_system_clock.monotonic_ms(NULL) + 100;
            exteria_status status = ws_write_frame(ws, 10, ws->ping, ws->ping_len);
            ws->stream.deadline = deadline;
            if (status != EXTERIA_OK) return status == EXTERIA_E_TIMEOUT ? EXTERIA_E_IO : status;
        }
    }
    return EXTERIA_E_LIMIT;
}
