#include "inf.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef MD2IPF
#define TOOL "md2ipf"
#define INPUT "input.md"
#define FORMAT "Markdown"
#define MARKDOWN 1
#else
#define TOOL "inf2ipf"
#define INPUT "input.inf"
#define FORMAT "INF or HLP"
#define MARKDOWN 0
#endif

int main(int argc,char **argv) {
    if (argc<2 || argc>3) {
        fputs("Usage: " TOOL " " INPUT " [new-project-directory]\n",stderr);
        return 2;
    }
    int status;
    inf_book *book = inf_open(argv[1],&status);
    if (!book || inf_is_boo(book) || inf_is_markdown(book) != MARKDOWN || inf_is_pdf(book) || inf_is_djvu(book)) {
        fputs(TOOL ": cannot read " FORMAT " book\n",stderr);
        inf_close(book);
        return 1;
    }
    char *folder = argc==3 ? strdup(argv[2]) : malloc(strlen(argv[1])+12);
    if (!folder) { inf_close(book); return 1; }
    if (argc==2) {
        strcpy(folder,argv[1]);
        char *base = strrchr(folder,'/');
        base = base ? base+1 : folder;
#ifdef _WIN32
        if (strrchr(base,'\\')) base = strrchr(base,'\\')+1;
#endif
        char *ext = strrchr(base,'.');
        strcpy(ext && ext>base ? ext : folder+strlen(folder),".recovered");
    }
    status = inf_recover(book,folder);
    if (status) fprintf(stderr,TOOL ": %s\n",status==INF_IO ?
        "cannot create project; choose a new directory in a writable location" : "could not reconstruct book");
    else {
        size_t count = inf_topic_count(book);
        printf("%s %zu topic%s in %s/book.ipf\n",MARKDOWN ? "Converted" : "Recovered",
               count,count==1 ? "" : "s",folder);
        printf("See %s/README.txt for the rxipfc command.\n",folder);
    }
    free(folder);
    inf_close(book);
    return status ? 1 : 0;
}
