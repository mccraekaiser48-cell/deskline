/* The X server runs /usr/bin/xkbcomp via its own System() helper, which execs
 * /bin/sh -c "<cmd>". Rewrite that command string to a wrapper we can write to. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static char *rewrite(const char *cmd) {
    const char *pat = "/usr/bin/xkbcomp", *rep = "/tmp/xkb/xkbcomp";
    size_t pl = strlen(pat), rl = strlen(rep);
    char *out = malloc(strlen(cmd) + 64);
    char *q = out; const char *p = cmd;
    while (*p) {
        if (strncmp(p, pat, pl) == 0) { memcpy(q, rep, rl); q += rl; p += pl; }
        else *q++ = *p++;
    }
    *q = '\0';
    return out;
}

static void fix_argv(char **argv) {
    if (!argv) return;
    int n = 0; while (argv[n]) n++;
    for (int i = 0; i + 1 < n; i++)
        if (argv[i] && strcmp(argv[i], "-c") == 0 && argv[i + 1] && strstr(argv[i + 1], "/usr/bin/xkbcomp"))
            argv[i + 1] = rewrite(argv[i + 1]);
}

int execv(const char *path, char *const argv[]) {
    static int (*real)(const char *, char *const[]) = NULL;
    if (!real) real = dlsym(RTLD_NEXT, "execv");
    fix_argv((char **)argv);
    return real(path, argv);
}

int execvp(const char *file, char *const argv[]) {
    static int (*real)(const char *, char *const[]) = NULL;
    if (!real) real = dlsym(RTLD_NEXT, "execvp");
    fix_argv((char **)argv);
    return real(file, argv);
}

int execl(const char *path, const char *arg0, ...) {
    static int (*real_execv)(const char *, char *const[]) = NULL;
    if (!real_execv) real_execv = dlsym(RTLD_NEXT, "execv");
    char *argv[64]; int n = 0;
    argv[n++] = (char *)arg0;
    va_list ap; va_start(ap, arg0);
    while (n < 63) { char *a = va_arg(ap, char *); argv[n++] = a; if (!a) break; }
    va_end(ap);
    fix_argv(argv);
    return real_execv(path, argv);
}
