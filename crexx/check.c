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

static void check_progress(void *context,const unsigned char *pixels,size_t w,size_t h,int bits) {
    int *frames = context;
    assert(w==8 && h==8 && bits==1);
    assert(pixels[1]==175 && pixels[2]==143 && pixels[3]==175);
    assert(pixels[7]==(*frames==0 ? 255 : 254));
    ++*frames;
}

int main(int argc, char **argv) {
    assert(argc == 8);
    inf_book *document = open_book("macos/test/Markdown.md");
    assert(inf_is_markdown(document) && inf_code_page(document)==65001 && inf_topic_count(document)==4);
    const inf_page *section = inf_get_page(document,0);
    assert(section->level==1 && section->block_count==5);
    assert(!strcmp(section->markdown_styles[2],"item 0 done"));
    assert(!strcmp(section->markdown_styles[4],"item 2 -"));
    section = inf_get_page(document,1);
    assert(section->level==2 && !strcmp(section->markdown_styles[0],"table"));
    section = inf_get_page(document,2);
    assert(section->blocks[0].fixed && !strcmp(section->markdown_styles[0],"code swift"));
    assert(strstr(section->blocks[0].text,"# Not a heading"));
    char *results = inf_search(document,"not a heading");
    assert(results && !strncmp(results,"2 ",2));
    inf_free(results);
    inf_close(document);
    inf_book *scan = open_book(argv[5]);
    assert(inf_is_djvu(scan) && inf_topic_count(scan)==1);
    assert(!strcmp(inf_get_page(scan,0)->text,"Hello"));
    size_t width, height;
    int bits;
    int frames = 0;
    unsigned char *packed = inf_djvu_progressive(scan,0,&width,&height,&bits,check_progress,&frames);
    assert(frames==2);
    const unsigned char expected[] = {255,175,143,175,255,255,255,254};
    assert(packed && bits==1 && width==8 && height==8 && !memcmp(packed,expected,8));
    free(packed);
    inf_close(scan);
    scan = open_book(argv[6]);
    assert(inf_is_djvu(scan) && inf_topic_count(scan)==2);
    assert(inf_recover(scan,".") == INF_INVALID);
    assert(!strcmp(inf_get_page(scan,1)->text,"Café"));
    size_t entries;
    const inf_bookmark *nav = inf_bookmarks(scan,&entries);
    assert(entries==2 && !strcmp(nav[0].title,"One") && nav[1].level==2 && nav[1].index==1);
    for (int page=0; page<2; page++) {
        size_t w,h;
        unsigned char *image = inf_djvu_image(scan,page,&w,&h);
        assert(image && w==8 && h==8);
        for (int y=0;y<8;y++) for (int x=0;x<8;x++) {
            int u = page ? y : x, v = page ? 7-x : y;
            int red = u>=1 && u<=3 && v>=1 && v<=3 && (u!=2 || v==2);
            unsigned char *pixel = image+3*(y*8+x);
            assert(pixel[0]==255 && pixel[1]==(red ? 0 : 255) && pixel[2]==pixel[1]);
        }
        free(image);
    }
    char *md = inf_markdown(scan);
    assert(md && strstr(md,"# Page 2\n\nCafé"));
    free(md);
    char *found = inf_search(scan,"Hello");
    assert(found && *found);
    free(found);
    inf_close(scan);
    int djstatus;
    assert(!inf_open(argv[7],&djstatus) && djstatus == INF_INVALID);
    puts("Verified DjVu directory, bookmarks, OCR, JB2, palette, rotation and truncation checks.");
    inf_book *pdf = open_book(argv[1]);
    assert(inf_is_pdf(pdf) && inf_topic_count(pdf) == 2);
    nav = inf_bookmarks(pdf,&entries);
    assert(entries==1 && !strcmp(nav[0].title,"Next chapter") && nav[0].level==1 && nav[0].index==1);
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
