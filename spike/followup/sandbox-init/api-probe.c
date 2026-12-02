/* Spike throwaway (follow-up task 1.2): which libsandbox entry points accept which input on this macOS? Each case runs in a forked child:
 * apply, then try to create a file in a fresh directory under /private/tmp, which the SBPL profile denies. Prints one line per case (a child killed by a signal is
 * reported as such, never as a denial). Exit 1 if an SBPL case could not be measured. Build: see misc.sh. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>
extern int sandbox_init(const char *, uint64_t, char **);
extern int sandbox_init_with_parameters(const char *, uint64_t, const char *const[], char **);
static const char *sbpl = "(version 1)(allow default)(deny file-write* (subpath \"/private/tmp\"))";
static char dir[] = "/private/tmp/sbinit-probe.XXXXXX", target[64];   /* fresh per run: no stale file can pose as a denial */
static int bad;
static void run(const char *label, int which, const char *named) {
  int pfd[2];
  if (pipe(pfd)) { perror("api-probe: pipe"); bad = 1; return; }
  fflush(stdout);
  pid_t c = fork();
  if (c == 0) {                 /* the child prints nothing: a built-in profile may deny even writes to stdout */
    char *err = NULL; const char *p[] = {"K", "V", NULL}; int rc;
    switch (which) {
      case 0: rc = sandbox_init(sbpl, 0, &err); break;                         /* public function, SBPL text, flags 0 */
      case 1: rc = sandbox_init(sbpl, 1 /* SANDBOX_NAMED */, &err); break;     /* what the header documents, given SBPL text */
      case 2: rc = sandbox_init(named, 1, &err); break;                        /* a named built-in profile */
      case 3: rc = sandbox_init_with_parameters(sbpl, 0, p, &err); break;      /* the parameters variant sbinit uses */
      default: rc = sandbox_init_with_parameters(sbpl, 1, p, &err); break;
    }
    (void)write(pfd[1], "r", 1);                                               /* sandbox_init returned */
    int fd = open(target, O_CREAT | O_WRONLY | O_EXCL, 0600);
    int what = fd >= 0 ? 1 : errno == EPERM ? 0 : 2;                           /* 0 denied (EPERM), 1 created, 2 any other error */
    if (fd >= 0) { close(fd); unlink(target); }
    _exit((rc != 0 ? 1 : 0) | (what << 1));
  }
  close(pfd[1]);
  char mark; int returned = c > 0 && read(pfd[0], &mark, 1) == 1, st;
  close(pfd[0]);
  if (c < 0 || waitpid(c, &st, 0) != c) { printf("%-58s NOT MEASURED: fork or wait failed\n", label); bad = 1; return; }
  if (WIFSIGNALED(st)) {        /* a measured outcome for a built-in name; unexpected for SBPL text */
    printf("%-58s process KILLED by signal %d %s sandbox_init returned\n", label, WTERMSIG(st), returned ? "after" : "before");
    if (which != 2) bad = 1;
    return;
  }
  st = WEXITSTATUS(st);
  const char *res[] = {"denied with EPERM (sandbox active)", "allowed (no sandbox)", "NOT MEASURED: an error other than EPERM"};
  int what = (st >> 1) > 2 ? 2 : st >> 1;
  if (what == 2) bad = 1;
  printf("%-58s apply %s; create under denied dir: %s\n", label, st & 1 ? "FAILED" : "ok", res[what]);
}
int main(void) {
  if (!mkdtemp(dir)) { perror("api-probe: mkdtemp"); return 2; }
  snprintf(target, sizeof target, "%s/file", dir);
  run("sandbox_init(sbpl, 0)", 0, NULL); run("sandbox_init(sbpl, SANDBOX_NAMED)", 1, NULL);
  const char *names[] = {"no-internet", "no-network", "no-write", "no-write-except-temporary", "pure-computation"};   /* values of libsandbox's kSBXProfile* symbols (the header mentions the constants but declares none) */
  for (int i = 0; i < 5; i++) { char l[80]; snprintf(l, sizeof l, "sandbox_init(\"%s\", SANDBOX_NAMED)", names[i]); run(l, 2, names[i]); }
  run("sandbox_init_with_parameters(sbpl, 0, params)", 3, NULL); run("sandbox_init_with_parameters(sbpl, SANDBOX_NAMED, params)", 4, NULL);
  rmdir(dir);
  return bad;
}
