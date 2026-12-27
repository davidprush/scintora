// posix_spawn cannot give a program its controlling terminal. bash takes one for itself, but zsh does not, and without it there is no Control-C and no job control.
// This is in C because only calls that are safe after a fork may be made in the child.
#include "scintora_pty.h"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <unistd.h>

int scintora_start(const char *terminal, const char *path, char *const arguments[], char *const environment[], const char *folder, const char *home, pid_t *child) {
    int word[2], most = getdtablesize();
    if (most <= 0 || most > 65536) most = 65536;
    if (pipe(word) != 0) return errno;
    fcntl(word[0], F_SETFD, FD_CLOEXEC);
    fcntl(word[1], F_SETFD, FD_CLOEXEC);
    sigset_t all, before;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &before); // no handler of the parent may run in the child
    pid_t p = fork();
    if (p == 0) {
        int bad = 0;
        if (setsid() < 0) bad = errno;
        int t = bad ? -1 : open(terminal, O_RDWR);
        if (!bad && (t < 0 || ioctl(t, TIOCSCTTY, 0) != 0)) bad = errno;
        if (!bad && (dup2(t, 0) < 0 || dup2(t, 1) < 0 || dup2(t, 2) < 0)) bad = errno;
        for (int f = 3; !bad && f < most; f++) if (f != word[1]) close(f);
        if (!bad && chdir(folder) != 0) chdir(home);
        for (int s = 1; s < NSIG; s++) signal(s, SIG_DFL);
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, 0);
        if (!bad) { execve(path, arguments, environment); bad = errno; }
        write(word[1], &bad, sizeof bad);
        _exit(127);
    }
    int went = p < 0 ? errno : 0;
    pthread_sigmask(SIG_SETMASK, &before, 0);
    close(word[1]);
    if (p > 0) {
        int bad = 0;
        ssize_t n;
        while ((n = read(word[0], &bad, sizeof bad)) < 0 && errno == EINTR) {}
        if (n == sizeof bad) { went = bad ? bad : EIO; while (waitpid(p, 0, 0) < 0 && errno == EINTR) {} } else *child = p;
    }
    close(word[0]);
    return went;
}
