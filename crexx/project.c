#define _GNU_SOURCE
#include <fcntl.h>
#include "project.h"
/* Native filesystem boundary for inf2ipf. The VM never sees a command
   line, and only completed projects become visible at the destination. */
#include "inf.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#ifdef _WIN32
#include <windows.h>
#include <direct.h>
#define rmdir _rmdir
#else
#include <unistd.h>
#endif

typedef struct {
    uint32_t offset;
    int present;
} asset;

typedef struct {
    char *folder;
    asset *images;
    size_t count;
} project;

static char *filename(const project *p, const char *name) {
    size_t n = strlen(p->folder)+strlen(name)+2;
    char *s = malloc(n);
    if (s) snprintf(s,n,"%s/%s",p->folder,name);
    return s;
}
static int write_file(project *p,const char *name,const void *data,size_t size) {
    char *path = filename(p,name);
    FILE *f = path ? fopen(path,"wb") : NULL;
    free(path);
    if (!f) return INF_IO;
    int ok = fwrite(data,1,size,f)==size;
    return fclose(f) || !ok ? INF_IO : INF_OK;
}
static void discard(project *p,const char *name) {
    char *path = filename(p,name);
    if (path) remove(path);
    free(path);
}
static void image_name(char *name,uint32_t offset) {
    snprintf(name,32,"image-%u.bmp",offset);
}

/* 1 = written, 0 = unavailable, -1 = already reported unavailable. */
static int save_bitmap(const inf_book *book,void *context,uint32_t offset,int *state) {
    project *p = context;
    for (size_t i=0; i<p->count; i++) {
        if (p->images[i].offset == offset) {
            *state = p->images[i].present ? 1 : -1;
            return INF_OK;
        }
    }
    asset *images = realloc(p->images,(p->count+1)*sizeof(*images));
    if (!images) return INF_LIMIT;
    p->images = images;
    size_t length;
    unsigned char *bmp = inf_bitmap(book,offset,&length);
    *state = bmp != NULL;
    images[p->count++] = (asset){offset,*state};
    if (!bmp) return INF_OK;
    char name[32];
    image_name(name,offset);
    int rc = write_file(p,name,bmp,length);
    free(bmp);
    return rc;
}

static int publish(const char *from,const char *to) {
#if defined(__APPLE__)
    return renamex_np(from,to,RENAME_EXCL);
#elif defined(_WIN32)
    return !MoveFileA(from,to);
#else
    return renameat2(AT_FDCWD,from,AT_FDCWD,to,RENAME_NOREPLACE);
#endif
}

int inf_recover(const inf_book *book,const char *folder) {
    if (!book || inf_is_boo(book) || inf_is_markdown(book) || inf_is_pdf(book) || inf_is_djvu(book) || !folder || !*folder) return INF_INVALID;
    size_t n = strlen(folder);
    project p = {0};
    p.folder = malloc(n+24);
    if (!p.folder) return INF_LIMIT;
    strcpy(p.folder,folder);
    while (n && p.folder[n-1]=='/') p.folder[--n]=0;
    strcpy(p.folder+n,".ipf-XXXXXX");
    int rc = INF_IO;
#ifdef _WIN32
    if (_mktemp_s(p.folder,n+24) || _mkdir(p.folder)) goto done;
#else
    if (!mkdtemp(p.folder)) goto done;
#endif
    char *data = inf_project_data(book,save_bitmap,&p,&rc);
    if (data) {
        const char *marker = "\n:euserdoc.\n";
        char *end = strstr(data,marker);
        if (!end) rc = INF_INVALID;
        else {
            end += strlen(marker);
            rc = write_file(&p,"book.ipf",data,end-data);
            if (!rc) rc = write_file(&p,"README.txt",end,strlen(end));
        }
        free(data);
        if (!rc && publish(p.folder,folder)) rc = INF_IO;
    }
    if (rc) {
        discard(&p,"README.txt");
        discard(&p,"book.ipf");
        for (size_t i=0; i<p.count; i++) {
            char name[32];
            image_name(name,p.images[i].offset);
            discard(&p,name);
        }
        rmdir(p.folder);
    }
done:
    free(p.folder);
    free(p.images);
    return rc;
}
