#include <arpa/inet.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <sys/socket.h>
#include <unistd.h>

#include <openssl/bio.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/ssl.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>

#include "exteria_https.h"
#include "exteria_mt_msg.h"
#include "exteria_mt_transport.h"
#include "exteria_tg_ws.h"
#include "test_util.h"

/* a TLS server on the loopback with certificates made here, so that every way a certificate can be wrong is a real handshake against the real client */

typedef enum behavior {
    BEHAVE_ANSWER,        /* reads the request and sends reply */
    BEHAVE_WEBSOCKET,
    BEHAVE_BAD_WEBSOCKET,
    BEHAVE_PROBE,
    BEHAVE_WRONG_NONCE,
    BEHAVE_EMPTY,
    BEHAVE_CLOSE,         /* closes the socket straight after accept */
    BEHAVE_GARBAGE,       /* completes the handshake and sends something that is not HTTP */
    BEHAVE_SILENT         /* completes the handshake and says nothing */
} behavior;

typedef struct server {
    int listen_fd;
    uint16_t port;
    pthread_t thread;
    X509 *cert;
    EVP_PKEY *key;
    int max_version;
    behavior behave;
    const uint8_t *reply;
    size_t reply_len;
    char request[4096];
    size_t request_len;
    int *claim;
    size_t first_peek;
    int handshake_ok;
    int masked_payload_ok;
    int relay;
    int plain;
} server;

static EVP_PKEY *make_key(void) {
    return EVP_EC_gen("P-256");
}

static X509 *make_cert(EVP_PKEY *subject_key, const char *cn, const char *san, X509 *issuer, EVP_PKEY *issuer_key, int is_ca, long from_sec, long to_sec,
                       long serial) {
    X509 *cert = X509_new();
    X509_NAME *name = X509_NAME_new();
    X509V3_CTX ctx;
    X509_EXTENSION *ext;
    X509_set_version(cert, 2);
    ASN1_INTEGER_set(X509_get_serialNumber(cert), serial);
    X509_gmtime_adj(X509_getm_notBefore(cert), from_sec);
    X509_gmtime_adj(X509_getm_notAfter(cert), to_sec);
    X509_set_pubkey(cert, subject_key);
    X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)cn, -1, -1, 0);
    X509_set_subject_name(cert, name);
    X509_set_issuer_name(cert, issuer ? X509_get_subject_name(issuer) : name);
    X509_NAME_free(name);
    X509V3_set_ctx_nodb(&ctx);
    X509V3_set_ctx(&ctx, issuer ? issuer : cert, cert, NULL, NULL, 0);
    ext = X509V3_EXT_conf_nid(NULL, &ctx, NID_basic_constraints, is_ca ? "critical,CA:TRUE" : "critical,CA:FALSE");
    X509_add_ext(cert, ext, -1);
    X509_EXTENSION_free(ext);
    if (is_ca) {
        ext = X509V3_EXT_conf_nid(NULL, &ctx, NID_key_usage, "critical,keyCertSign,cRLSign");
        X509_add_ext(cert, ext, -1);
        X509_EXTENSION_free(ext);
    }
    if (san) {
        ext = X509V3_EXT_conf_nid(NULL, &ctx, NID_subject_alt_name, san);
        X509_add_ext(cert, ext, -1);
        X509_EXTENSION_free(ext);
    }
    X509_sign(cert, issuer_key ? issuer_key : subject_key, EVP_sha256());
    return cert;
}

static char *pem_of(X509 *cert, size_t *len) {
    BIO *bio = BIO_new(BIO_s_mem());
    char *data, *copy;
    long n;
    PEM_write_bio_X509(bio, cert);
    n = BIO_get_mem_data(bio, &data);
    copy = (char *)malloc((size_t)n + 1);
    memcpy(copy, data, (size_t)n);
    copy[n] = 0;
    *len = (size_t)n;
    BIO_free(bio);
    return copy;
}

static int websocket_alpn(SSL *ssl, const unsigned char **out, unsigned char *out_len,
                          const unsigned char *in, unsigned int in_len, void *arg) {
    (void)ssl;
    (void)arg;
    if (in_len != 9 || memcmp(in, "\x08http/1.1", 9)) return SSL_TLSEXT_ERR_ALERT_FATAL;
    *out = in + 1;
    *out_len = 8;
    return SSL_TLSEXT_ERR_OK;
}

static int server_read(SSL *ssl, int fd, void *buf, size_t len) {
    return ssl ? SSL_read(ssl, buf, (int)len) : (int)recv(fd, buf, len, 0);
}

static int server_write(SSL *ssl, int fd, const void *buf, size_t len) {
    return ssl ? SSL_write(ssl, buf, (int)len) : (int)send(fd, buf, len, 0);
}

static int read_exact(SSL *ssl, int fd, uint8_t *buf, size_t len) {
    while (len) {
        int n = server_read(ssl, fd, buf, len);
        if (n <= 0) return 0;
        buf += n;
        len -= (size_t)n;
    }
    return 1;
}

/* expect a separate masked obfuscation header and req_pq_multi, then echo the nonce in resPQ */
static void serve_probe(server *s, int fd) {
    exteria_mt_transport t;
    exteria_mt_frame frame;
    exteria_writer packet, wire;
    exteria_mt_transport_init(&t);
    exteria_writer_init(&packet, 128);
    exteria_writer_init(&wire, 128);
    if (exteria_mt_transport_start_server(&t, NULL) != EXTERIA_OK) goto done;
    for (int i = 0; i < 2; ++i) {
        size_t len = i ? 44 : 64;
        uint8_t head[6], buf[64];
        if (!read_exact(NULL, fd, head, 6) || head[0] != 0x82 || head[1] != (0x80 | len) ||
            !read_exact(NULL, fd, buf, len)) goto done;
        for (size_t j = 0; j < len; ++j) buf[j] ^= head[2 + j % 4];
        if (exteria_mt_transport_feed(&t, buf, len) != EXTERIA_OK) goto done;
    }
    if (t.obf.dc_id != -2 || t.kind != EXTERIA_MT_INTERMEDIATE ||
        exteria_mt_transport_next(&t, &frame) != EXTERIA_OK || frame.len != 40 ||
        exteria_get_u32le(frame.data + 20) != 0xbe7e8ef1u) goto done;
    s->masked_payload_ok = 1;
    uint8_t body[56] = {0};
    exteria_put_u32le(body, 0x05162463u);
    memcpy(body + 4, frame.data + 24, 16);
    if (s->behave == BEHAVE_WRONG_NONCE) body[4] ^= 1;
    if (exteria_mt_plain_wrap(1, body, sizeof(body), &packet) != EXTERIA_OK ||
        exteria_mt_transport_wrap(&t, packet.data, packet.len, 0, &wire) != EXTERIA_OK) goto done;
    uint8_t first[] = {0x82, 1, wire.data[0], 0x82, (uint8_t)(wire.len - 1)};
    if (server_write(NULL, fd, first, sizeof(first)) == (int)sizeof(first))
        server_write(NULL, fd, wire.data + 1, wire.len - 1);
done:
    exteria_writer_free(&packet);
    exteria_writer_free(&wire);
    exteria_mt_transport_free(&t);
}

static void serve_websocket(server *s, SSL *ssl, int fd) {
    const char *key = strstr(s->request, "\r\nSec-WebSocket-Key: ");
    if (ssl) {
        const char *name = SSL_get_servername(ssl, TLSEXT_NAMETYPE_host_name);
        const unsigned char *alpn;
        unsigned int alpn_len;
        SSL_get0_alpn_selected(ssl, &alpn, &alpn_len);
        if (!name || strcmp(name, "localhost") || alpn_len != 8 || memcmp(alpn, "http/1.1", 8)) return;
    }
    if (!key || strncmp(s->request, "GET /apiws HTTP/1.1\r\n", sizeof("GET /apiws HTTP/1.1\r\n") - 1) ||
        !strstr(s->request, s->relay ? "\r\nHost: kws2.localhost\r\n" : "\r\nHost: localhost\r\n") ||
        !strstr(s->request, "\r\nSec-WebSocket-Protocol: binary\r\n") || strstr(s->request, "\r\nOrigin:")) return;
    char input[64], accept[29], response[256];
    uint8_t digest[20];
    unsigned digest_len = 0;
    snprintf(input, sizeof(input), "%.24s258EAFA5-E914-47DA-95CA-C5AB0DC85B11", key + sizeof("\r\nSec-WebSocket-Key: ") - 1);
    if (EVP_Digest(input, strlen(input), digest, &digest_len, EVP_sha1(), NULL) != 1 || digest_len != sizeof(digest)) return;
    EVP_EncodeBlock((unsigned char *)accept, digest, sizeof(digest));
    if (s->behave == BEHAVE_BAD_WEBSOCKET) accept[0] = accept[0] == 'A' ? 'B' : 'A';
    int len = snprintf(response, sizeof(response),
                       "HTTP/1.1 101 Switching Protocols\r\nConnection: keep-alive, Upgrade\r\n"
                       "Upgrade: websocket\r\nSec-WebSocket-Accept: %s\r\nSec-WebSocket-Protocol: binary\r\n\r\n", accept);
    if (server_write(ssl, fd, response, (size_t)len) != len || s->behave == BEHAVE_BAD_WEBSOCKET) return;
    if (s->behave == BEHAVE_PROBE || s->behave == BEHAVE_WRONG_NONCE) {
        serve_probe(s, fd);
        return;
    }
    uint8_t frame[9];
    if (!read_exact(ssl, fd, frame, sizeof(frame))) return;
    s->masked_payload_ok = frame[0] == 0x82 && frame[1] == 0x83 &&
        (frame[6] ^ frame[2]) == 'a' && (frame[7] ^ frame[3]) == 'b' && (frame[8] ^ frame[4]) == 'c';
    if (s->behave == BEHAVE_EMPTY) return;
    const uint8_t frames[] = {0x02, 2, 'a', 'b', 0x89, 1, '!'};
    if (server_write(ssl, fd, frames, 1) != 1) return;
    if (server_write(ssl, fd, frames + 1, sizeof(frames) - 1) != (int)sizeof(frames) - 1) return;
    uint8_t pong[7];
    if (!read_exact(ssl, fd, pong, sizeof(pong))) return;
    if (pong[0] != 0x8a || pong[1] != 0x81 || (pong[6] ^ pong[2]) != '!') return;
    const uint8_t tail[] = {0x80, 1, 'c', 0x82, 0x80};
    if (server_write(ssl, fd, tail, sizeof(tail)) != (int)sizeof(tail)) return;
    if (ssl) SSL_shutdown(ssl);
}

static void *serve(void *arg) {
    server *s = (server *)arg;
    struct sockaddr_in peer;
    socklen_t plen = sizeof(peer);
    int fd = accept(s->listen_fd, (struct sockaddr *)&peer, &plen);
    SSL_CTX *ctx;
    SSL *ssl = NULL;
    if (fd < 0) return NULL;
    if (s->behave == BEHAVE_CLOSE) {
        close(fd);
        return NULL;
    }
    {
        struct pollfd p = {fd, POLLIN, 0};
        uint8_t peek[4096];
        ssize_t n;
        if (poll(&p, 1, 5000) > 0) {
            n = recv(fd, peek, sizeof(peek), MSG_PEEK);
            s->first_peek = n > 0 ? (size_t)n : 0;
        }
    }
    ctx = SSL_CTX_new(TLS_server_method());
    /* the losing client closes before the server can send TLS 1.3 tickets */
    if (s->claim && SSL_CTX_set_num_tickets(ctx, 0) != 1) abort();
    SSL_CTX_set_security_level(ctx, 0);
    SSL_CTX_set_min_proto_version(ctx, TLS1_VERSION);
    SSL_CTX_set_max_proto_version(ctx, s->max_version);
    SSL_CTX_use_certificate(ctx, s->cert);
    SSL_CTX_use_PrivateKey(ctx, s->key);
    if (s->behave == BEHAVE_WEBSOCKET || s->behave == BEHAVE_BAD_WEBSOCKET)
        SSL_CTX_set_alpn_select_cb(ctx, websocket_alpn, NULL);
    if (!s->plain) {
        ssl = SSL_new(ctx);
        SSL_set_fd(ssl, fd);
    }
    if (s->plain || SSL_accept(ssl) == 1) {
        /* whatever the server does next, the request is read first: a socket closed on unread data answers with a reset that eats the reply */
        size_t n = 0, header_end = 0, want = 0;
        s->handshake_ok = 1;
        for (;;) {
            int got = server_read(ssl, fd, s->request + n, sizeof(s->request) - 1 - n);
            char *e, *cl;
            if (got <= 0) break;
            n += (size_t)got;
            s->request[n] = 0;
            e = strstr(s->request, "\r\n\r\n");
            if (e && !header_end) {
                header_end = (size_t)(e - s->request) + 4;
                cl = strstr(s->request, "Content-Length: ");
                want = header_end + (cl ? (size_t)atoi(cl + 16) : 0);
            }
            if (header_end && n >= want) break;
        }
        s->request_len = n;
        if (s->behave == BEHAVE_ANSWER && n) {
            size_t sent = 0;
            while (sent < s->reply_len) {
                size_t part = s->reply_len - sent < 16000 ? s->reply_len - sent : 16000;
                int w = server_write(ssl, fd, s->reply + sent, part);
                if (w <= 0) break;
                sent += (size_t)w;
            }
            if (ssl) SSL_shutdown(ssl);
        } else if (s->behave == BEHAVE_WEBSOCKET || s->behave == BEHAVE_BAD_WEBSOCKET || s->plain) {
            serve_websocket(s, ssl, fd);
        } else if (s->behave == BEHAVE_GARBAGE) {
            SSL_write(ssl, "SSH-2.0-not-http\r\n", 18);
            SSL_shutdown(ssl);
        } else {
            struct pollfd p = {fd, POLLIN, 0};
            (void)poll(&p, 1, 1500);
        }
    }
    SSL_free(ssl);
    SSL_CTX_free(ctx);
    close(fd);
    return NULL;
}

static void server_start(server *s, X509 *cert, EVP_PKEY *key, behavior behave, const uint8_t *reply, size_t reply_len) {
    struct sockaddr_in a;
    socklen_t len = sizeof(a);
    int one = 1;
    memset(s, 0, sizeof(*s));
    s->cert = cert;
    s->key = key;
    s->behave = behave;
    s->reply = reply;
    s->reply_len = reply_len;
    s->max_version = TLS1_3_VERSION;
    s->listen_fd = socket(AF_INET, SOCK_STREAM, 0);
    setsockopt(s->listen_fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    bind(s->listen_fd, (struct sockaddr *)&a, sizeof(a));
    listen(s->listen_fd, 4);
    getsockname(s->listen_fd, (struct sockaddr *)&a, &len);
    s->port = ntohs(a.sin_port);
}

static void server_run(server *s) {
    pthread_create(&s->thread, NULL, serve, s);
}

static void server_stop(server *s) {
    pthread_join(s->thread, NULL);
    close(s->listen_fd);
}

typedef struct pki {
    EVP_PKEY *ca_key, *leaf_key, *other_ca_key;
    X509 *ca, *leaf, *wrong_name, *expired, *foreign, *self_signed, *other_ca;
    char *roots;
    size_t roots_len;
    char *other_roots;
    size_t other_roots_len;
} pki;

static void pki_make(pki *p) {
    X509 *other_leaf;
    memset(p, 0, sizeof(*p));
    p->ca_key = make_key();
    p->leaf_key = make_key();
    p->other_ca_key = make_key();
    p->ca = make_cert(p->ca_key, "Test Root", NULL, NULL, p->ca_key, 1, -3600, 86400L * 365, 1);
    p->other_ca = make_cert(p->other_ca_key, "Other Root", NULL, NULL, p->other_ca_key, 1, -3600, 86400L * 365, 2);
    p->leaf = make_cert(p->leaf_key, "api.test.invalid", "DNS:api.test.invalid", p->ca, p->ca_key, 0, -3600, 86400L * 30, 10);
    p->wrong_name = make_cert(p->leaf_key, "other.test.invalid", "DNS:other.test.invalid", p->ca, p->ca_key, 0, -3600, 86400L * 30, 11);
    p->expired = make_cert(p->leaf_key, "api.test.invalid", "DNS:api.test.invalid", p->ca, p->ca_key, 0, -86400L * 30, -86400L, 12);
    p->foreign = make_cert(p->leaf_key, "api.test.invalid", "DNS:api.test.invalid", p->other_ca, p->other_ca_key, 0, -3600, 86400L * 30, 13);
    p->self_signed = make_cert(p->leaf_key, "api.test.invalid", "DNS:api.test.invalid", NULL, p->leaf_key, 0, -3600, 86400L * 30, 14);
    (void)other_leaf;
    p->roots = pem_of(p->ca, &p->roots_len);
    p->other_roots = pem_of(p->other_ca, &p->other_roots_len);
}

static void pki_free(pki *p) {
    X509_free(p->ca);
    X509_free(p->leaf);
    X509_free(p->wrong_name);
    X509_free(p->expired);
    X509_free(p->foreign);
    X509_free(p->self_signed);
    X509_free(p->other_ca);
    EVP_PKEY_free(p->ca_key);
    EVP_PKEY_free(p->leaf_key);
    EVP_PKEY_free(p->other_ca_key);
    free(p->roots);
    free(p->other_roots);
}

static exteria_status post(const pki *p, server *s, const char *host, int split, int timeout, exteria_https_response *response, const char *roots,
                           size_t roots_len) {
    static const char *const headers[] = {"Content-Type: application/json; charset=UTF-8", "User-Agent: test/1", NULL};
    exteria_https_request r;
    memset(&r, 0, sizeof(r));
    r.host = host;
    r.connect_ip = "127.0.0.1";
    r.port = s->port;
    r.path = "/v0a4471/reg";
    r.headers = headers;
    r.body = (const uint8_t *)"{\"a\":1}";
    r.body_len = 7;
    r.roots_pem = roots ? roots : p->roots;
    r.roots_len = roots ? roots_len : p->roots_len;
    r.post_claim = s->claim;
    r.split_hello = split;
    r.timeout_ms = timeout;
    return exteria_https_post(&r, response);
}

static const char ok_reply[] = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n\r\n{\"ok\":true}";

typedef struct registration_call {
    pki *keys;
    server endpoint;
    int mode;
    exteria_status status;
    exteria_https_response response;
} registration_call;

static void *send_registration(void *arg) {
    registration_call *call = arg;
    call->status = post(call->keys, &call->endpoint, "api.test.invalid", call->mode, 3000, &call->response, NULL, 0);
    return NULL;
}

static void parallel_registration(pki *p) {
    for (int bad = 0; bad <= 1; ++bad) {
        registration_call calls[2] = {0};
        pthread_t threads[2];
        int claim = 0;
        for (int i = 0; i < 2; ++i) {
            registration_call *call = &calls[i];
            call->keys = p;
            call->mode = i ? EXTERIA_HELLO_RECORD : 0;
            server_start(&call->endpoint, bad && !i ? p->wrong_name : p->leaf, p->leaf_key, BEHAVE_ANSWER,
                         (const uint8_t *)ok_reply, strlen(ok_reply));
            call->endpoint.claim = &claim;
            server_run(&call->endpoint);
            if (pthread_create(&threads[i], NULL, send_registration, call)) abort();
        }
        int sent = 0;
        for (int i = 0; i < 2; ++i) {
            registration_call *call = &calls[i];
            CHECK_EQ_INT(pthread_join(threads[i], NULL), 0);
            server_stop(&call->endpoint);
            sent += call->response.request_started;
            CHECK_EQ_INT(call->endpoint.request_len != 0, call->response.request_started);
            CHECK_EQ_INT(call->status, call->response.request_started ? EXTERIA_OK :
                         (bad && !i ? EXTERIA_E_SECURITY : EXTERIA_E_STATE));
            exteria_https_response_free(&call->response);
        }
        CHECK_EQ_INT(sent, 1);
    }
}

static void a_good_exchange(pki *p) {
    server s;
    exteria_https_response r;
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_OK);
    server_stop(&s);
    CHECK_EQ_INT(r.status, 200);
    CHECK_EQ_INT(r.body_len, 11);
    CHECK_MEM(r.body, "{\"ok\":true}", 11);
    CHECK(strstr(s.request, "POST /v0a4471/reg HTTP/1.1\r\n") == s.request);
    CHECK(strstr(s.request, "\r\nHost: api.test.invalid\r\n") != NULL);
    CHECK(strstr(s.request, "\r\nContent-Type: application/json; charset=UTF-8\r\n") != NULL);
    CHECK(strstr(s.request, "\r\nContent-Length: 7\r\n") != NULL);
    CHECK(strstr(s.request, "\r\nConnection: close\r\n") != NULL);
    CHECK(strstr(s.request, "\r\n\r\n{\"a\":1}") != NULL);
    CHECK(s.first_peek > 100);
    exteria_https_response_free(&r);
    CHECK(r.body == NULL);
}

static int cancelled_call(void *ctx) {
    return *(int *)ctx;
}

static void get_and_conditional(pki *p) {
    static const char answer[]="HTTP/1.1 304 Not Modified\r\nContent-Length: 0\r\nCache-Control: max-age=3600\r\nETag: \"tile\"\r\n\r\n";
    static const char *const headers[]={"User-Agent: Exteria/test", "If-None-Match: \"tile\"", NULL};
    server s;
    server_start(&s,p->leaf,p->leaf_key,BEHAVE_ANSWER,(const uint8_t *)answer,strlen(answer));
    server_run(&s);
    exteria_https_request request;
    exteria_https_response response;
    memset(&request,0,sizeof(request));
    request.host="api.test.invalid";request.connect_ip="127.0.0.1";request.port=s.port;
    request.path="/0/0/0.png";request.headers=headers;
    request.roots_pem=p->roots;request.roots_len=p->roots_len;request.timeout_ms=5000;
    CHECK_EQ_INT(exteria_https_get(&request,&response),EXTERIA_OK);
    server_stop(&s);
    CHECK_EQ_INT(response.status,304);
    CHECK_EQ_INT(response.body_len,0);
    CHECK(strstr(s.request,"GET /0/0/0.png HTTP/1.1\r\n")==s.request);
    CHECK(strstr(s.request,"If-None-Match: \"tile\"\r\n")!=NULL);
    CHECK(strstr(response.headers,"Cache-Control: max-age=3600\r\n")!=NULL);
    CHECK(strstr(response.headers,"ETag: \"tile\"\r\n")!=NULL);
    exteria_https_response_free(&response);
    int cancelled=1;
    request.is_cancelled=cancelled_call;request.cancel_ctx=&cancelled;
    CHECK_EQ_INT(exteria_https_get(&request,&response),EXTERIA_E_TIMEOUT);
    CHECK(response.body==NULL && response.status==0);
    request.body=(const uint8_t *)"x";request.body_len=1;
    CHECK_EQ_INT(exteria_https_get(&request,&response),EXTERIA_E_ARG);
}

/* a reply bigger than the default is refused, and read whole when the caller asks for room; the ask itself is bounded */
static void large_reply(pki *p) {
    static const size_t BODY = 300000;
    char head[96];
    size_t head_len = (size_t)snprintf(head, sizeof(head), "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\n\r\n", BODY);
    uint8_t *reply = (uint8_t *)malloc(head_len + BODY);
    server s;
    exteria_https_response r;
    exteria_https_request request;
    CHECK(reply != NULL);
    if (!reply) return;
    memcpy(reply, head, head_len);
    memset(reply + head_len, 'x', BODY);
    memset(&request, 0, sizeof(request));
    request.host = "api.test.invalid";
    request.connect_ip = "127.0.0.1";
    request.path = "/page";
    request.roots_pem = p->roots;
    request.roots_len = p->roots_len;
    request.timeout_ms = 5000;
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, reply, head_len + BODY);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get(&request, &r), EXTERIA_E_LIMIT);
    CHECK(r.body == NULL);
    server_stop(&s);
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, reply, head_len + BODY);
    server_run(&s);
    request.port = s.port;
    request.max_response = 1024u * 1024u;
    CHECK_EQ_INT(exteria_https_get(&request, &r), EXTERIA_OK);
    CHECK_EQ_INT(r.status, 200);
    CHECK_EQ_INT(r.body_len, BODY);
    exteria_https_response_free(&r);
    server_stop(&s);
    request.max_response = EXTERIA_HTTPS_MAX_RESPONSE_LIMIT + 1;
    CHECK_EQ_INT(exteria_https_get(&request, &r), EXTERIA_E_ARG);
    free(reply);
}

typedef struct sink_state { size_t total; uint32_t sum; size_t stop_after; } sink_state;

static exteria_status take_piece(void *ctx, const uint8_t *data, size_t len) {
    sink_state *st = (sink_state *)ctx;
    size_t i;
    for (i = 0; i < len; ++i) st->sum = st->sum * 31u + data[i];
    st->total += len;
    return st->stop_after && st->total >= st->stop_after ? EXTERIA_E_STORAGE : EXTERIA_OK;
}

/* a file past the buffered limit goes to the sink piece by piece; redirects and refusals come back as a head with no body read */
static void streamed_file(pki *p) {
    static const size_t BODY = 200000;
    char head[96];
    size_t head_len = (size_t)snprintf(head, sizeof(head), "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\n\r\n", BODY);
    static const char moved[] = "HTTP/1.1 302 Found\r\nLocation: https://cdn.test.invalid/file.ipa?sig=1\r\nContent-Length: 0\r\n\r\n";
    static const char chunked[] = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nwiki\r\n0\r\n\r\n";
    static const char unframed[] = "HTTP/1.0 200 OK\r\n\r\nuntil the close";
    uint8_t *reply = (uint8_t *)malloc(head_len + BODY), *cut = (uint8_t *)malloc(head_len + BODY / 2);
    uint32_t expect = 0;
    size_t i;
    server s;
    exteria_https_request request;
    exteria_https_head answer;
    sink_state st;
    CHECK(reply != NULL && cut != NULL);
    if (!reply || !cut) return;
    memcpy(reply, head, head_len);
    for (i = 0; i < BODY; ++i) {
        reply[head_len + i] = (uint8_t)(i * 7u + 3u);
        expect = expect * 31u + reply[head_len + i];
    }
    memcpy(cut, reply, head_len + BODY / 2);
    memset(&request, 0, sizeof(request));
    request.host = "api.test.invalid";
    request.connect_ip = "127.0.0.1";
    request.path = "/file.ipa";
    request.roots_pem = p->roots;
    request.roots_len = p->roots_len;
    request.timeout_ms = 5000;
    request.max_response = BODY;

    memset(&st, 0, sizeof(st));
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, reply, head_len + BODY);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_OK);
    CHECK_EQ_INT(answer.status, 200);
    CHECK_EQ_INT(answer.content_length, BODY);
    CHECK_EQ_INT(st.total, BODY);
    CHECK_EQ_INT(st.sum, expect);
    server_stop(&s);

    /* a length over the cap is refused before any byte reaches the sink */
    memset(&st, 0, sizeof(st));
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, reply, head_len + BODY);
    server_run(&s);
    request.port = s.port;
    request.max_response = BODY - 1;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_LIMIT);
    CHECK_EQ_INT(st.total, 0);
    server_stop(&s);
    request.max_response = BODY;

    /* the sink ends the transfer with its own status */
    memset(&st, 0, sizeof(st));
    st.stop_after = 1000;
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, reply, head_len + BODY);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_STORAGE);
    CHECK(st.total < BODY);
    server_stop(&s);

    /* a close before the stated length is a cut file */
    memset(&st, 0, sizeof(st));
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, cut, head_len + BODY / 2);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_IO);
    CHECK_EQ_INT(st.total, BODY / 2);
    server_stop(&s);

    memset(&st, 0, sizeof(st));
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)moved, sizeof(moved) - 1);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_OK);
    CHECK_EQ_INT(answer.status, 302);
    CHECK(!strcmp(answer.location, "https://cdn.test.invalid/file.ipa?sig=1"));
    CHECK_EQ_INT(st.total, 0);
    server_stop(&s);

    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)chunked, sizeof(chunked) - 1);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_UNSUPPORTED);
    server_stop(&s);
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)unframed, sizeof(unframed) - 1);
    server_run(&s);
    request.port = s.port;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_UNSUPPORTED);
    server_stop(&s);

    /* a chain that does not lead to the roots stops before the request leaves */
    server_start(&s, p->foreign, p->leaf_key, BEHAVE_ANSWER, reply, head_len + BODY);
    server_run(&s);
    request.port = s.port;
    memset(&st, 0, sizeof(st));
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_SECURITY);
    CHECK_EQ_INT(st.total, 0);
    server_stop(&s);

    request.max_response = 0;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, take_piece, &st), EXTERIA_E_ARG);
    request.max_response = BODY;
    CHECK_EQ_INT(exteria_https_get_stream(&request, &answer, NULL, &st), EXTERIA_E_ARG);
    CHECK_EQ_INT(exteria_https_get_stream(NULL, &answer, take_piece, &st), EXTERIA_E_ARG);
    free(reply);
    free(cut);
}

static void statuses_and_framing(pki *p) {
    static const char not_found[] = "HTTP/1.1 404 Not Found\r\nContent-Length: 3\r\n\r\nnop";
    static const char chunked[] = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nwiki\r\n5\r\npedia\r\n0\r\n\r\n";
    static const char to_close[] = "HTTP/1.0 200 OK\r\n\r\nuntil the close";
    static const char cut[] = "HTTP/1.1 200 OK\r\nContent-Length: 50\r\n\r\nshort";
    server s;
    exteria_https_response r;
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)not_found, strlen(not_found));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_OK);
    server_stop(&s);
    CHECK_EQ_INT(r.status, 404);
    CHECK_EQ_INT(r.body_len, 3);
    exteria_https_response_free(&r);

    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)chunked, strlen(chunked));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_OK);
    server_stop(&s);
    CHECK_EQ_INT(r.body_len, 9);
    CHECK_MEM(r.body, "wikipedia", 9);
    exteria_https_response_free(&r);

    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)to_close, strlen(to_close));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_OK);
    server_stop(&s);
    CHECK_EQ_INT(r.body_len, strlen("until the close"));
    exteria_https_response_free(&r);

    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)cut, strlen(cut));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_IO);
    server_stop(&s);
    CHECK(r.body == NULL);
}

static void certificates_that_must_be_refused(pki *p) {
    server s;
    exteria_https_response r;
    /* the right certificate asked for under another name */
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "evil.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK(r.body == NULL);
    CHECK_EQ_INT(s.request_len, 0);
    /* a certificate made for another name */
    server_start(&s, p->wrong_name, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    /* expired */
    server_start(&s, p->expired, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    /* signed by a root the request does not trust */
    server_start(&s, p->foreign, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    /* the good certificate, but only the other root is trusted */
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, p->other_roots, p->other_roots_len), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    /* a certificate that vouches for itself */
    server_start(&s, p->self_signed, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    /* a server that only speaks TLS 1.1 */
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    s.max_version = TLS1_1_VERSION;
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    /* TLS 1.2 is enough */
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    s.max_version = TLS1_2_VERSION;
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_OK);
    server_stop(&s);
    exteria_https_response_free(&r);
}

static void broken_servers(pki *p) {
    static const char huge_head[] = "HTTP/1.1 200 OK\r\nContent-Length: 300000\r\n\r\n";
    server s;
    exteria_https_response r;
    uint8_t *huge;
    size_t head = strlen(huge_head);
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_CLOSE, NULL, 0);
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_IO);
    CHECK(!r.request_started);
    server_stop(&s);
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_GARBAGE, NULL, 0);
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_MALFORMED);
    server_stop(&s);
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_SILENT, NULL, 0);
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 400, &r, NULL, 0), EXTERIA_E_TIMEOUT);
    CHECK(r.request_started);
    server_stop(&s);
    huge = (uint8_t *)malloc(head + 300000);
    memcpy(huge, huge_head, head);
    memset(huge + head, 'x', 300000);
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, huge, head + 300000);
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 0, 5000, &r, NULL, 0), EXTERIA_E_LIMIT);
    server_stop(&s);
    free(huge);
    /* nothing listens there */
    {
        exteria_https_request q;
        memset(&q, 0, sizeof(q));
        q.host = "api.test.invalid";
        q.connect_ip = "127.0.0.1";
        q.port = 1;
        q.path = "/x";
        q.roots_pem = p->roots;
        q.roots_len = p->roots_len;
        /* windows retries a refused loopback connect for a little over two seconds */
        q.timeout_ms = 5000;
        CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_IO);
    }
}

static void split_hello(pki *p) {
    server s;
    exteria_https_response r;
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", 1, 5000, &r, NULL, 0), EXTERIA_OK);
    server_stop(&s);
    CHECK_EQ_INT(r.status, 200);
    /* the first thing that reached the server was a piece of a few bytes, not the whole hello */
    CHECK(s.first_peek > 0 && s.first_peek <= 24);
    exteria_https_response_free(&r);
    /* the byebyedpi cuts of the hello inside the SNI: the server still reads one handshake out of the two records and the three segments, and the exchange completes */
    for (int mode = EXTERIA_HELLO_RECORD; mode <= EXTERIA_HELLO_RECORD_MIDDLE; ++mode) {
        server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
        server_run(&s);
        CHECK_EQ_INT(post(p, &s, "api.test.invalid", mode, 5000, &r, NULL, 0), EXTERIA_OK);
        server_stop(&s);
        CHECK_EQ_INT(r.status, 200);
        CHECK_EQ_INT(r.body_len, 11);
        exteria_https_response_free(&r);
    }
    /* the name is still checked on a cut hello: a certificate for another host is refused before a request byte is sent */
    server_start(&s, p->wrong_name, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)ok_reply, strlen(ok_reply));
    server_run(&s);
    CHECK_EQ_INT(post(p, &s, "api.test.invalid", EXTERIA_HELLO_RECORD, 5000, &r, NULL, 0), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(s.request_len, 0);
    exteria_https_response_free(&r);
}

static void bad_requests(pki *p) {
    exteria_https_request q;
    exteria_https_response r;
    static const char *const bad_header[] = {"X: a\r\nInjected: 1", NULL};
    static const char *const no_colon[] = {"nonsense", NULL};
    memset(&q, 0, sizeof(q));
    q.host = "api.test.invalid";
    q.port = 443;
    q.path = "/x";
    q.roots_pem = p->roots;
    q.roots_len = p->roots_len;
    q.timeout_ms = 1000;
    q.headers = bad_header;
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.headers = no_colon;
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.headers = NULL;
    q.roots_pem = NULL;
    q.roots_len = 0;
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.roots_pem = "not a certificate";
    q.roots_len = 17;
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.roots_pem = p->roots;
    q.roots_len = p->roots_len;
    q.host = "";
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.host = "a b";
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.host = "api.test.invalid";
    q.path = "x";
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.path = "/x\r\nHost: evil";
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.path = "/x";
    q.port = 0;
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    q.port = 443;
    q.timeout_ms = 0;
    CHECK_EQ_INT(exteria_https_post(&q, &r), EXTERIA_E_ARG);
    CHECK_EQ_INT(exteria_https_post(NULL, &r), EXTERIA_E_ARG);
    exteria_https_response_free(NULL);
}

static unsigned empty_tag;
static void empty_connection(unsigned tag) {
    empty_tag = tag;
}

static void websocket_exchange(pki *p) {
    EVP_PKEY *key = p->leaf_key;
    X509 *leaf = make_cert(key, "localhost", "DNS:localhost", p->ca, p->ca_key, 0, -3600, 3600, 21);
    for (int mode = 0; mode < 3; ++mode) for (int bad = 0; bad <= 1; ++bad) {
        server s;
        exteria_mt_socket socket;
        exteria_mt_socket_init(&socket);
        server_start(&s, leaf, key, bad ? BEHAVE_BAD_WEBSOCKET : BEHAVE_WEBSOCKET, NULL, 0);
        s.relay = mode != 0;
        s.plain = mode == 2;
        server_run(&s);
        exteria_ws_endpoint e = {
            .host = "kws2.localhost", .address = "127.0.0.1", .port = s.port,
            .tls_name = s.plain ? NULL : "localhost", .roots = s.plain ? NULL : p->roots,
            .roots_len = s.plain ? 0 : p->roots_len, .on_empty = empty_connection, .tag = 3
        };
        exteria_status status = s.relay ? exteria_mt_socket_upgrade(&socket, &e, 3000, NULL) :
            exteria_mt_socket_connect_ws(&socket, "localhost", "127.0.0.1", s.port, p->roots, p->roots_len, 3000);
        CHECK_EQ_INT(status, bad ? EXTERIA_E_MALFORMED : EXTERIA_OK);
        if (status == EXTERIA_OK) {
            uint8_t out[1];
            size_t got;
            if (s.plain) CHECK_EQ_INT(exteria_mt_socket_pending(&socket), 0);
            CHECK_EQ_INT(exteria_mt_socket_write_all(&socket, (const uint8_t *)"abc", 3, 3000), EXTERIA_OK);
            for (size_t i = 0; i < 3; ++i) {
                CHECK_EQ_INT(exteria_mt_socket_read(&socket, out, sizeof(out), &got, 3000), EXTERIA_OK);
                CHECK_EQ_INT(got, 1);
                CHECK_EQ_INT(out[0], "abc"[i]);
            }
            CHECK_EQ_INT(exteria_mt_socket_read(&socket, out, sizeof(out), &got, 3000), EXTERIA_E_MALFORMED);
        }
        exteria_mt_socket_close(&socket);
        CHECK_EQ_INT(socket.fd, -1);
        server_stop(&s);
        if (!bad) CHECK(s.masked_payload_ok);
        CHECK_EQ_INT(empty_tag, 0);
    }
    X509_free(leaf);
}

static void relay_checks(pki *p) {
    server s;
    exteria_mt_socket socket;
    exteria_mt_socket_init(&socket);
    exteria_ws_endpoint e = {
        .host = "kws2.localhost", .address = "127.0.0.1", .port = 80, .on_empty = empty_connection, .tag = 7
    };
    e.roots = p->roots;
    e.roots_len = p->roots_len;
    CHECK_EQ_INT(exteria_mt_socket_upgrade(&socket, &e, 1000, NULL), EXTERIA_E_ARG);
    e.tls_name = "localhost";
    server_start(&s, p->leaf, p->leaf_key, BEHAVE_WEBSOCKET, NULL, 0);
    server_run(&s);
    e.port = s.port;
    CHECK_EQ_INT(exteria_mt_socket_upgrade(&socket, &e, 3000, NULL), EXTERIA_E_SECURITY);
    server_stop(&s);
    CHECK_EQ_INT(socket.fd, -1);
    e.tls_name = e.roots = NULL;
    e.roots_len = 0;
    const char *replies[] = {
        "HTTP/1.1 429 Slow down\r\nretry-after: 67\r\n\r\n",
        "HTTP/1.1 429 Slow down\r\nFoo: x\r\nRetry-After: 9999999999999\r\n\r\n",
        "HTTP/1.1 429 Slow down\r\nRetry-After: -3\r\n\r\n"
    };
    const unsigned expected[] = {67, 300, 0};
    for (size_t i = 0; i < 3; ++i) {
        unsigned delay = 99;
        server_start(&s, p->leaf, p->leaf_key, BEHAVE_ANSWER, (const uint8_t *)replies[i], strlen(replies[i]));
        s.plain = 1;
        server_run(&s);
        e.port = s.port;
        CHECK_EQ_INT(exteria_mt_socket_upgrade(&socket, &e, 3000, &delay), EXTERIA_E_RETRY);
        CHECK_EQ_INT(delay, expected[i]);
        CHECK_EQ_INT(socket.fd, -1);
        server_stop(&s);
    }
    const behavior cases[] = {BEHAVE_PROBE, BEHAVE_WRONG_NONCE, BEHAVE_EMPTY};
    for (size_t i = 0; i < 3; ++i) {
        server_start(&s, p->leaf, p->leaf_key, cases[i], NULL, 0);
        s.plain = s.relay = 1;
        server_run(&s);
        e.port = s.port;
        CHECK_EQ_INT(exteria_mt_socket_upgrade(&socket, &e, 3000, NULL), EXTERIA_OK);
        if (cases[i] == BEHAVE_EMPTY) {
            uint8_t b;
            size_t got;
            CHECK_EQ_INT(exteria_mt_socket_write_all(&socket, (const uint8_t *)"abc", 3, 3000), EXTERIA_OK);
            CHECK_EQ_INT(exteria_mt_socket_read(&socket, &b, 1, &got, 3000), EXTERIA_E_EOF);
        } else {
            CHECK_EQ_INT(exteria_tg_ws_probe(&socket, -2, 3000), i ? EXTERIA_E_MALFORMED : EXTERIA_OK);
        }
        exteria_mt_socket_close(&socket);
        server_stop(&s);
        CHECK(s.masked_payload_ok);
        CHECK_EQ_INT(empty_tag, cases[i] == BEHAVE_EMPTY ? 7 : 0);
    }
}

int main(void) {
    pki p;
    pki_make(&p);
    a_good_exchange(&p);
    parallel_registration(&p);
    websocket_exchange(&p);
    relay_checks(&p);
    statuses_and_framing(&p);
    large_reply(&p);
    streamed_file(&p);
    get_and_conditional(&p);
    certificates_that_must_be_refused(&p);
    broken_servers(&p);
    split_hello(&p);
    bad_requests(&p);
    pki_free(&p);
    return test_finish("test_shiro_https");
}
