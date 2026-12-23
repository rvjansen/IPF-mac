#include "inf.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc,char **argv) {
    if (argc<2 || argc>3) {
        fputs("Usage: inf2ipf input.inf [new-project-directory]\n",stderr);
        return 2;
    }
    int status;
    inf_book *book = inf_open(argv[1],&status);
    if (!book || inf_is_boo(book) || inf_is_markdown(book) || inf_is_pdf(book) || inf_is_djvu(book)) {
        fputs("inf2ipf: cannot read INF or HLP book\n",stderr);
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
    if (status) fprintf(stderr,"inf2ipf: %s\n",status==INF_IO ?
        "cannot create project; choose a new directory in a writable location" : "could not reconstruct book");
    else {
        printf("Recovered %zu topics in %s/book.ipf\n",inf_topic_count(book),folder);
        printf("See %s/README.txt for the rxipfc command.\n",folder);
    }
    free(folder);
    inf_close(book);
    return status ? 1 : 0;
}
