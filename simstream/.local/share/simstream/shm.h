#include <fcntl.h>
#include <sys/mman.h>

// Swift can't call shm_open, which is variadic.
static inline int shm_create(const char *name) {
  return shm_open(name, O_CREAT | O_EXCL | O_RDWR, 0600);
}
