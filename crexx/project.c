#define _GNU_SOURCE
#include <fcntl.h>
#include "project.h"
/* Native filesystem boundary for IPF projects. The VM never sees a command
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
#define strcasecmp _stricmp
#else
#include <unistd.h>
#include <sys/stat.h>
#include <strings.h>
#endif

typedef struct {
    uint32_t offset;
    int present;
} asset;

typedef struct {
    char *folder;
    asset *images;
    size_t count, bitmap_bytes;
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

static int store_bitmap(project *p,uint32_t offset,const unsigned char *bmp,size_t length) {
    asset *images = realloc(p->images,(p->count+1)*sizeof(*images));
    if (!images) return INF_LIMIT;
    p->images = images;
    images[p->count++] = (asset){offset,bmp!=NULL};
    if (!bmp) return INF_OK;
    char name[32];
    image_name(name,offset);
    return write_file(p,name,bmp,length);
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
    size_t length;
    unsigned char *bmp = inf_bitmap(book,offset,&length);
    *state = bmp != NULL;
    int rc = store_bitmap(p,offset,bmp,length);
    free(bmp);
    return rc;
}

#ifndef INF_BYTECODE
/* Only package plain relative BMP paths under the document directory.
   Never follow symlinks, Windows reparse points or network references. */
int project_markdown_bitmap(void *context,const char *source,const char *text,unsigned *id) {
    project *p = context;
    const char *start = strstr(text,"](");
    if (!start) return INF_OK;
    start += 2;
    size_t n = strlen(start);
    if (n < 6 || strcasecmp(start+n-5,".bmp)") || strpbrk(start,"\\:\r\n")) return INF_OK;
    const char *base = strrchr(source,'/');
#ifdef _WIN32
    const char *back = strrchr(source,'\\');
    if (back && (!base || back>base)) base = back;
#endif
    size_t prefix = base ? (size_t)(base-source)+1 : 0;
    char *path = malloc(prefix+n);
    if (!path) return INF_LIMIT;
    memcpy(path,source,prefix);
    memcpy(path+prefix,start,n-1);
    path[prefix+n-1] = 0;
    int rc = INF_OK;
    for (char *part = path+prefix; ; ) {
        char *slash = strchr(part,'/');
        if (slash) *slash = 0;
        if (!*part || !strcmp(part,"..")) goto done;
#ifdef _WIN32
        if (strcmp(part,".") && strchr(". ",part[strlen(part)-1])) goto done;
        DWORD attr = GetFileAttributesA(path);
        if (attr==INVALID_FILE_ATTRIBUTES || (attr & (FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DEVICE))) goto done;
#else
        struct stat st;
        if (lstat(path,&st) || (slash ? !S_ISDIR(st.st_mode) : !S_ISREG(st.st_mode))) goto done;
#endif
        if (!slash) break;
        *slash = '/';
        part = slash+1;
    }
    FILE *f = fopen(path,"rb");
    if (!f) goto done;
    long size = fseek(f,0,SEEK_END) ? -1 : ftell(f);
    if (size >= 26 && size <= 16*1024*1024) {
        rewind(f);
        unsigned char *bmp = malloc(size);
        if (!bmp) rc = INF_LIMIT;
        else if (fread(bmp,1,size,f)==(size_t)size && !memcmp(bmp,"BM",2)) {
            p->bitmap_bytes += size;
            if (p->bitmap_bytes > 64*1024*1024) rc = INF_LIMIT;
            else {
                *id = (unsigned)p->count+1;
                rc = store_bitmap(p,*id,bmp,size);
            }
        }
        free(bmp);
    }
    fclose(f);
done:
    free(path);
    return rc;
}
#endif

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
    if (!book || inf_is_boo(book) || inf_is_pdf(book) || inf_is_djvu(book) || !folder || !*folder) return INF_INVALID;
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
