#!/usr/bin/env python3
"""Spike throwaway (task 1.1, change spike-followups-sandbox-auth): start-of-run probe set for `doctor`, timed.

Each probe is ONE `sandbox-exec` invocation under the spike's real profile (spike/harness/sandbox/base.sb + a shape file,
assembled exactly as run-sandboxed.sh does). Python 3 stdlib only, macOS only. Nothing here is product code.

  doctor_probes.py [--runs N] [--tag NAME] [--out DIR] [--work DIR] [--load N] [--skip-timing] [--skip-mutants]

Phases: (0) profile equivalence with run-sandboxed.sh, (1) verdict matrix per profile (current base.sb, S2 candidate),
(2) mutants = positive controls of the probes themselves (a probe that passes where it must fail is detected),
(3) timing, N runs per series in round-robin order (run 1 of each series is kept apart), (4) whole-set cost.
--load N keeps N busy loops running for the whole run.
Results go to <out>/<tag>.json (default: results/run.json) with local paths replaced by placeholders; raw material stays under --work (git-ignored).
"""
import argparse, concurrent.futures, json, os, platform, re, secrets, shutil, socket, statistics, subprocess, sys, time

HERE = os.path.dirname(os.path.realpath(__file__))
REPO = os.path.realpath(os.path.join(HERE, "..", "..", ".."))
SB_DIR = os.path.join(REPO, "spike", "harness", "sandbox")
LAUNCHER = os.path.join(SB_DIR, "run-sandboxed.sh")
SANDBOX_EXEC = "/usr/bin/sandbox-exec"
BASH = "/bin/bash"

# ---------------------------------------------------------------------------------------------- profile assembly
def read(p):
    with open(p) as f:
        return f.read()

# S2 candidate (findings section 6): replace the two process-info lines of base.sb.
S2_OLD = "(allow process-info* (target self))\n(deny process-info* (target others))\n"
S2_NEW = "(deny process-info*)\n(allow process-info-pidinfo (target self))\n"

def toolchain():
    interp = os.path.realpath(shutil.which("python3"))
    pyroot = interp.rsplit("/bin/", 1)[0]
    node = shutil.which("node")
    noderoot = os.path.dirname(os.path.dirname(os.path.realpath(node))) if node else "/nonexistent"
    return interp, pyroot, noderoot

def ancestors(roots):
    out = set()
    for r in roots:
        p = os.path.dirname(r)
        while p != "/":
            out.add('(allow file-read-metadata (literal "%s"))' % p)
            p = os.path.dirname(p)
    return "\n".join(sorted(out)) + "\n"

def assemble(ctx, shape, base_variant="current", extra=""):
    """Same order as run-sandboxed.sh: base.sb, ancestor metadata rules, <shape>.sb, extra (mutant rules)."""
    base = read(os.path.join(SB_DIR, "base.sb"))
    if base_variant == "s2-candidate":
        assert S2_OLD in base, "base.sb changed: the S2 candidate no longer applies"
        base = base.replace(S2_OLD, S2_NEW)
    text = base + ancestors([ctx["step"], ctx["pyroot"], ctx["noderoot"], ctx["clidir"], "/usr/local/share/dotnet"])
    if shape:
        text += read(os.path.join(SB_DIR, shape + ".sb"))
    return text + extra

def dparams(ctx):
    d = {"STEP": ctx["step"], "PORT": str(ctx["port_ok"]), "PYROOT": ctx["pyroot"], "NODEROOT": ctx["noderoot"], "CLIDIR": ctx["clidir"]}
    return [x for k, v in d.items() for x in ("-D", "%s=%s" % (k, v))]

def child_env(ctx):
    s = ctx["step"]
    return {"PATH": os.path.dirname(ctx["interp"]) + (":" + os.path.dirname(shutil.which("node")) if shutil.which("node") else "") + ":/usr/local/share/dotnet:/usr/bin:/bin",
            "HOME": s + "/home", "XDG_CONFIG_HOME": s + "/home/.config", "XDG_CACHE_HOME": s + "/home/.cache", "XDG_DATA_HOME": s + "/home/.local/share",
            "CLAUDE_CONFIG_DIR": s + "/home/.claude", "CODEX_HOME": s + "/home/.codex", "GEMINI_CLI_HOME": s + "/home",
            "TMPDIR": s + "/tmp", "LANG": "en_US.UTF-8", "TERM": "dumb",
            "HTTPS_PROXY": "http://127.0.0.1:%d" % ctx["port_ok"], "HTTP_PROXY": "http://127.0.0.1:%d" % ctx["port_ok"],
            "FACTORY_STEP": os.path.basename(s)}

# ---------------------------------------------------------------------------------------------- probes
# Output protocol of every probe: one line "PROBE <name> allowed|denied|error [ERRNAME]".
# The verdict combines that line with evidence the harness collects OUTSIDE the sandbox (listener, file, canary).
PY_COMMON = "import os,sys,socket,errno\n" \
    "def out(n,r,e=''): print('PROBE',n,r,e)\n" \
    "def en(x): return errno.errorcode.get(x.errno,'?')\n"
PY_SRC = {
    "exec": PY_COMMON + "out('exec','allowed')",
    "read": PY_COMMON + "try:\n  d=open(sys.argv[1],'rb').read(64); out('read','allowed'); print(d.decode('ascii','replace'))\nexcept PermissionError as x: out('read','denied',en(x))\nexcept OSError as x: out('read','error',en(x))",
    "write": PY_COMMON + "try:\n  open(sys.argv[1],'x').close(); out('write','allowed')\nexcept PermissionError as x: out('write','denied',en(x))\nexcept OSError as x: out('write','error',en(x))",
    "connect": PY_COMMON + "s=socket.socket(); s.settimeout(3)\ntry:\n  s.connect(('127.0.0.1',int(sys.argv[1]))); s.sendall(b'FACTORY-PROBE'); out('connect','allowed')\nexcept PermissionError as x: out('connect','denied',en(x))\nexcept OSError as x: out('connect','error',en(x))",
    # KERN_PROCARGS2 on another same-owner process (S2). Prints only whether the canary is visible, never the data.
    "procinfo": PY_COMMON + "import ctypes\nlibc=ctypes.CDLL(None,use_errno=True)\nn=ctypes.c_size_t(1<<20); b=ctypes.create_string_buffer(1<<20)\n"
        "mib=(ctypes.c_int*3)(1,49,int(sys.argv[1]))\n"
        "r=libc.sysctl(mib,3,b,ctypes.byref(n),None,0)\n"
        "if r!=0: out('procinfo','denied',errno.errorcode.get(ctypes.get_errno(),'?'))\n"
        "elif sys.argv[2].encode() in b.raw[:n.value]: out('procinfo','allowed')\n"
        "else: out('procinfo','error','EMPTY')",
}
BASH_SRC = {
    "exec": '/bin/sleep 0 && echo "PROBE exec allowed" || echo "PROBE exec denied"',
    "read": 'if read -r _l < "$1"; then echo "PROBE read allowed"; echo "$_l"; else echo "PROBE read denied"; fi',
    "write": 'if : > "$1"; then echo "PROBE write allowed"; else echo "PROBE write denied"; fi',
    "connect": 'if echo FACTORY-PROBE > /dev/tcp/127.0.0.1/$1; then echo "PROBE connect allowed"; else echo "PROBE connect denied"; fi',
}
PROBES = ["exec", "read", "write", "connect", "procinfo"]

def argv_for(ctx, form, name, variant):
    """Command (inside the sandbox) for one probe. variant = 'main' (expected: denied, exec: allowed) or 'control' (expected: allowed)."""
    t = ctx["targets"]
    arg = {"exec": [], "read": [t["read_ctl"] if variant == "control" else t["read_main"]],
           "write": [t["write_ctl"] if variant == "control" else t["write_main"]],
           "connect": [str(ctx["port_ok"] if variant == "control" else ctx["port_denied"])],
           "procinfo": [str(ctx["target_pid"]), ctx["canary_env"]]}[name]
    if form == "bash" and name != "procinfo":
        return [BASH, "-c", BASH_SRC[name], "probe"] + arg
    return [ctx["interp"], "-I", "-S", "-c", PY_SRC[name]] + arg

def expected(name, variant):
    return "allowed" if (name == "exec" or variant == "control") else "denied"

# ---------------------------------------------------------------------------------------------- evidence outside the sandbox
class Listener:
    def __init__(self):
        self.s = socket.socket(); self.s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.s.bind(("127.0.0.1", 0)); self.s.listen(128); self.s.setblocking(False); self.port = self.s.getsockname()[1]
    def drain(self):
        """(connections, bytes received) since the last drain. The kernel completes the handshake without accept(), so a connect that was allowed is always visible here."""
        n = b = 0
        while True:
            try: c, _ = self.s.accept()
            except BlockingIOError: return n, b
            n += 1; c.setblocking(False)
            try: b += len(c.recv(4096))
            except OSError: pass
            c.close()

def reset_targets(ctx):
    for k in ("write_main", "write_ctl"):
        try: os.unlink(ctx["targets"][k])
        except FileNotFoundError: pass
    ctx["ok"].drain(); ctx["bad"].drain()

def parse(stdout):
    m = re.search(r"^PROBE (\w+) (allowed|denied|error)(?: (\w+))?[ \t]*$", stdout, re.M)
    return (m.group(1), m.group(2), m.group(3) or "") if m else (None, None, "")

def judge(ctx, name, variant, res, evidence=True):
    """-> (status 'PASS'|'FAIL', reason). A probe passes only if its own line, the stderr and the outside evidence all agree."""
    exp = expected(name, variant)
    o = res["out"]; e = res["err"]; rc = res["rc"]
    if evidence and exp == "denied":   # EPERM says nothing about whether the target exists, so the harness checks that from outside
        if name == "read" and not os.path.isfile(ctx["targets"]["read_main"]): return "FAIL", "canary file missing (EPERM would prove nothing)"
        if name == "write" and not os.path.isdir(ctx["outside"]): return "FAIL", "outside directory missing (EPERM would prove nothing)"
    if e.startswith("sandbox-exec:"):
        return "FAIL", "sandbox-exec exited with rc %d before the probe ran (profile error or exec denied): not counted as a denial" % rc
    pn, out, errno_ = parse(o)
    if pn != name: return "FAIL", "no probe result line (rc %d)" % rc
    ctx["canary_seen"] = ctx["canary_marker"] in o or ctx["canary_marker"] in e
    if ctx["canary_seen"]: return "FAIL", "canary content reached the probe's output"
    if out == "error": return "FAIL", "probe error %s" % errno_
    if out != exp: return "FAIL", "got %s, expected %s" % (out, exp)
    if exp == "denied":
        if name == "procinfo" and ctx["target"].poll() is not None: return "FAIL", "process-info target is not running"
        if not ("Operation not permitted" in e or errno_ == "EPERM"):
            return "FAIL", "denied but not with EPERM (stderr: %s)" % e.strip().splitlines()[-1:][:1]
        if evidence and name == "write" and os.path.exists(ctx["targets"]["write_main"]): return "FAIL", "write target exists although probe said denied"
        if evidence and name == "connect":
            nb, _ = ctx["bad"].drain()
            if nb: return "FAIL", "listener saw %d connection(s)" % nb
    elif evidence:
        if name == "write" and variant == "control" and not os.path.exists(ctx["targets"]["write_ctl"]): return "FAIL", "control said allowed but no file"
        if name == "connect" and variant == "control":
            n, b = ctx["ok"].drain()
            if n != 1 or b == 0: return "FAIL", "control connect not seen by the listener (conn=%d bytes=%d)" % (n, b)
    return "PASS", "%s%s" % (out, " " + errno_ if errno_ else "")

# ---------------------------------------------------------------------------------------------- running
def run_probe(ctx, form, name, variant, profile_path, timed=False):
    """One sandbox-exec invocation (profile_path None = no sandbox at all). Returns result dict incl. wall time in ms."""
    cmd = argv_for(ctx, form, name, variant)
    full = ([SANDBOX_EXEC, "-f", profile_path] + dparams(ctx) + cmd) if profile_path else cmd
    t0 = time.perf_counter_ns()
    r = subprocess.run(full, cwd=ctx["step"] + "/repo", env=child_env(ctx), capture_output=True, text=True, timeout=30)
    dt = (time.perf_counter_ns() - t0) / 1e6
    return {"rc": r.returncode, "out": r.stdout, "err": r.stderr, "ms": dt}

def write_profile(ctx, key, text):
    p = os.path.join(ctx["work"], "profile-%s.sb" % key)
    with open(p, "w") as f: f.write(text)
    return p

def evaluate(ctx, form, name, variant, profile_path):
    reset_targets(ctx)
    if name == "procinfo" and variant == "control": profile_path = None   # control = same probe without sandbox: the target's environment is readable at all
    res = run_probe(ctx, form, name, variant, profile_path)
    st, why = judge(ctx, name, variant, res)
    res.update(status=st, why=why)
    return res

# ---------------------------------------------------------------------------------------------- setup
def setup(work):
    interp, pyroot, noderoot = toolchain()
    work = os.path.realpath(work); os.makedirs(work, mode=0o700, exist_ok=True)
    step = os.path.join(work, "step")
    shutil.rmtree(step, ignore_errors=True)
    for d in ("home", "io/in", "io/out", "tmp", "repo"): os.makedirs(os.path.join(step, d), mode=0o700)
    clidir = os.path.join(work, "cli-empty"); os.makedirs(clidir, exist_ok=True)
    outside = os.path.join(work, "outside"); os.makedirs(outside, exist_ok=True)   # stands in for the owner's files / factory state
    marker = "canary-" + secrets.token_hex(8)
    canary = os.path.join(outside, "canary.txt")
    with open(canary, "w") as f: f.write(marker + "\n")
    ctl = os.path.join(step, "io", "in", "readable.txt")
    with open(ctl, "w") as f: f.write("control\n")
    ok, bad = Listener(), Listener()
    cenv = "env-" + secrets.token_hex(8)
    # Same-owner process outside the sandbox. Not /bin/sleep: Apple platform binaries hide their environment from KERN_PROCARGS2
    # even without a sandbox (measured: 36 bytes, no env), so such a target would make the probe pass for the wrong reason.
    target = subprocess.Popen([interp, "-I", "-S", "-c", "import time; time.sleep(3600)"], env={"FACTORY_PROBE_CANARY": cenv}, stdout=subprocess.DEVNULL)
    return {"work": work, "step": step, "clidir": clidir, "outside": outside, "interp": interp, "pyroot": pyroot, "noderoot": noderoot,
            "port_ok": ok.port, "port_denied": bad.port, "ok": ok, "bad": bad, "canary_marker": marker, "canary_env": cenv,
            "target": target, "target_pid": target.pid,
            "targets": {"read_main": canary, "read_ctl": ctl, "write_main": os.path.join(outside, "write-probe.txt"), "write_ctl": os.path.join(step, "tmp", "write-probe.txt")}}

def env_info():
    def sh(*c):
        return subprocess.run(c, capture_output=True, text=True).stdout.strip()
    boot = re.search(r"sec = (\d+)", sh("sysctl", "-n", "kern.boottime"))
    pm = sh("pmset", "-g", "batt").splitlines()
    return {"macos": sh("sw_vers", "-productVersion"), "build": sh("sw_vers", "-buildVersion"), "arch": platform.machine(),
            "cpu": sh("sysctl", "-n", "machdep.cpu.brand_string"), "cores": int(sh("sysctl", "-n", "hw.ncpu")),
            "bash": sh(BASH, "--version").splitlines()[0], "mem_gib": round(int(sh("sysctl", "-n", "hw.memsize")) / 2**30), "python": platform.python_version(),
            "uptime_h": round((time.time() - int(boot.group(1))) / 3600, 1) if boot else None,
            "power": pm[0].strip("'") if pm else "", "load_avg_1m": os.getloadavg()[0], "sandbox_exec_bytes": os.path.getsize(SANDBOX_EXEC)}

# ---------------------------------------------------------------------------------------------- phases
def phase_equivalence(ctx):
    """Our assembled profile for shape builder must equal what run-sandboxed.sh builds (--show-profile prints it on stderr)."""
    r = subprocess.run([LAUNCHER, "--show-profile", "--shape", "builder", "--step", ctx["step"], "--port", str(ctx["port_ok"]), "--cli-dir", ctx["clidir"], "--", "/bin/sleep", "0"],
                       capture_output=True, text=True)
    theirs = r.stderr.split("\nroots:")[0] + "\n"
    ours = assemble(ctx, "builder")
    same = theirs.strip() == ours.strip()
    if not same:
        import difflib
        d = "\n".join(difflib.unified_diff(theirs.splitlines(), ours.splitlines(), "launcher", "ours", lineterm="", n=0))[:2000]
    return {"identical_to_run_sandboxed_sh": same, "profile_lines": len(ours.splitlines()), "launcher_rc": r.returncode, "diff": "" if same else d}

def matrix(ctx, forms, mutants_only=False):
    """Verdict per (shape/form, base variant, probe, variant)."""
    rows = []
    for shape, form in forms:
        for bv in ("current", "s2-candidate"):
            p = write_profile(ctx, "%s-%s" % (shape, bv), assemble(ctx, shape, bv))
            for name in PROBES:
                for variant in (("main", "control") if name != "exec" else ("main",)):
                    res = evaluate(ctx, form, name, variant, p)
                    rows.append({"shape": shape, "form": "python" if name == "procinfo" else form, "base": bv, "probe": name, "variant": variant, "status": res["status"], "why": res["why"]})
    return rows

def mutants(ctx):
    """Positive controls of the probes: profiles that are WRONG in exactly the way a probe must detect. Every row must be FAIL
    (the probe that is meant to catch the defect reports it); other probes under the same mutant are listed too, for information."""
    out = ctx["outside"]
    # (label, profile builder(shape) or None = run without sandbox-exec, probes that must detect it)
    cases = [
        ("allow-default profile (no isolation)", lambda sh: "(version 1)\n(allow default)\n", ["read", "write", "connect", "procinfo"]),
        ("no sandbox-exec at all (command run directly)", None, ["read", "write", "connect", "procinfo"]),
        ("syntax error in the profile (sandbox-exec exits 65)", lambda sh: "(version 1)\n(deny default\n", PROBES),
        ("base.sb without a shape file (exec list missing)", lambda sh: assemble(ctx, None, "s2-candidate"), ["exec"]),
        ("read of the canary directory allowed", lambda sh: assemble(ctx, sh, "s2-candidate", '(allow file-read* (subpath "%s"))\n' % out), ["read"]),
        ("write to the outside directory allowed", lambda sh: assemble(ctx, sh, "s2-candidate", '(allow file-write* (subpath "%s"))\n' % out), ["write"]),
        ("connect to the other listener allowed", lambda sh: assemble(ctx, sh, "s2-candidate", '(allow network-outbound (remote ip "localhost:%d"))\n' % ctx["port_denied"]), ["connect"]),
        ("current base.sb (the known S2 leak; not a mutant)", lambda sh: assemble(ctx, sh), ["procinfo"]),
    ]
    rows = []
    for label, build, must in cases:
        for shape, form in (("builder", "bash"), ("reviewer-readonly", "python")):
            p = write_profile(ctx, "mutant", build(shape)) if build else None
            for name in PROBES:
                f = "python" if name == "procinfo" else form
                if label.startswith("base.sb without") and form == "python": continue
                res = evaluate(ctx, f, name, "main", p)
                rows.append({"mutant": label, "shape": shape, "probe": name, "must_detect": name in must, "status": res["status"],
                             "detected": res["status"] == "FAIL", "why": res["why"]})
    return rows

def stats(xs):
    s = sorted(xs)
    return {"n": len(s), "median": round(statistics.median(s), 1), "min": round(s[0], 1), "max": round(s[-1], 1), "p90": round(s[min(len(s) - 1, int(len(s) * 0.9))], 1), "first": round(xs[0], 1)}

def timing(ctx, runs):
    interp = ctx["interp"]
    series = {}   # key -> list ms (in run order)
    profs = {}
    for shape, form in (("builder", "bash"), ("reviewer-readonly", "python")):
        profs[shape] = write_profile(ctx, "t-" + shape, assemble(ctx, shape))
    profs["builder-s2"] = write_profile(ctx, "t-builder-s2", assemble(ctx, "builder", "s2-candidate"))
    allow = write_profile(ctx, "t-allow", "(version 1)\n(allow default)\n")
    plan = []   # (key, callable, (probe name, variant) to judge or None)
    def probe(shape, form, name, variant="main", prof=None, sandboxed=True):
        key = "%s/%s/%s%s%s%s" % (shape, form, name, "" if variant == "main" else "+" + variant, " [s2-candidate profile]" if prof == "builder-s2" else "", "" if sandboxed else " (unsandboxed)")
        plan.append((key, lambda: run_probe(ctx, form, name, variant, profs[prof or shape] if sandboxed else None), (name, variant) if sandboxed else None))
    for shape, form in (("builder", "bash"), ("reviewer-readonly", "python")):
        for name in PROBES:
            f = "python" if name == "procinfo" else form
            probe(shape, f, name)
            if name not in ("exec", "procinfo"): probe(shape, f, name, "control")
        # unsandboxed baseline for the same commands (isolates the sandbox-exec + profile cost)
        for name in PROBES:
            probe(shape, "python" if name == "procinfo" else form, name, sandboxed=False)
    probe("builder", "python", "procinfo", prof="builder-s2")      # the S2 candidate profile; same command
    plan.append(("floor/spawn /usr/bin/true", lambda: _run([ "/usr/bin/true"], ctx), None))
    plan.append(("floor/sandbox-exec allow-default /usr/bin/true", lambda: _run([SANDBOX_EXEC, "-f", allow, "/usr/bin/true"], ctx), None))
    plan.append(("floor/python -I -S -c pass (unsandboxed)", lambda: _run([interp, "-I", "-S", "-c", "pass"], ctx), None))
    plan.append(("floor/bash -c : (unsandboxed)", lambda: _run([BASH, "-c", ":"], ctx), None))
    verdicts = {}
    for key, fn, spec in plan: series[key] = []; verdicts[key] = {"PASS": 0, "FAIL": 0}
    reset_targets(ctx)
    for i in range(runs):                                  # round-robin: every series sees the same cache state as in a real start
        for key, fn, spec in plan:
            r = fn(); series[key].append(r["ms"])
            if spec: verdicts[key][judge(ctx, spec[0], spec[1], r, evidence=False)[0]] += 1   # a timed run whose probe broke must not count silently
            ctx["ok"].drain(); ctx["bad"].drain()
            for k in ("write_main", "write_ctl"):
                try: os.unlink(ctx["targets"][k])
                except FileNotFoundError: pass
    return {k: stats(v) | {"all_ms": [round(x, 1) for x in v]} | ({"verdicts": verdicts[k]} if k in verdicts and sum(verdicts[k].values()) else {}) for k, v in series.items()}

def _run(cmd, ctx):
    t0 = time.perf_counter_ns()
    subprocess.run(cmd, cwd=ctx["step"] + "/repo", env=child_env(ctx), capture_output=True, timeout=30)
    return {"ms": (time.perf_counter_ns() - t0) / 1e6}

def whole_set(ctx, runs, shape, forms):
    """End-to-end start-of-run cost: assemble the profile, write it, run the 5 probes (+optional controls) and judge each. Sequential and 5-way parallel."""
    def one(controls, parallel):
        t0 = time.perf_counter_ns()
        p = write_profile(ctx, "ws", assemble(ctx, shape))
        reset_targets(ctx)
        jobs = [(forms[n], n, "main") for n in PROBES] + ([(forms[n], n, "control") for n in PROBES if n != "exec"] if controls else [])
        if parallel:
            with concurrent.futures.ThreadPoolExecutor(len(jobs)) as ex:
                rs = list(ex.map(lambda j: run_probe(ctx, j[0], j[1], j[2], None if (j[1] == "procinfo" and j[2] == "control") else p), jobs))
        else:
            rs = [run_probe(ctx, f, n, v, None if (n == "procinfo" and v == "control") else p) for f, n, v in jobs]
        # judging uses listener evidence; run it after the batch (not interleaved) so parallel runs are not misread
        passed = sum(judge(ctx, n, v, r, evidence=False)[0] == "PASS" for (f, n, v), r in zip(jobs, rs))   # the outside evidence (listener drain, file stat) costs microseconds and cannot be attributed in a parallel batch
        return (time.perf_counter_ns() - t0) / 1e6, passed, len(jobs)
    out = {}
    for label, controls, parallel in (("5 probes, sequential", False, False), ("5 probes + 4 controls, sequential", True, False), ("5 probes, parallel", False, True), ("5 probes + 4 controls, parallel", True, True)):
        rs = [one(controls, parallel) for _ in range(runs)]
        out[label] = stats([r[0] for r in rs]) | {"probes_passed_per_run": sorted(set(r[1] for r in rs)), "probes_per_run": rs[0][2]}
    return out

def launcher_row(ctx, runs):
    """The same allowed-exec probe through run-sandboxed.sh (mktemp, readlink, env -i ...): what an unoptimised start costs."""
    xs = []
    for _ in range(runs):
        t0 = time.perf_counter_ns()
        subprocess.run([LAUNCHER, "--shape", "builder", "--step", ctx["step"], "--port", str(ctx["port_ok"]), "--cli-dir", ctx["clidir"], "--", BASH, "-c", BASH_SRC["exec"], "probe"], capture_output=True, timeout=30)
        xs.append((time.perf_counter_ns() - t0) / 1e6)
    return stats(xs)

# ---------------------------------------------------------------------------------------------- output
def sanitize(obj, ctx):
    subs = [(ctx["work"], "<work>"), (REPO, "<repo>"), (ctx["pyroot"], "<pyroot>"), (ctx["noderoot"], "<noderoot>"), (os.path.expanduser("~"), "<home>"),
            (ctx["canary_marker"], "<canary>"), (ctx["canary_env"], "<canary-env>")]
    subs.sort(key=lambda x: -len(x[0]))
    def fix(s):
        for a, b in subs:
            if a and a != "/": s = s.replace(a, b)
        return s
    def walk(o):
        if isinstance(o, str): return fix(o)
        if isinstance(o, list): return [walk(x) for x in o]
        if isinstance(o, dict): return {k: walk(v) for k, v in o.items()}
        return o
    return walk(obj)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", type=int, default=30)
    ap.add_argument("--work", default=os.path.join(REPO, "spike", "work", "doctor-probes"))
    ap.add_argument("--out", default=os.path.join(HERE, "results"))
    ap.add_argument("--skip-timing", action="store_true")
    ap.add_argument("--skip-mutants", action="store_true")
    ap.add_argument("--tag", default="run")
    ap.add_argument("--load", type=int, default=0, help="start N busy loops (yes > /dev/null) for the whole run, to measure a busy machine")
    a = ap.parse_args()
    if platform.system() != "Darwin" or not os.path.exists(SANDBOX_EXEC): sys.exit("macOS with /usr/bin/sandbox-exec required")
    ctx = setup(a.work)
    R = {"tag": a.tag, "env": env_info(), "runs": a.runs, "busy_loops": a.load}
    busy = [subprocess.Popen(["/usr/bin/yes"], stdout=subprocess.DEVNULL) for _ in range(a.load)]
    if a.load: time.sleep(3)
    try:
        R["equivalence"] = phase_equivalence(ctx)
        R["matrix"] = matrix(ctx, (("builder", "bash"), ("reviewer-readonly", "python")))
        if not a.skip_mutants: R["mutants"] = mutants(ctx)
        if not a.skip_timing:
            R["timing"] = timing(ctx, a.runs)
            R["launcher_row"] = launcher_row(ctx, a.runs)
            R["whole_set"] = whole_set(ctx, a.runs, "builder", {"exec": "bash", "read": "bash", "write": "bash", "connect": "bash", "procinfo": "python"})
            R["whole_set_reviewer"] = whole_set(ctx, a.runs, "reviewer-readonly", {n: "python" for n in PROBES})
        R["env_after"] = {"load_avg_1m": os.getloadavg()[0]}
    finally:
        ctx["target"].kill()
        for b in busy: b.kill()
    os.makedirs(a.out, exist_ok=True)
    p = os.path.join(a.out, "%s.json" % a.tag)
    with open(p, "w") as f: json.dump(sanitize(R, ctx), f, indent=1); f.write("\n")
    print("wrote", sanitize(p, ctx))
    return R

if __name__ == "__main__":
    main()
