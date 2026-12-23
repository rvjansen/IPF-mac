#ifndef _WIN32
#define _GNU_SOURCE
#include <iconv.h>
#include <unistd.h>
#else
#include <windows.h>
#include <direct.h>
#define strcasecmp _stricmp
#endif
#include "project.h"
#include <stdarg.h>
#include <zlib.h>

#include "inf.h"
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include "platform.h"
#include "rxvmintp.h"
#include "rxvm.h"
#include "rxvmplugin_framework.h"
#ifndef _WIN32
#include <pthread.h>
static pthread_once_t once = PTHREAD_ONCE_INIT;
#endif
static void init_decimal(void) { CALL_PLUGIN_INITIALIZER(CREXX_STATIC_DECIMAL_PLUGIN_ID); }
#include "jit/rxvm_jit_auto.h"

extern const rxvm_forge_package_v1 rxforge_pkg_inf_reader, rxforge_pkg_markdown_reader,
    rxforge_pkg_boo_reader, rxforge_pkg_inf2ipf, rxforge_pkg_library;

extern const rxvm_forge_package_v1 rxforge_pkg_inf_layout, rxforge_pkg_boo_layout,
    rxforge_pkg_classlib, rxforge_pkg_bitmap, rxforge_pkg_pdf_reader, rxforge_pkg_djvu_reader;

typedef struct { char **v; int n, cap, error; size_t bytes; } fields;
typedef struct { fields entries; int offset, refs; } djvu_dictionary;
#ifdef _WIN32
typedef SRWLOCK djvu_lock;
#define lock_dict(b) AcquireSRWLockExclusive(&(b)->lock)
#define unlock_dict(b) ReleaseSRWLockExclusive(&(b)->lock)
#else
typedef pthread_mutex_t djvu_lock;
#define lock_dict(b) pthread_mutex_lock(&(b)->lock)
#define unlock_dict(b) pthread_mutex_unlock(&(b)->lock)
#endif
struct inf_book {
    inf_bookmark *bookmarks;
    size_t bookmark_count;
    struct djvu_canvas *canvas;
    djvu_dictionary *dictionary;
    djvu_lock lock;
    char *path, *layout, *title, *markdown;
    int boo, pdf, djvu;
    size_t total;
    inf_page *pages;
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

/* Decode the hex stream incrementally. In particular a 24-bit image can
   exceed the text stream limit in hex, even when the BMP fits easily. */
static int collect_pixels(int stream, const char *bytes, size_t length, void *userdata) {
    inf_book *b = userdata;
    if (stream != 1 || b->error) return b->error ? -1 : 0;
    if (length > 128*1024*1024 || b->used + length/2 + 1 > 64*1024*1024) goto limit;
    if (b->used + length/2 + 1 > b->allocated) {
        size_t cap = 2*(b->used + length/2 + 4096);
        char *data = realloc(b->text,cap);
        if (!data) goto limit;
        b->text = data;
        b->allocated = cap;
    }
    for (size_t i=0; i<length; i++) {
        char c = bytes[i];
        if (c=='\n' || c=='\r') continue;
        int x;
        if (c>='0' && c<='9') x = c-'0';
        else if (c>='A' && c<='F') x = c-'A'+10;
        else { b->error = INF_INVALID; return -1; }
        if (b->digits) b->text[b->used++] = (char)(b->value | x);
        else b->value = x<<4;
        b->digits ^= 1;
    }
    return 0;
limit:
    b->error = INF_LIMIT;
    return -1;
}

static int collect_djvu(int, const char *, size_t, void *);

static int run_module(inf_book *b, const rxvm_forge_package_v1 *module, int argc, char **args) {
    const rxvm_forge_package_v1 *packages[] = { module, &rxforge_pkg_library, &rxforge_pkg_classlib };
    rxvm_context ctx;
    int rc = INF_RUNTIME;
#ifdef _WIN32
    static LONG ready;
    if (InterlockedCompareExchange(&ready, 1, 0) == 0) {
        init_decimal();
        InterlockedExchange(&ready, 2);
    } else while (InterlockedCompareExchange(&ready, 2, 2) != 2) Sleep(0);
#else
    pthread_once(&once, init_decimal);
#endif
    rxinimod(&ctx);
    ctx.autoload_enabled = 0;
    for (size_t i = 0; i < (module == &rxforge_pkg_boo_layout ? 3 : 2); i++) {
        const rxvm_forge_package_v1 *pkg = packages[i];
#ifdef INF_BYTECODE
        if (rxldmodm(&ctx, (char *)pkg->rxbin_data, pkg->rxbin_size) <= 0) goto done;
#else
        size_t start = ctx.num_modules;
        if (rxldmodm(&ctx, (char *)pkg->rxbin_data, pkg->rxbin_size) <= 0 ||
            rxvm_register_forge_package_range(&ctx, pkg, start, ctx.num_modules)) goto done;
#endif
    }
    const rxvm_program_generation *generation = NULL;
    if (rxvm_program_generation_seal(&ctx, &generation) != RXVM_PROGRAM_OK ||
        rxldmodp(&ctx) == -1) goto done;
    ctx.active.output_writer = module == &rxforge_pkg_inf_reader ? collect : collect_lines;
    if (module == &rxforge_pkg_bitmap) ctx.active.output_writer = collect_pixels;
    if (b->canvas) ctx.active.output_writer = collect_djvu;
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

static char *inf_export_project(int argc, char **args, int *status) {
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
            if (op < -12 || op > r[4]) return INF_INVALID;
            if (op == -7 || op == -8 || op == -11 || op == -12) p++;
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

/* Native text codecs provide the legacy code pages on each platform.
   HSP input spans never exceed 255 bytes. */
static char *convert(int page, const char *input, int to_utf8) {
    if (!page || page == 65001 || !*input) return strdup(input);
#ifdef _WIN32
    UINT from = to_utf8 ? page : CP_UTF8, to = to_utf8 ? CP_UTF8 : page;
    int n = MultiByteToWideChar(from, 0, input, -1, NULL, 0);
    WCHAR *wide = n ? malloc(n*sizeof(*wide)) : NULL;
    if (!wide) return NULL;
    MultiByteToWideChar(from, 0, input, -1, wide, n);
    n = WideCharToMultiByte(to, 0, wide, -1, NULL, 0, NULL, NULL);
    char *out = n ? malloc(n) : NULL;
    if (out) WideCharToMultiByte(to, 0, wide, -1, out, n, NULL, NULL);
    free(wide);
    return out;
#else
    char cp[20];
    snprintf(cp, sizeof cp, "CP%d", page);
    iconv_t cd = iconv_open(to_utf8 ? "UTF-8" : cp, to_utf8 ? cp : "UTF-8");
    if (cd == (iconv_t)-1) return NULL;
    size_t len = strlen(input), room = len*4+8;
    char *out = malloc(room+1), *p = out, *src = (char *)input;
    if (out && iconv(cd, &src, &len, &p, &room) == (size_t)-1) {
        free(out);
        out = NULL;
    } else if (out) *p = 0;
    iconv_close(cd);
    return out;
#endif
}

static void push(fields *a, char *owned) {
    if (!owned || a->error) goto fail;
    a->bytes += strlen(owned)+1;
    if (a->bytes > 64*1024*1024) goto fail;
    if (a->n == a->cap) {
        int cap = a->cap ? 2*a->cap : 256;
        char **v = realloc(a->v, (cap+1)*sizeof(*v));
        if (!v) goto fail;
        a->v = v;
        a->cap = cap;
    }
    a->v[a->n++] = owned;
    a->v[a->n] = NULL;
    return;
fail:
    a->error = INF_LIMIT;
    free(owned);
}
static void substring(fields *a, const char *p, size_t n) {
    char *value = malloc(n+1);
    if (value) {
        memcpy(value,p,n);
        value[n] = 0;
    }
    push(a,value);
}
static void field(fields *a, const char *format, ...) {
    char buf[128];
    va_list ap;
    va_start(ap, format);
    int n = vsnprintf(buf, sizeof buf, format, ap);
    va_end(ap);
    push(a, n >= 0 && (size_t)n < sizeof buf ? strdup(buf) : NULL);
}
static void clear_fields(fields *a) {
    for (int i=0; i<a->n; i++) free(a->v[i]);
    free(a->v);
}
static char *read_span(const inf_book *b, size_t lo, size_t hi, int layout) {
    char buf[256];
    if (hi-lo >= sizeof buf || fseek(b->source, lo, SEEK_SET) ||
        fread(buf, 1, hi-lo, b->source) != hi-lo) return NULL;
    buf[hi-lo] = 0;
    if (layout && (b->page == 850 || b->page == 437)) {
        const char *hex = "0123456789ABCDEF";
        size_t n = strlen(buf);
        char *out = malloc(2*n+1);
        if (!out) return NULL;
        for (size_t i=0; i<n; i++) {
            unsigned char byte = buf[i];
            out[2*i] = hex[byte>>4];
            out[2*i+1] = hex[byte&15];
        }
        out[2*n] = 0;
        return out;
    }
    return convert(b->page, buf, 1);
}
static char *numbers(const int64_t *p, size_t n) {
    char *buf = malloc(12*n+1), *dest = buf;
    if (!buf) return NULL;
    while (n--) dest += sprintf(dest, "%lld ", (long long)*p++);
    *dest = 0;
    return buf;
}
static int layout_fields(inf_book *b, fields *a) {
    const int64_t *r = b->records;
    field(a, "%d %d %d", (int)r[0], (int)r[4], b->page);
    push(a, read_span(b,107,155,1));
    for (int i=0; i<r[4]; i++)
        push(a, read_span(b,r[7+2*i],r[8+2*i],1));
    for (int i=0; i<r[0]; i++) {
        const int64_t *t = r+b->topics[i];
        char *ids = numbers(t+5,t[4]);
        if (!ids) return INF_LIMIT;
        char *desc = malloc(strlen(ids)+32);
        if (desc) sprintf(desc,"%d %d %s",(int)t[3],(int)t[2],ids);
        free(ids);
        push(a, desc);
        push(a, read_span(b,t[0],t[1],1));
    }
    for (int i=0; i<r[2]; i++) {
        size_t end = i+1 < r[2] ? b->cells[i+1] : b->count;
        push(a, numbers(r+b->cells[i],end-b->cells[i]-1));
    }
    return a->error;
}

/* Index the layout stream in place. Continuation rows start with >.
   Pointers to titles and blocks remain valid until inf_close. */
static char *advance(char *p, size_t count) {
    while (count-- && *p) {
        p++;
        while ((*p & 0xc0) == 0x80) p++;
    }
    return p;
}
static void *grow(const void *p, size_t n, size_t size) {
    if (n && (n & (n-1))) return (void *)p;
    return realloc((void *)p,(n ? 2*n : 1)*size);
}
/* DjVu strings are hex-encoded UTF-8 so that line breaks and control
   characters cannot introduce layout records. Decode in place. */
static int decode_text(char *s) {
    char *dst = s;
    for (; *s; s+=2) {
        if (!s[1]) return 0;
        int byte = (s[0] <= '9' ? s[0]-'0' : s[0]-'A'+10)*16
                 + (s[1] <= '9' ? s[1]-'0' : s[1]-'A'+10);
        *dst++ = byte < 32 && byte != 9 ? '\n' : byte;
    }
    *dst = 0;
    return 1;
}

static int parse_layout(inf_book *b) {
    char *s = b->layout;
    inf_page *page = NULL;
    inf_block *block = NULL;
    while (s && *s) {
        char *end = strchr(s,'\n');
        if (!end) return INF_INVALID;
        *end++ = 0;
        char tag = *s++;
        if (tag == 'D') b->title = s;
        else if (tag == 'T') {
            if (b->total >= 65535) return INF_LIMIT;
            inf_page *pages = grow(b->pages,b->total,sizeof(*pages));
            if (!pages) return INF_LIMIT;
            b->pages = pages;
            page = &pages[b->total++];
            *page = (inf_page){0};
            int n = 0;
            if (sscanf(s,"%d %d%n",&page->level,&page->hidden,&n)!=2 || s[n]!=' ') return INF_INVALID;
            page->title = s+n+1;
            block = NULL;
        } else if (!page) return INF_INVALID;
        else if (tag == 'N' && (b->djvu || b->pdf)) {
            int level,number,n;
            if (sscanf(s,"%d %d %n",&level,&number,&n)!=2 || number<1 ||
                (size_t)number>b->total || !decode_text(s+n)) return INF_INVALID;
            inf_bookmark *items = grow(b->bookmarks,b->bookmark_count,sizeof(*items));
            if (!items) return INF_LIMIT;
            b->bookmarks = items;
            items[b->bookmark_count++] = (inf_bookmark){s+n,level,(size_t)number-1};
        }
        else if (tag == 'J' && b->djvu && s[0] && s[1]==' ') {
            page->partial = s[0]=='1';
            page->drawing = s+2;
        }
        else if (tag == 'G') page->drawing = s;
        else if (tag == 'A') {
            int *a = grow(page->automatic,page->auto_count,sizeof(int));
            if (!a) return INF_LIMIT;
            page->automatic = a;
            a[page->auto_count++] = atoi(s);
        } else if (tag == 'B' || tag == 'M' || (b->markdown && tag == 'R')) {
            if (b->markdown) {
                const char **styles = grow(page->markdown_styles,page->block_count,sizeof(*styles));
                if (!styles) return INF_LIMIT;
                page->markdown_styles = styles;
                styles[page->block_count] = s;
            }
            inf_block *blocks = grow(page->blocks,page->block_count,sizeof(*blocks));
            if (!blocks) return INF_LIMIT;
            page->blocks = blocks;
            block = &blocks[page->block_count++];
            *block = (inf_block){.image=-1,.text=""};
            if (tag == 'M') {
                char *fit;
                block->image = strtoll(s,&fit,10);
                block->image_fit = !strcmp(fit," 1");
            } else {
                if (tag == 'R') {
                    char *tab = strchr(s,'\t');
                    if (!tab) return INF_INVALID;
                    *tab = 0;
                    block->fixed = !strncmp(s,"code",4);
                    block->text = tab+1;
                } else {
                    if (strlen(s)<4 || s[1]!=' ' || s[3]!=' ') return INF_INVALID;
                    block->fixed = s[0]=='1';
                    block->reflow = s[2]=='1';
                    block->text = s+4;
                }
                char *out = end-1;
                while (*end == '>' || (b->markdown && *end == '+')) {
                    char separator = *end == '+' ? ' ' : '\n';
                    char *next = strchr(++end,'\n');
                    if (!next) return INF_INVALID;
                    *out++ = separator;
                    memmove(out,end,next-end);
                    out += next-end;
                    end = next+1;
                }
                *out = 0;
                if (b->djvu && !decode_text(s+4)) return INF_INVALID;
            }
        } else if (block && (tag == 'L' || tag == 'F')) {
            inf_span *spans = grow(block->spans,block->span_count,sizeof(*spans));
            if (!spans) return INF_LIMIT;
            block->spans = spans;
            inf_span *span = &spans[block->span_count++];
            *span = (inf_span){.target=-1};
            if (tag == 'F') span->code = (unsigned char)*s++;
            size_t lo, len;
            if (sscanf(s,"%d %zu %zu",tag=='F'?&span->traits:&span->target,&lo,&len)!=3) return INF_INVALID;
            char *first = advance((char *)block->text,lo);
            span->start = first-block->text;
            span->length = advance(first,len)-first;
        } else return INF_INVALID;
        s = end;
    }
    if (!b->title || !b->total || (!b->markdown && !b->boo && !b->pdf && !b->djvu && b->total != (size_t)b->records[0])) return INF_INVALID;
    for (size_t i=0; i<b->total; i++) {
        page = &b->pages[i];
        size_t len = 1;
        for (size_t j=0; j<page->block_count; j++) len += strlen(page->blocks[j].text)+1;
        char *p = malloc(len);
        if (!p) return INF_LIMIT;
        page->text = p;
        for (size_t j=0; j<page->block_count; j++) {
            if (j) *p++ = '\n';
            const inf_block *part = &page->blocks[j];
            for (size_t k=0; k<part->span_count; k++)
                if (!part->spans[k].code && (size_t)part->spans[k].target >= b->total) return INF_INVALID;
            size_t size = strlen(part->text);
            memcpy(p,part->text,size);
            p += size;
        }
        *p = 0;
    }
    return INF_OK;
}

/* PDF structure and text operators live in pdf_reader. The host supplies
   bounded random access and zlib, never the image streams or font files. */
static int pdf_stream(FILE *file, fields *a, size_t offset, size_t size, int flate) {
    if (!size || size > 8*1024*1024 || fseek(file,(long)offset,SEEK_SET)) return INF_LIMIT;
    unsigned char *data = malloc(size);
    if (!data) return INF_LIMIT;
    if (fread(data,1,size,file) != size) { free(data); return INF_INVALID; }
    if (flate) {
        uLongf len = 8*1024*1024;
        unsigned char *out = malloc(len);
        if (!out) { free(data); return INF_LIMIT; }
        int z = uncompress(out,&len,data,size);
        free(data);
        if (z != Z_OK) { free(out); return z==Z_BUF_ERROR ? INF_LIMIT : INF_INVALID; }
        data = out;
        size = len;
    }
    const char *digits = "0123456789ABCDEF";
    char *hex = malloc(2*size+1);
    if (!hex) { free(data); return INF_LIMIT; }
    for (size_t i=0; i<size; i++) {
        hex[2*i] = digits[data[i]>>4];
        hex[2*i+1] = digits[data[i]&15];
    }
    hex[2*size] = 0;
    free(data);
    push(a,hex);
    return a->error;
}

static int pdf_fields(inf_book *b, fields *a) {
    char *path[] = {b->path,NULL};
    inf_book index = {0};
    int rc = run_module(&index,&rxforge_pkg_pdf_reader,1,path);
    if (!rc && !index.text) rc = INF_INVALID;
    field(a,"text");
    for (char *p=index.text; !rc && *p;) {
        char *end = strchr(p,'\n');
        if (!end) { rc=INF_INVALID; break; }
        *end = 0;
        size_t offset, size;
        int flate;
        if (*p == 'P' || *p == 'N') push(a,strdup(p));
        else if (sscanf(p,"S %zu %zu %d",&offset,&size,&flate)==3)
            rc = pdf_stream(b->source,a,offset,size,flate);
        else rc = INF_INVALID;
        p = end+1;
    }
    free(index.text);
    return rc;
}

/* Keep the exact source for lossless Markdown export. Feed bounded lines
   to the reader so Markdown content never becomes a VM command line. */
static int markdown_fields(inf_book *b, fields *a) {
    if (fseek(b->source,0,SEEK_END)) return INF_IO;
    long size = ftell(b->source);
    if (size < 0 || size > 16*1024*1024) return INF_LIMIT;
    rewind(b->source);
    b->markdown = malloc(size+1);
    if (!b->markdown) return INF_LIMIT;
    if (fread(b->markdown,1,size,b->source) != (size_t)size) return INF_IO;
    if (memchr(b->markdown,0,size)) return INF_INVALID;
    b->markdown[size] = 0;
    b->page = 65001;
    const char *name = strrchr(b->path,'/');
    name = name ? name+1 : b->path;
#ifdef _WIN32
    if (strrchr(name,92)) name = strrchr(name,92)+1;
#endif
    push(a,strdup(strpbrk(name,"\r\n") ? "Markdown" : name));
    const char *p = b->markdown;
    if (!strncmp(p,"\xef\xbb\xbf",3)) p += 3;
    while (*p && !a->error) {
        size_t len = strcspn(p,"\r\n");
        if (len > 1024*1024 || a->n >= 500000) return INF_LIMIT;
        substring(a,p,len);
        p += len;
        if (*p == '\r') p++;
        if (*p == '\n') p++;
    }
    return a->error;
}

inf_book *inf_open(const char *path, int *status) {
    inf_book *b = calloc(1,sizeof(*b));
    fields a = {0};
    inf_book layout = {0};
    int rc = INF_LIMIT;
    if (!b || !path || !(b->path = strdup(path))) goto done;
    b->source = fopen(path,"rb");
    if (!b->source) { rc=INF_INVALID; goto done; }
    const char *suffix = strrchr(path,'.');
    b->boo = suffix && !strcasecmp(suffix,".boo");
    b->pdf = suffix && !strcasecmp(suffix,".pdf");
    b->djvu = suffix && (!strcasecmp(suffix,".djvu") || !strcasecmp(suffix,".djv"));
    if (b->djvu) {
#ifdef _WIN32
        InitializeSRWLock(&b->lock);
#else
        if (pthread_mutex_init(&b->lock,NULL)) { b->djvu = 0; goto done; }
#endif
        if (fseek(b->source,0,SEEK_END) || ftell(b->source)>256*1024*1024) goto done;
        push(&a,strdup(path));
        rc = a.error;
    } else if (suffix && (!strcasecmp(suffix,".md") || !strcasecmp(suffix,".markdown"))) {
        rc = markdown_fields(b,&a);
    } else if (b->pdf) {
        if (fseek(b->source,0,SEEK_END) || ftell(b->source)>1024*1024*1024) goto done;
        rc = pdf_fields(b,&a);
    } else if (b->boo) {
        b->page = 500;
        if (fseek(b->source,0,SEEK_END) || ftell(b->source)>256*1024*1024) goto done;
        char *data = boo_read(path,&rc);
        if (!data) goto done;
        char *next;
        for (char *line=data; *line; line=next+1) {
            next = strchr(line,'\n');
            if (!next) { rc=INF_INVALID; break; }
            *next = 0;
            push(&a,strdup(line));
        }
        free(data);
    } else {
        rc = run_reader(b,path,0);
        if (!rc) rc = index_book(b);
        if (!rc) rc = layout_fields(b,&a);
    }
    if (!rc) rc = a.error;
    const rxvm_forge_package_v1 *renderer = &rxforge_pkg_inf_layout;
    if (b->markdown) renderer = &rxforge_pkg_markdown_reader;
    if (b->boo) renderer = &rxforge_pkg_boo_layout;
    if (b->djvu) renderer = &rxforge_pkg_djvu_reader;
    if (b->pdf) renderer = &rxforge_pkg_pdf_reader;
    if (!rc) rc = run_module(&layout,renderer,a.n,a.v);
    b->layout = layout.text;
    if (!rc) rc = parse_layout(b);
    if (!rc && (b->pdf || b->djvu)) {
        char *base = strrchr(b->path,'/');
        b->title = base ? base+1 : b->path;
#ifdef _WIN32
        base = strrchr(b->title,92);
        if (base) b->title = base+1;
#endif
    }
done:
    clear_fields(&a);
    if (!rc && (!b || !b->total)) rc = INF_INVALID;
    if (status) *status = rc;
    if (rc) { inf_close(b); return NULL; }
    return b;
}

// One reference for the book cache and one for each active decode.
// Call under the book lock, or after all decodes finish at close.
static void release_dictionary(djvu_dictionary *d) {
    if (d && !--d->refs) {
        clear_fields(&d->entries);
        free(d);
    }
}

void inf_free(void *buffer) { free(buffer); }

void inf_close(inf_book *b) {
    if (!b) return;
    if (b->source) fclose(b->source);
    for (size_t i=0; i<b->total; i++) {
        inf_page *p = &b->pages[i];
        for (size_t j=0; j<p->block_count; j++) free((void *)p->blocks[j].spans);
        free(p->markdown_styles);
        free((void *)p->automatic);
        free((void *)p->blocks);
        free((void *)p->text);
    }
    release_dictionary(b->dictionary);
#ifndef _WIN32
    if (b->djvu) pthread_mutex_destroy(&b->lock);
#endif
    free(b->bookmarks);
    free(b->pages);
    free(b->markdown);
    free(b->layout);
    free(b->path);
    free(b->topics);
    free(b->cells);
    free(b->text);
    free(b->records);
    free(b);
}

const char *inf_title(const inf_book *b) { return b->title; }
const inf_bookmark *inf_bookmarks(const inf_book *b,size_t *count) {
    *count = b->bookmark_count;
    return b->bookmarks;
}
int inf_is_djvu(const inf_book *b) { return b->djvu; }
int inf_is_pdf(const inf_book *b) { return b->pdf; }
int inf_is_markdown(const inf_book *b) { return b->markdown != NULL; }
int inf_is_boo(const inf_book *b) { return b->boo; }
size_t inf_topic_count(const inf_book *b) { return b->total; }
int inf_code_page(const inf_book *b) { return b->page; }
const inf_page *inf_get_page(const inf_book *b,size_t i) {
    return b && i<b->total ? &b->pages[i] : NULL;
}
const int64_t *inf_records(const inf_book *b, size_t *count) {
    *count = b->count;
    return b->records;
}
static const char *legacy(inf_book *b,const char *text) {
    free(b->text);
    b->text = convert(b->boo ? 0 : b->page,text,0);
    return b->text;
}
const char *inf_topic_title(inf_book *b,size_t i) {
    const inf_page *page = inf_get_page(b,i);
    return page ? legacy(b,page->title) : NULL;
}
const char *inf_topic_text(inf_book *b,size_t i) {
    const inf_page *page = inf_get_page(b,i);
    return page ? legacy(b,page->text) : NULL;
}

char *inf_search(const inf_book *b, const char *query) {
    if (!b || !query) return NULL;
    if (!*query) return strdup("");
    char **args = calloc(3+2*b->total,sizeof(*args));
    if (!args) return NULL;
    args[0] = "find";
    args[1] = (char *)query;
    for (size_t i=0; i<b->total; i++) {
        args[2+2*i] = (char *)b->pages[i].title;
        args[3+2*i] = (char *)b->pages[i].text;
    }
    inf_book result = {0};
    int rc = run_module(&result,&rxforge_pkg_inf_layout,2+2*b->total,args);
    free(args);
    if (rc) { free(result.text); return NULL; }
    return result.text ? result.text : strdup("");
}

unsigned char *inf_bitmap(const inf_book *b,uint32_t offset,size_t *length) {
    *length = 0;
    if (!b || b->markdown || b->boo || b->pdf || b->djvu) return NULL;
    char value[16];
    snprintf(value,sizeof value,"%u",offset);
    char *args[] = { b->path,value,NULL };
    inf_book result = {0};
    if (run_module(&result,&rxforge_pkg_bitmap,2,args) || !result.text) {
        free(result.text);
        return NULL;
    }
    if (result.digits || result.used<26) { free(result.text); return NULL; }
    *length = result.used;
    return (unsigned char *)result.text;
}

#ifndef INF_BYTECODE
extern const rxvm_forge_package_v1 rxforge_pkg_md2ipf;

/* Use the same decoded sections and block styles as the Markdown viewer. */
static char *markdown_project(const inf_book *book,void *context,int *status) {
    fields a = {0};
    inf_book out = {0};
    for (size_t i=0; i<book->total && !a.error; i++) {
        const inf_page *page = book->pages+i;
        field(&a,"heading %d",page->level);
        push(&a,strdup(page->title));
        for (size_t j=0; j<page->block_count && !a.error; j++) {
            const char *style = page->markdown_styles[j], *text = page->blocks[j].text;
            if (!strcmp(style,"image")) {
                unsigned id = 0;
                a.error = project_markdown_bitmap(context,book->path,text,&id);
                if (a.error) break;
                field(&a,"image %u",id);
            } else push(&a,strdup(style));
            push(&a,strdup(text));
        }
    }
    *status = a.error ? a.error : run_module(&out,&rxforge_pkg_md2ipf,a.n,a.v);
    clear_fields(&a);
    if (*status) { free(out.text); return NULL; }
    return out.text;
}
#endif

/* Supply only decoded fields to inf2ipf. Resource and index tables are
   optional when reading, so ask the reader for them at export time. */
char *inf_project_data(const inf_book *b,image_writer write_image,void *context,int *status) {
    fields a = {0};
    if (b->markdown) {
#ifndef INF_BYTECODE
        return markdown_project(b,context,status);
#else
        *status = INF_INVALID;
        return NULL;
#endif
    }
    inf_book meta = {0};
    char *args[] = {b->path,"index",NULL};
    char *data = NULL;
    int rc = run_module(&meta,&rxforge_pkg_inf_reader,2,args);
    if (rc) goto done;
    field(&a,"%d",b->page);
    field(&a,"%zu",b->total);
    push(&a,strdup(b->title));
    for (size_t i=0; i<b->total; i++) {
        field(&a,"%d %d",b->pages[i].level,b->pages[i].hidden);
        push(&a,strdup(b->pages[i].title));
    }
    for (size_t i=0; i<meta.count;) {
        const int64_t *r = meta.records+i;
        size_t width = *r ? 7 : 3;
        if (meta.count-i < width) { rc=INF_INVALID; goto done; }
        if (!*r) field(&a,"R %d %d",(int)r[1],(int)r[2]);
        else {
            field(&a,"I %d %d %d %d",(int)r[1],(int)r[2],(int)r[3],(int)r[4]);
            push(&a,read_span(b,r[5],r[6],0));
        }
        i += width;
    }
    for (size_t i=0; i<b->total && !a.error; i++) {
        const inf_page *p = b->pages+i;
        field(&a,"T");
        for (size_t j=0; j<p->auto_count; j++) field(&a,"A %d",p->automatic[j]+1);
        for (size_t j=0; j<p->block_count; j++) {
            const inf_block *part = p->blocks+j;
            if (part->image>=0) {
                int state;
                rc = write_image(b,context,part->image,&state);
                if (rc) goto done;
                field(&a,"M %u %d %d",(unsigned)part->image,state,part->image_fit);
                continue;
            }
            field(&a,"B %d",part->fixed);
            size_t pos = 0;
            for (size_t k=0; k<part->span_count; k++) {
                const inf_span *link = part->spans+k;
                if (link->code) continue;
                if (link->start<pos) { rc=INF_INVALID; goto done; }
                substring(&a,part->text+pos,link->start-pos);
                field(&a,"L %d",link->target+1);
                substring(&a,part->text+link->start,link->length);
                pos = link->start+link->length;
            }
            push(&a,strdup(part->text+pos));
        }
    }
    rc = a.error;
    if (!rc) data = inf_export_project(a.n,a.v,&rc);
done:
    free(meta.records);
    clear_fields(&a);
    *status = rc;
    return data;
}

extern const rxvm_forge_package_v1 rxforge_pkg_markdown;

static char *render_markdown(fields *a) {
    inf_book out = {0};
    int failed = a->error || !a->n || run_module(&out,&rxforge_pkg_markdown,a->n,a->v);
    clear_fields(a);
    if (failed) { free(out.text); return NULL; }
    return out.text;
}

static void markdown_page(fields *a, size_t index, const char *text) {
    if (!text || !text[strspn(text," \r\n\t")]) return;
    field(a,"H1");
    field(a,"Page %zu",index+1);
    field(a,"D");
    push(a,strdup(text));
}

char *inf_markdown_pages(const char *const *pages, size_t count) {
    fields a = {0};
    for (size_t i=0; i<count && !a.error; i++) markdown_page(&a,i,pages[i]);
    return render_markdown(&a);
}

char *inf_markdown(const inf_book *book) {
    if (book->markdown) return strdup(book->markdown);
    fields a = {0};
    for (size_t i=0; i<book->total && !a.error; i++) {
        const inf_page *p = &book->pages[i];
        if (book->pdf || book->djvu) {
            markdown_page(&a,i,p->text);
            continue;
        }
        field(&a,"H%d",p->level);
        push(&a,strdup(p->title));
        for (size_t j=0; j<p->block_count; j++) {
            const inf_block *b = &p->blocks[j];
            if (b->image >= 0 || !*b->text) continue;
            field(&a,b->fixed ? "F" : "P");
            push(&a,strdup(b->text));
        }
    }
    return render_markdown(&a);
}

/* Consume JB2 records as they are decoded. Only one unfinished line, the
   symbol library and the current canvas need to stay live. */
typedef struct { int w,h; char *bits; int owned; } djvu_symbol;
typedef struct djvu_canvas {
    inf_book *book;
    djvu_dictionary *dictionary;
    int w,h,rotation,saving,packed;
    size_t cols,rows,stride,work,remaining;
    int count,placements;
    djvu_symbol *symbols;
    char *colors;
    unsigned char *image;
    inf_djvu_progress progress;
    void *context;
} djvu_canvas;

/* JB2 symbols use six bits per printable byte, across row boundaries. */
static int djvu_ink(const char *bits,int offset) {
    return (bits[offset/6]-33) & (32u >> (offset%6));
}

static int djvu_record(djvu_canvas *r,char *line,size_t length,int cached) {
    fields *cache = r->dictionary ? &r->dictionary->entries : NULL;
    if (r->saving && !strcmp(line,"D")) {
        r->saving = 0;
        // Publish immutable symbols before decoding the rest of the page.
        release_dictionary(r->book->dictionary);
        r->book->dictionary = r->dictionary;
        r->dictionary->refs++;
        unlock_dict(r->book);
        return INF_OK;
    }
    if (!strncmp(line,"C ",2)) {
        if (r->colors || r->image) return INF_INVALID;
        r->colors = strdup(line+2);
        r->remaining = length-2;
        r->packed = 0;
        return r->colors ? INF_OK : INF_LIMIT;
    }
    int x,y,id,n=0;
    if (sscanf(line,"S %d %d %*d %*d %*d %*d %n",&x,&y,&n)==2 && n>0) {
        if (x<0 || y<0 || ((size_t)x*y+5)/6 != length-n) return INF_INVALID;
        djvu_symbol *more = grow(r->symbols,r->count,sizeof(*more));
        if (!more) return INF_LIMIT;
        r->symbols = more;
        if (r->saving) {
            push(cache,strdup(line));
            if (cache->error) return cache->error;
            line = cache->v[cache->n-1];
            cached = 1;
        }
        // Dictionary lines are owned by the book. Page symbols live until
        // the end of this run, even when the VM reuses its line buffer.
        char *bits = cached ? line+n : strdup(line+n);
        if (!bits) return INF_LIMIT;
        r->symbols[r->count++] = (djvu_symbol){x,y,bits,!cached};
        return INF_OK;
    }
    if (sscanf(line,"P %d %d %d",&id,&x,&y)!=3 || id<1 || id>r->count) return INF_INVALID;
    djvu_symbol mark = r->symbols[id-1];
    unsigned int ink = 0;
    if (r->remaining >= 6) {
        if (sscanf(r->colors+6*r->placements,"%6x",&ink)!=1) return INF_INVALID;
        r->remaining -= 6;
    }
    r->work += (size_t)mark.w*mark.h;
    if (r->work>128*1024*1024) return INF_LIMIT;
    int w=r->w, h=r->h, rotation=r->rotation, mono=r->packed;
    int swap = rotation == 5 || rotation == 6;
    size_t cols = r->cols;
    if (!r->image) {
        r->stride = mono ? (cols+7)/8 : cols*3;
        r->image = malloc(r->stride*r->rows);
        if (!r->image) return INF_LIMIT;
        memset(r->image,255,r->stride*r->rows);
    }
    unsigned char *image = r->image;
    size_t stride = r->stride;
    for (int j=0; j<mark.h; j++) {
        if ((unsigned)(y+j)>=(unsigned)h) continue;
        if (mono && rotation != 2 && !swap) {
            unsigned char *row = image+(y+j)*stride;
            int base = j*mark.w;
            for (int i=0; i<mark.w; i++) {
                unsigned col = x+i;
                if (col<cols && djvu_ink(mark.bits,base+i)) row[col/8] &= ~(128u >> (col%8));
            }
            continue;
        }
        for (int i=0; i<mark.w; i++)
            if ((unsigned)(x+i)<(unsigned)w && djvu_ink(mark.bits,j*mark.w+i)) {
                int col = x+i, row = y+j, offset = row*w+col;
                if (rotation == 2) offset = w*h-1-offset;
                if (rotation == 5) offset = col*h+h-1-row;
                if (rotation == 6) offset = (w-1-col)*h+row;
                if (mono) {
                    size_t c = offset%cols;
                    image[(offset/cols)*stride+c/8] &= ~(128u >> (c%8));
                    continue;
                }
                unsigned char *dst = image+3*offset;
                dst[0] = ink;
                dst[1] = ink>>8;
                dst[2] = ink>>16;
            }
    }
    r->placements++;
    if (r->progress) r->progress(r->context,image,cols,r->rows,mono ? 1 : 24);
    return INF_OK;
}

static int collect_djvu(int stream,const char *bytes,size_t length,void *userdata) {
    inf_book *out = userdata;
    if (stream!=1 || out->error) return out->error ? -1 : 0;
    while (length) {
        const char *end = memchr(bytes,'\n',length);
        size_t part = end ? (size_t)(end-bytes) : length;
        if (collect_lines(stream,bytes,part,out)) return -1;
        if (!end) break;
        if (!out->used) { out->error = INF_INVALID; return -1; }
        out->error = djvu_record(out->canvas,out->text,out->used,0);
        if (out->error) return -1;
        out->used = 0;
        bytes = end+1;
        length -= part+1;
    }
    return 0;
}

unsigned char *inf_djvu_progressive(inf_book *b,size_t index,size_t *width,size_t *height,
                                   int *bits,inf_djvu_progress progress,void *context) {
    const inf_page *page = inf_get_page(b,index);
    if (!page || !b->djvu || !page->drawing || !width || !height) return NULL;
    int w,h,rotation,dict;
    if (sscanf(page->drawing,"%d %*d %*d %*d %d %d %*d %*d %d",&dict,&w,&h,&rotation)!=4 ||
        w<1 || h<1 || (size_t)w*h>64000000) return NULL;
    int swap = rotation == 5 || rotation == 6;
    djvu_canvas r = {.book=b, .w=w, .h=h, .rotation=rotation,
                     .cols=swap ? h : w, .rows=swap ? w : h, .packed=bits!=NULL,
                     .progress=progress, .context=context};
    inf_book out = {.canvas=&r};
    char *args[] = {b->path,(char *)page->drawing,NULL};
    char **cached = NULL;
    int argc = 2, ok = 0;
    if (dict) {
        lock_dict(b);
        if (b->dictionary && b->dictionary->offset == dict) {
            r.dictionary = b->dictionary;
            r.dictionary->refs++;
            unlock_dict(b);
            fields *entries = &r.dictionary->entries;
            argc += entries->n;
            cached = calloc(argc+1,sizeof(*cached));
            if (!cached) goto done;
            cached[0] = args[0];
            cached[1] = args[1];
            for (int i=0; i<entries->n; i++) {
                char *line = entries->v[i];
                cached[i+2] = line;
                if (djvu_record(&r,line,strlen(line),1)) goto done;
            }
        } else {
            // Hold the lock only through dictionary construction (record D).
            r.saving = 1;
            r.dictionary = calloc(1,sizeof(*r.dictionary));
            if (!r.dictionary) goto done;
            r.dictionary->refs = 1;
            r.dictionary->offset = dict;
        }
    }
    if (run_module(&out,&rxforge_pkg_djvu_reader,argc,cached ? cached : args) ||
        out.used || r.saving || !r.placements) goto done;
    if (bits) *bits = r.packed ? 1 : 24;
    *width = r.cols;
    *height = r.rows;
    ok = 1;
done:
    for (int i=0; i<r.count; i++)
        if (r.symbols[i].owned) free(r.symbols[i].bits);
    free(out.text);
    free(r.symbols);
    free(cached);
    if (dict) {
        if (!r.saving) lock_dict(b);
        release_dictionary(r.dictionary);
        unlock_dict(b);
    }
    free(r.colors);
    if (!ok) { free(r.image); return NULL; }
    return r.image;
}

unsigned char *inf_djvu_image(inf_book *b,size_t index,size_t *width,size_t *height) {
    return inf_djvu_progressive(b,index,width,height,NULL,NULL,NULL);
}

unsigned char *inf_djvu_raster(inf_book *b,size_t index,size_t *width,size_t *height,int *bits) {
    return inf_djvu_progressive(b,index,width,height,bits,NULL,NULL);
}
