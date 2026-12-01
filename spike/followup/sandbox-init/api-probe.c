/* Spike throwaway (follow-up task 1.2): which libsandbox entry points accept which input on this macOS? Each case runs in a forked child:
 * apply, then try to create a file under a directory the profile denies. Prints one line per case. Build: see misc.sh. */
#include <dlfcn.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>
extern int sandbox_init(const char *, uint64_t, char **);
extern int sandbox_init_with_parameters(const char *, uint64_t, const char *const[], char **);
static const char *sbpl = "(version 1)(allow default)(deny file-write* (subpath \"/private/tmp\"))";
static void run(const char *name, int which) {
  pid_t c = fork();
  if (c == 0) {                 /* the child prints nothing: a built-in profile may deny even writes to stdout */
    char *err = NULL; const char *p[] = {"K", "V", NULL}; int rc;
    switch (which) {
      case 0: rc = sandbox_init(sbpl, 0, &err); break;                         /* public function, SBPL text, flags 0 */
      case 1: rc = sandbox_init(sbpl, 1 /* SANDBOX_NAMED */, &err); break;     /* what the header documents, given SBPL text */
      case 2: rc = sandbox_init("no-write", 1, &err); break;                   /* a named built-in profile */
      case 3: rc = sandbox_init_with_parameters(sbpl, 0, p, &err); break;      /* the parameters variant sbinit uses */
      default: rc = sandbox_init_with_parameters(sbpl, 1, p, &err); break;
    }
    int fd = open("/private/tmp/sbinit-probe-file", O_CREAT | O_WRONLY | O_EXCL, 0600);
    if (fd >= 0) { close(fd); unlink("/private/tmp/sbinit-probe-file"); }
    _exit((rc != 0 ? 1 : 0) | (fd >= 0 ? 2 : 0));   /* bit 0: apply failed; bit 1: the file could be created */
  }
  int st; waitpid(c, &st, 0); st = WEXITSTATUS(st);
  printf("%-58s apply %s; create under denied dir: %s\n", name, st & 1 ? "FAILED" : "ok", st & 2 ? "allowed (no sandbox)" : "denied (sandbox active)");
}
int main(void) {
  run("sandbox_init(sbpl, 0)", 0); run("sandbox_init(sbpl, SANDBOX_NAMED)", 1); run("sandbox_init(\"no-write\", SANDBOX_NAMED)", 2);
  run("sandbox_init_with_parameters(sbpl, 0, params)", 3); run("sandbox_init_with_parameters(sbpl, SANDBOX_NAMED, params)", 4);
  return 0;
}
