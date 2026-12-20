#ifndef INF_H
#define INF_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct inf_book inf_book;
enum { INF_OK, INF_INVALID, INF_LIMIT, INF_RUNTIME };
/* The caller owns a successful handle. Borrowed ranges last until inf_close. */
inf_book *inf_open(const char *path, int *status);
/* UTF-8 BookManager display records. Caller releases with free(). */
char *boo_read(const char *path, int *status);
/* Internal viewer adapter. Trusted fields follow inf2ipf.crexx.
   Release the returned UTF-8 project with free(). */
char *inf_export_project(int argc, char **args, int *status);
void inf_close(inf_book *book);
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
