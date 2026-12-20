// PDFKit fallback for the standalone macOS tool.
#import <PDFKit/PDFKit.h>
#include "../crexx/inf.h"

char *native_pdf_markdown(const char *path) {
    @autoreleasepool {
        NSURL *url = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil];
        PDFDocument *doc = [[PDFDocument alloc] initWithURL:url];
        NSUInteger count = doc.pageCount;
        if (doc.isLocked || !count || count > 65535) return NULL;
        char **pages = calloc(count,sizeof(*pages));
        if (!pages) return NULL;
        NSUInteger i = 0, bytes = 0;
        for (; i<count; i++) {
            @autoreleasepool {
                NSString *page = [doc pageAtIndex:i].string ?: @"";
                bytes += [page lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
                if (bytes > 64*1024*1024 || !page.UTF8String) break;
                pages[i] = strdup(page.UTF8String);
                if (!pages[i]) break;
            }
        }
        char *text = i == count ? inf_markdown_pages((const char *const *)pages,count) : NULL;
        for (i=0; i<count; i++) free(pages[i]);
        free(pages);
        return text;
    }
}
