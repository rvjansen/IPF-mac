/* Smoke tests for the portable API, independent of Swift and the viewer. */
#include "inf.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inf_book *open_book(const char *file) {
    int status;
    inf_book *b = inf_open(file,&status);
    assert(b && status==INF_OK && inf_topic_count(b)>0);
    assert(!inf_get_page(b,inf_topic_count(b)));
    return b;
}

int main(int argc, char **argv) {
    assert(argc == 5);
    inf_book *pdf = open_book(argv[1]);
    assert(inf_is_pdf(pdf) && inf_topic_count(pdf) == 2);
    assert(!strcmp(inf_get_page(pdf,0)->text,"First (page) café"));
    assert(!strcmp(inf_get_page(pdf,1)->text,"Second page"));
    assert(!inf_get_page(pdf,1)->drawing);
    assert(inf_recover(pdf,".") == INF_INVALID);
    inf_close(pdf);
    pdf = open_book(argv[4]);
    const char *drawing = inf_get_page(pdf,1)->drawing;
    assert(drawing && !strcmp(drawing,
        "save;matrix 1 0 0 1 40 20;fillRGB 1 0 0;rect 10 10 140 80;fill;restore;"
        "strokeRGB 0 0 0;width 4;move 20 180;curve 100 200 200 300 260 360;"
        "line 100 320;close;stroke;"));
    inf_close(pdf);
    for (int i=2; i<4; i++) {
        int status;
        assert(!inf_open(argv[i], &status) && status == INF_INVALID);
    }
    puts("Verified PDF page order, FlateDecode, Tj, TJ, escapes and rejection of cycles and encryption.");
    inf_book *b = open_book("crexx/compiler/test/reference/en_US437.inf");
    assert(inf_code_page(b)==437 && !strcmp(inf_title(b),"Café"));
    char *hits = inf_search(b,"cafe");
    assert(hits && !strncmp(hits,"0 Café",7));
    free(hits);
    inf_close(b);

    b = open_book("crexx/compiler/test/reference/links.hlp");
    const inf_page *page = inf_get_page(b,0);
    assert(page->auto_count==1 && page->automatic[0]==1);
    assert(page->block_count && page->blocks[0].span_count==2);
    const inf_span *link = page->blocks[0].spans;
    assert(link->target==2 && link->length==4);
    assert(!memcmp(page->blocks[0].text+link->start,"note",4));
    inf_close(b);

    b = open_book("crexx/compiler/test/reference/pos3.inf");
    size_t size;
    unsigned char *bmp = inf_bitmap(b,6141,&size);
    assert(bmp && size==362 && bmp[0]=='B' && bmp[1]=='M');
    free(bmp);
    assert(!inf_bitmap(b,UINT32_MAX,&size) && !size);
    inf_close(b);
    puts("Verified UTF-8 titles, search, typed links, bitmap decoding and bounds.");
    return 0;
}
