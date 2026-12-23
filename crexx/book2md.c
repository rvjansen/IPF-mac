#include "inf.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __APPLE__
char *native_pdf_markdown(const char *path);
#endif

int main(int argc, char **argv) {
    if (argc < 2 || argc > 3) {
        fputs("Usage: book2md input.inf|input.boo|input.pdf|input.djvu|input.md [output.md|-]\n",stderr);
        return 2;
    }
    int status;
    inf_book *book = inf_open(argv[1],&status);
    char *text = book ? inf_markdown(book) : NULL;
    inf_close(book);
#ifdef __APPLE__
    const char *suffix = strrchr(argv[1],'.');
    if (!text && status != INF_LIMIT && suffix && !strcasecmp(suffix,".pdf"))
        text = native_pdf_markdown(argv[1]);
#endif
    if (!text) {
        fputs("book2md: cannot extract text. Scanned PDFs require an existing OCR layer.\n",stderr);
        return 1;
    }
    char *derived = NULL;
    const char *path = argv[2];
    if (!path) {
        derived = malloc(strlen(argv[1])+4);
        if (!derived) { free(text); return 1; }
        strcpy(derived,argv[1]);
        char *base = strrchr(derived,'/');
        base = base ? base+1 : derived;
#ifdef _WIN32
        if (strrchr(base,'\\')) base = strrchr(base,'\\')+1;
#endif
        char *dot = strrchr(base,'.');
        strcpy(dot && dot != base ? dot : base+strlen(base),".md");
        path = derived;
    }
    int pipe = !strcmp(path,"-");
    FILE *out = pipe ? stdout : fopen(path,"wbx");
    int failed = !out;
    if (!out) perror(path);
    else {
        failed = fputs(text,out) == EOF;
        if ((pipe ? fflush(out) : fclose(out)) != 0) failed = 1;
        if (failed) {
            if (!pipe) remove(path);
            fputs("book2md: write failed\n",stderr);
        }
    }
    free(derived);
    free(text);
    return failed;
}
