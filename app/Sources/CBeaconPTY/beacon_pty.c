#include "CBeaconPTY.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

extern char **environ;

static void fill(const struct kinfo_proc *k, beacon_proc *o) {
    memset(o, 0, sizeof(*o));
    o->pid = k->kp_proc.p_pid;
    o->ppid = k->kp_eproc.e_ppid;
    o->pgid = k->kp_eproc.e_pgid;
    o->uid = k->kp_eproc.e_ucred.cr_uid;
    o->start_us = (int64_t)k->kp_proc.p_un.__p_starttime.tv_sec * 1000000
                + k->kp_proc.p_un.__p_starttime.tv_usec;
    o->tty_dev = k->kp_eproc.e_tdev;
    o->zombie = k->kp_proc.p_stat == SZOMB;
    strncpy(o->name, k->kp_proc.p_comm, sizeof(o->name) - 1);
}

int beacon_proc_get(int32_t pid, beacon_proc *out) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
    struct kinfo_proc k;
    size_t len = sizeof(k);
    if (pid <= 0 || sysctl(mib, 4, &k, &len, NULL, 0) != 0 || len == 0) return 0;
    fill(&k, out);
    return 1;
}

int beacon_proc_list(beacon_proc *out, int capacity) {
    int mib[3] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL};
    size_t len = 0;
    if (sysctl(mib, 3, NULL, &len, NULL, 0) != 0) return -1;
    len += 64 * sizeof(struct kinfo_proc);
    struct kinfo_proc *k = malloc(len);
    if (!k) return -1;
    if (sysctl(mib, 3, k, &len, NULL, 0) != 0) { free(k); return -1; }
    int n = (int)(len / sizeof(struct kinfo_proc));
    if (n > capacity) n = capacity;
    for (int i = 0; i < n; i++) fill(&k[i], &out[i]);
    free(k);
    return n;
}

int beacon_proc_env_contains(int32_t pid, const char *entry) {
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    size_t len = 0;
    if (sysctl(mib, 3, NULL, &len, NULL, 0) != 0 || len < sizeof(int)) return 0;
    char *buf = malloc(len + 1);
    if (!buf) return 0;
    int found = 0;
    if (sysctl(mib, 3, buf, &len, NULL, 0) == 0 && len > sizeof(int)) {
        buf[len] = 0;
        int argc;
        memcpy(&argc, buf, sizeof(argc));
        char *p = buf + sizeof(int), *end = buf + len;
        p += strlen(p) + 1;                 /* executable path */
        while (p < end && *p == 0) p++;     /* padding */
        for (int i = 0; i < argc && p < end; i++) p += strlen(p) + 1;
        while (p < end && *p) {
            if (strcmp(p, entry) == 0) { found = 1; break; }
            p += strlen(p) + 1;
        }
    }
    free(buf);
    return found;
}

int beacon_tty_name(int32_t dev, char *out, int len) {
    if (dev == -1 || dev == 0) return 0;
    const char *n = devname((dev_t)dev, S_IFCHR);
    if (!n || n[0] == '?' || n[0] == '#') return 0;
    snprintf(out, (size_t)len, "/dev/%s", n);
    return 1;
}

int beacon_copy_winsize(int from_fd, int to_fd) {
    struct winsize w;
    if (ioctl(from_fd, TIOCGWINSZ, &w) != 0) return -1;
    return ioctl(to_fd, TIOCSWINSZ, &w);
}

int beacon_spawn(const char *file, char *const argv[], char *const envp[], const char *cwd,
                 int in_fd, int out_fd, int err_fd, int use_pty, int new_session,
                 int term_source_fd, int *master_fd, pid_t *pid) {
    int master = -1, slave = -1, errpipe[2];
    if (use_pty) {
        struct termios t;
        struct winsize w = {24, 80, 0, 0};
        struct termios *tp = NULL;
        if (term_source_fd >= 0) {
            if (tcgetattr(term_source_fd, &t) == 0) tp = &t;
            ioctl(term_source_fd, TIOCGWINSZ, &w);
        }
        if (openpty(&master, &slave, NULL, tp, &w) != 0) return errno;
        fcntl(master, F_SETFD, FD_CLOEXEC);
        fcntl(slave, F_SETFD, FD_CLOEXEC);
    }
    if (pipe(errpipe) != 0) return errno;
    fcntl(errpipe[0], F_SETFD, FD_CLOEXEC);
    fcntl(errpipe[1], F_SETFD, FD_CLOEXEC);

    pid_t child = fork();
    if (child < 0) {
        int e = errno;
        close(errpipe[0]); close(errpipe[1]);
        if (use_pty) { close(master); close(slave); }
        return e;
    }
    if (child == 0) {
        if (use_pty) {
            setsid();
            ioctl(slave, TIOCSCTTY, 0);
        } else if (new_session) {
            setsid();
        }
        int fds[3] = {in_fd, out_fd, err_fd};
        for (int i = 0; i < 3; i++) {
            int src = fds[i] < 0 ? slave : fds[i];
            if (src >= 0 && src != i) dup2(src, i);
            fcntl(i, F_SETFD, 0);
        }
        for (int s = 1; s < NSIG; s++) signal(s, SIG_DFL);
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, NULL);
        if (cwd && chdir(cwd) != 0) goto fail;
        environ = (char **)envp;
        execvp(file, argv);
    fail: {
            int e = errno;
            (void)write(errpipe[1], &e, sizeof(e));
            _exit(127);
        }
    }
    close(errpipe[1]);
    if (slave >= 0) close(slave);
    int child_errno = 0;
    ssize_t n;
    do { n = read(errpipe[0], &child_errno, sizeof(child_errno)); } while (n < 0 && errno == EINTR);
    close(errpipe[0]);
    if (n == sizeof(child_errno)) {
        waitpid(child, NULL, 0);
        if (master >= 0) close(master);
        return child_errno;
    }
    if (master_fd) *master_fd = master;
    *pid = child;
    return 0;
}
