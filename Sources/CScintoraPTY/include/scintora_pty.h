#include <sys/types.h>
/// Starts a program that owns the terminal at the given path. Returns 0, or the error number of what went wrong.
int scintora_start(const char *terminal, const char *path, char *const arguments[], char *const environment[], const char *folder, const char *home, pid_t *child);
