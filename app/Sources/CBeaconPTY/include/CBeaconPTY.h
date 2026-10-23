#pragma once
#include <stdint.h>
#include <sys/types.h>

typedef struct {
    int32_t pid;
    int32_t ppid;
    int32_t pgid;
    uint32_t uid;
    int64_t start_us;   /* kernel start time, microseconds since 1970 */
    int32_t tty_dev;    /* -1 if none */
    int32_t zombie;
    char name[33];
} beacon_proc;

int beacon_proc_get(int32_t pid, beacon_proc *out);        /* 1 if found */
int beacon_proc_list(beacon_proc *out, int capacity);      /* count, or -1 */
/* 1 if the process environment contains exactly `entry` ("K=V"). 0 if not or unreadable. */
int beacon_proc_env_contains(int32_t pid, const char *entry);
int beacon_tty_name(int32_t dev, char *out, int len);      /* "/dev/ttys001" */

/*
 * fork + exec. Each *_fd >= 0 is dup'ed onto stdin/out/err; -1 means "the PTY slave"
 * (only valid with use_pty). With use_pty the child leads a new session with the PTY
 * as controlling terminal and *master_fd receives the master.
 * Returns 0, or an errno (including exec failure).
 */
int beacon_spawn(const char *file, char *const argv[], char *const envp[], const char *cwd,
                 int in_fd, int out_fd, int err_fd, int use_pty, int new_session,
                 int term_source_fd, int *master_fd, pid_t *pid);

int beacon_copy_winsize(int from_fd, int to_fd);
