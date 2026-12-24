#include <errno.h>

int hw_get_module(const char *id, const void **module) {
    (void)id;
    if (module) *module = 0;
    return -ENOENT;
}

int hw_get_module_by_class(const char *class_id, const char *inst, const void **module) {
    (void)class_id;
    (void)inst;
    if (module) *module = 0;
    return -ENOENT;
}
