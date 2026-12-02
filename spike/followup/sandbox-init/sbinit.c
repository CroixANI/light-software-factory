/* Spike throwaway (follow-up task 1.2): fallback for /usr/bin/sandbox-exec, applying the SAME profile files through libsandbox.
 * Same command line as sandbox-exec, so the existing launchers work with only the binary name swapped:
 *   sbinit -f profile.sb [-D KEY=VALUE]... command [args...]
 * sandbox_init_with_parameters is NOT in the public SDK header (only the deprecated sandbox_init is, named profiles only),
 * so it is declared here; flags 0 = profile is SBPL text. Undocumented, deprecated engine: measurement only, not an adoption.
 * Build: clang -O1 -Wall -o sbinit sbinit.c   (see build.sh). The sandbox is applied to this process, then it execs the command:
 * open fds (a pipe on fd 3) and the environment pass through unchanged. */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern int sandbox_init_with_parameters(const char *profile, uint64_t flags, const char *const parameters[], char **errorbuf);
extern void sandbox_free_error(char *errorbuf);

static void *must(void *p) { if (!p) { perror("sbinit"); exit(70); } return p; }   /* fail closed: never go on to exec */

int main(int argc, char **argv) {
  const char *file = NULL;
  const char *params[2 * 16 + 1];   /* up to 16 -D pairs */
  int np = 0, i = 1;
  for (; i < argc && argv[i][0] == '-'; i++) {
    if (!strcmp(argv[i], "-f") && i + 1 < argc) file = argv[++i];
    else if (!strcmp(argv[i], "-D") && i + 1 < argc && np < 32 /* entries: key + value */) {
      char *kv = must(strdup(argv[++i])), *eq = strchr(kv, '=');
      if (!eq) { fprintf(stderr, "sbinit: bad -D %s\n", argv[i]); return 64; }
      *eq = 0; params[np++] = kv; params[np++] = eq + 1;
    } else { fprintf(stderr, "usage: sbinit -f profile [-D k=v]... command [args]\n"); return 64; }
  }
  params[np] = NULL;
  if (!file || i >= argc) { fprintf(stderr, "usage: sbinit -f profile [-D k=v]... command [args]\n"); return 64; }
  FILE *fp = fopen(file, "r");
  if (!fp) { perror("sbinit: profile"); return 66; }
  size_t cap = 1 << 16, len = 0, n; char *prof = must(malloc(cap));
  while ((n = fread(prof + len, 1, cap - len - 1, fp)) > 0) { len += n; if (len + 1 >= cap) prof = must(realloc(prof, cap *= 2)); }
  if (ferror(fp)) { perror("sbinit: profile read"); return 66; }   /* a truncated profile is never applied */
  prof[len] = 0; fclose(fp);
  char *err = NULL;
  if (sandbox_init_with_parameters(prof, 0, params, &err) != 0) {
    fprintf(stderr, "sbinit: sandbox_init_with_parameters failed: %s\n", err ? err : "(no message)");
    if (err) sandbox_free_error(err);
    return 65;                      /* sandbox-exec also exits 65 on a profile error */
  }
  execvp(argv[i], argv + i);
  fprintf(stderr, "sbinit: execvp() of '%s' failed: %s\n", argv[i], strerror(errno));
  return 71;                        /* sandbox-exec exits 71 here too */
}
