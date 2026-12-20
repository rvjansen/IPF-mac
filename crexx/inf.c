#include "inf.h"
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include "platform.h"
#include "rxvmintp.h"
#include "rxvm.h"
#include "rxvmplugin_framework.h"
#include <pthread.h>
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void init_decimal(void) { CALL_PLUGIN_INITIALIZER(CREXX_STATIC_DECIMAL_PLUGIN_ID); }
#include "jit/rxvm_jit_auto.h"

extern const rxvm_forge_package_v1 rxforge_pkg_inf_reader, rxforge_pkg_boo_reader, rxforge_pkg_inf2ipf, rxforge_pkg_library;

struct inf_book {
    FILE *source;
    size_t *topics, *cells;
    int page;
    char *text;
    size_t used, allocated;
    int64_t *records;
    size_t count, capacity;
    int64_t value;
    int negative, digits, error;
};

/* A context-local writer receives SAY fragments, never process stdout. */
static int collect(int stream, const char *bytes, size_t length, void *userdata) {
    inf_book *b = userdata;
    if (stream != 1) return 0;
    for (size_t i = 0; i < length && !b->error; ++i) {
        char c = bytes[i];
        if (c >= '0' && c <= '9') {
            b->digits = 1;
            b->value = b->value * 10 + c - '0';
            if (b->value > UINT32_MAX) b->error = INF_INVALID;
        } else if (c == '-' && !b->digits && !b->negative) {
            b->negative = 1;
        } else if (c == ' ' || c == '\n' || c == '\r') {
            if (!b->digits) continue;
            if (b->count == b->capacity) {
                size_t cap = b->capacity ? b->capacity * 2 : 256;
                int64_t *p = realloc(b->records, cap * sizeof(*p));
                if (!p) { b->error = INF_LIMIT; break; }
                b->records = p;
                b->capacity = cap;
            }
            b->records[b->count++] = b->negative ? -b->value : b->value;
            b->digits = b->negative = 0;
            b->value = 0;
        } else b->error = INF_INVALID;
    }
    return b->error ? -1 : 0;
}

static int collect_lines(int stream, const char *bytes, size_t length, void *userdata) {
    inf_book *b = userdata;
    if (stream != 1 || !length) return 0;
    if (length > 64*1024*1024 - b->used) goto limit;
    if (b->used + length + 1 > b->allocated) {
        size_t cap = 2*(b->used + length + 4096);
        char *p = realloc(b->text, cap);
        if (!p) goto limit;
        b->text = p;
        b->allocated = cap;
    }
    memcpy(b->text + b->used, bytes, length);
    b->used += length;
    b->text[b->used] = 0;
    return 0;
limit:
    b->error = INF_LIMIT;
    return -1;
}

static int run_module(inf_book *b, const rxvm_forge_package_v1 *module, int argc, char **args) {
    const rxvm_forge_package_v1 *packages[] = { module, &rxforge_pkg_library };
    rxvm_context ctx;
    int rc = INF_RUNTIME;
    pthread_once(&once, init_decimal);
    rxinimod(&ctx);
    ctx.autoload_enabled = 0;
    for (size_t i = 0; i < sizeof(packages)/sizeof(*packages); i++) {
        const rxvm_forge_package_v1 *pkg = packages[i];
        size_t start = ctx.num_modules;
        if (rxldmodm(&ctx, (char *)pkg->rxbin_data, pkg->rxbin_size) <= 0 ||
            rxvm_register_forge_package_range(&ctx, pkg, start, ctx.num_modules)) goto done;
    }
    const rxvm_program_generation *generation = NULL;
    if (rxvm_program_generation_seal(&ctx, &generation) != RXVM_PROGRAM_OK ||
        rxldmodp(&ctx) == -1) goto done;
    ctx.active.output_writer = module == &rxforge_pkg_inf_reader ? collect : collect_lines;
    ctx.active.output_userdata = b;
    rc = rxvm_run(&ctx, argc, args);
done:
    rxfremod(&ctx);
    return b->error ? b->error : rc;
}

static int run_reader(inf_book *b, const char *path, int boo) {
    char *args[] = { (char *)path, NULL };
    return run_module(b, boo ? &rxforge_pkg_boo_reader : &rxforge_pkg_inf_reader, 1, args);
}

char *inf_export_project(int argc, char **args, int *status) {
    inf_book b = {0};
    int rc = run_module(&b, &rxforge_pkg_inf2ipf, argc, args);
    if (status) *status = rc;
    if (rc) { free(b.text); return NULL; }
    return b.text;
}

/* Index the variable-length records once. A zero operand (such as link
   destination zero) is data, not a cell terminator. */
static int index_book(inf_book *b) {
    const int64_t *r = b->records;
    if (b->count < 7 || b->digits || b->negative ||
        r[0] < 1 || r[0] > 65535 || r[2] < 0 || r[2] > 65535 ||
        r[4] < 0 || r[4] > 65535) return INF_INVALID;
    b->page = 850;
    if (r[6]) {
        unsigned char page[2];
        if (fseek(b->source, r[6]+8, SEEK_SET) || fread(page,1,2,b->source) != 2)
            return INF_INVALID;
        b->page = page[0] + 256 * page[1];
    }
    b->topics = calloc(r[0], sizeof(size_t));
    b->cells = calloc(r[2]+1, sizeof(size_t));
    if (!b->topics || !b->cells) return INF_LIMIT;
    size_t p = 7 + 2*r[4];
    for (int i = 0; i < r[0]; i++) {
        if (p+5 > b->count || r[p+4] < 0 || r[p+4] > 255) return INF_INVALID;
        b->topics[i] = p;
        size_t count = r[p+4];
        p += 5;
        if (p+count > b->count) return INF_INVALID;
        while (count--) {
            if (r[p] < 0 || r[p] >= r[2]) return INF_INVALID;
            p++;
        }
    }
    for (int i = 0; i < r[2]; i++) {
        b->cells[i] = p;
        while (p < b->count && r[p]) {
            int64_t op = r[p++];
            if (op < -11 || op > r[4]) return INF_INVALID;
            if (op == -7 || op == -8 || op == -11) p++;
        }
        if (p >= b->count) return INF_INVALID;
        p++;
    }
    return p == b->count ? INF_OK : INF_INVALID;
}

char *boo_read(const char *path, int *status) {
    inf_book b = {0};
    int rc = path ? run_reader(&b, path, 1) : INF_INVALID;
    if (status) *status = rc;
    if (rc) { free(b.text); return NULL; }
    return b.text;
}

inf_book *inf_open(const char *path, int *status) {
    inf_book *b = calloc(1, sizeof(*b));
    if (b && path) b->source = fopen(path, "rb");
    int rc = !b ? INF_LIMIT : !b->source ? INF_INVALID : run_reader(b, path, 0);
    if (!rc) rc = index_book(b);
    else if (rc != INF_INVALID && rc != INF_LIMIT) rc = INF_RUNTIME;
    if (status) *status = rc;
    if (rc) { inf_close(b); return NULL; }
    return b;
}

void inf_close(inf_book *b) {
    if (!b) return;
    if (b->source) fclose(b->source);
    free(b->topics);
    free(b->cells);
    free(b->text);
    free(b->records);
    free(b);
}

size_t inf_topic_count(const inf_book *b) { return b->records[0]; }

const int64_t *inf_records(const inf_book *b, size_t *count) {
    *count = b->count;
    return b->records;
}

int inf_code_page(const inf_book *b) { return b->page; }

static int append(inf_book *b, const char *s, size_t n) {
    size_t need = b->used + n + 1;
    if (need > 8000001) return 0;
    if (need > b->allocated) {
        char *p = realloc(b->text, need * 2 + 256);
        if (!p) return 0;
        b->text = p;
        b->allocated = need * 2 + 256;
    }
    memcpy(b->text+b->used, s, n);
    b->used += n;
    b->text[b->used] = 0;
    return 1;
}

static int append_span(inf_book *b, const int64_t *span) {
    char bytes[256];
    size_t len = span[1] - span[0];
    if (len >= sizeof(bytes) || fseek(b->source, span[0], SEEK_SET) ||
        fread(bytes, 1, len, b->source) != len) return 0;
    bytes[len] = 0;
    return append(b, bytes, strlen(bytes));
}

const char *inf_topic_title(inf_book *b, size_t index) {
    if (!b || index >= inf_topic_count(b)) return NULL;
    b->used = 0;
    if (!append_span(b, b->records + b->topics[index])) return NULL;
    if (!b->used) snprintf(b->text, b->allocated, "Topic %zu", index+1);
    return b->text;
}

/* Plain text clients join the same blocks as the rich viewer. An image
   contributes an empty block, so surrounding line breaks are preserved. */
static int flush_block(inf_book *b, size_t *start, int *blocks, int image) {
    size_t lo = *start, hi = b->used;
    while (lo < hi && (b->text[lo] == '\n' || b->text[lo] == '\r')) lo++;
    while (hi > lo && (b->text[hi-1] == '\n' || b->text[hi-1] == '\r')) hi--;
    b->used = *start;
    if (hi > lo) {
        if ((*blocks)++) {
            memmove(b->text+b->used+1, b->text+lo, hi-lo);
            b->text[b->used++] = '\n';
        } else memmove(b->text+b->used, b->text+lo, hi-lo);
        b->used += hi-lo;
    }
    if (image && (*blocks)++ && !append(b, "\n", 1)) return 0;
    *start = b->used;
    return append(b, "", 0);
}

const char *inf_topic_text(inf_book *b, size_t index) {
    if (!b || index >= inf_topic_count(b)) return NULL;
    const int64_t *topic = b->records + b->topics[index];
    int fixed = 0, pending = 0, blocks = 0, budget = 8000000;
    size_t start = 0;
    b->used = 0;
    for (int i = 0; i < topic[4]; i++) {
        int spacing = 1;
        const int64_t *p = b->records + b->cells[topic[5+i]];
        while (*p) {
            if (--budget <= 0) return NULL;
            int op = (int)*p++;
            switch (op) {
            case -1: case -4:
                spacing = 1;
                pending = 0;
                if (!append(b, "\n\n", op == -1 ? 2 : 1)) return NULL;
                break;
            case -2: case -6: break;
            case -3: if (!fixed) spacing = !spacing; break;
            case -5:
                if (!append(b, "  ", pending ? 2 : 1)) return NULL;
                pending = 0;
                break;
            case -7: case -8: p++; break;
            case -9: case -10: case -11:
                if (!flush_block(b, &start, &blocks, op == -11)) return NULL;
                if (op == -11) p++;
                else fixed = op == -9;
                pending = 0;
                break;
            default:
                if (pending && !append(b, " ", 1)) return NULL;
                if (!append_span(b, b->records + 7 + 2*(op-1))) return NULL;
                pending = spacing && !fixed;
            }
        }
    }
    return flush_block(b, &start, &blocks, 0) ? b->text : NULL;
}
