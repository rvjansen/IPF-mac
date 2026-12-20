#include "inf.h"
typedef int (*image_writer)(const inf_book *,void *,uint32_t,int *);
char *inf_project_data(const inf_book *,image_writer,void *,int *);
