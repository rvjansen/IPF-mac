#ifndef INF_H
#define INF_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct inf_book inf_book;
enum { INF_OK, INF_INVALID, INF_LIMIT, INF_RUNTIME, INF_IO };
/* The caller owns a successful handle. Borrowed ranges last until inf_close. */
inf_book *inf_open(const char *path, int *status);
/* UTF-8 BookManager display records. Caller releases with free(). */
char *boo_read(const char *path, int *status);
/* Rich UTF-8 views are owned by the book. All topic indices are zero-based.
   Spans use UTF-8 byte offsets. A zero code denotes a link. */
enum { INF_BOLD=1, INF_ITALIC=2, INF_UNDERLINE=4, INF_MONO=8, INF_HEADING=16, INF_LARGE=32 };
typedef struct {
    size_t start, length;
    int target, code, traits;
} inf_span;
typedef struct {
    const char *text;
    int fixed;
    union {
        int reflow;    /* text */
        int image_fit; /* artwork, scale to the available width */
    };
    int64_t image; /* -1 for text */
    size_t span_count;
    const inf_span *spans;
} inf_block;
typedef struct {
    const char *title, *text;
    int level, hidden;
    size_t block_count, auto_count;
    const inf_block *blocks;
    const int *automatic;
    const char *drawing; /* PDF display list or DjVu mask descriptor, NULL for native fallback */
    int partial; /* additional DjVu image layers not rendered */
    /* One style per Markdown block, e.g. "paragraph", "code swift",
       "item 2 todo", "quote", "rule", "image", "reference" or "table". */
    const char **markdown_styles;
} inf_page;
/* UTF-8 Markdown. Caller releases the result with free(). */
char *inf_markdown(const inf_book *book);
char *inf_markdown_pages(const char *const *pages, size_t count);
const char *inf_title(const inf_book *);
typedef struct {
    const char *title;
    int level;
    size_t index;
} inf_bookmark;
const inf_bookmark *inf_bookmarks(const inf_book *, size_t *count);
int inf_is_djvu(const inf_book *);
/* Top-down RGB24 JB2 foreground, caller releases with free(). */
unsigned char *inf_djvu_image(inf_book *, size_t index, size_t *width, size_t *height);
/* As above, returning either packed 1-bit gray (MSB first, byte-aligned
   rows, 1 means white) or RGB24. The final parameter receives 1 or 24. */
unsigned char *inf_djvu_raster(inf_book *, size_t index, size_t *width, size_t *height, int *bits);
/* Synchronous callbacks borrow the current raster until they return.
   The caller owns the final raster, as for inf_djvu_raster. */
typedef void (*inf_djvu_progress)(void *context, const unsigned char *pixels,
                                  size_t width, size_t height, int bits);
unsigned char *inf_djvu_progressive(inf_book *, size_t index, size_t *width, size_t *height,
                                   int *bits, inf_djvu_progress, void *context);
int inf_is_pdf(const inf_book *);
int inf_is_markdown(const inf_book *);
int inf_is_boo(const inf_book *);
const inf_page *inf_get_page(const inf_book *, size_t index);
/* Release bitmap bytes and search records ("index excerpt\n") with free. */
unsigned char *inf_bitmap(const inf_book *, uint32_t offset, size_t *length);
char *inf_search(const inf_book *, const char *query);
/* Create a new editable IPF project from INF/HLP or Markdown. */
int inf_recover(const inf_book *, const char *folder);
void inf_close(inf_book *book);
/* Free caller-owned results using the same runtime that allocated them. */
void inf_free(void *buffer);
size_t inf_topic_count(const inf_book *book);
/* Zero-based topics. Strings use the book's encoding and remain valid until
   the next title/text call or close. NULL denotes an invalid index or read. */
const char *inf_topic_title(inf_book *book, size_t index);
const char *inf_topic_text(inf_book *book, size_t index);
int inf_code_page(const inf_book *book);
const int64_t *inf_records(const inf_book *book, size_t *count);

#ifdef __cplusplus
}
#endif
#endif
