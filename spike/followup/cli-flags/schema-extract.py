"""Task 2.1 throwaway: summarize the codex app-server protocol schema bundle (output of `codex app-server generate-json-schema`).
Usage: python3 -I schema-extract.py <schema-dir>"""
import json, os, sys
d = sys.argv[1]
s = json.load(open(os.path.join(d, "codex_app_server_protocol.schemas.json")))
req = json.load(open(os.path.join(d, "ClientRequest.json")))
methods = []
def walk(o):
    if isinstance(o, dict):
        p = o.get("properties")
        if isinstance(p, dict) and "method" in p:
            e = p["method"].get("enum") or [p["method"].get("const")]
            methods.append(e[0])
        for v in o.values(): walk(v)
    elif isinstance(o, list):
        for v in o: walk(v)
walk(req)
print("files in bundle:", sum(len(f) for _, _, f in os.walk(d)))
print("client request methods:", len(methods))
print("methods under account/*:")
for m in sorted(m for m in methods if m.startswith("account/")): print("  ", m)
defs = s["definitions"]
def find(o, name):
    if isinstance(o, dict):
        for k, v in o.items():
            if k == name: return v
            r = find(v, name)
            if r is not None: return r
    elif isinstance(o, list):
        for v in o:
            r = find(v, name)
            if r is not None: return r
print("CliAuthCredentialsStoreMode:", find(s, "CliAuthCredentialsStoreMode")["enum"])
for variant in find(s, "LoginAccountParams")["oneOf"]:
    t = variant["properties"]["type"]["enum"][0]
    fields = sorted(k for k in variant["properties"] if k != "type")
    mark = " | " + variant["description"] if "description" in variant else ""
    print("LoginAccountParams variant:", t, "fields:", fields, "required:", sorted(variant.get("required", [])), mark)
for n in ("ChatgptAuthTokensRefreshParams", "ChatgptAuthTokensRefreshResponse", "ChatgptAuthTokensRefreshReason"):
    r = find(s, n)
    if "description" in r: print(n, "description:", r["description"][:200])
    print(n + ":", sorted(r.get("properties", {})) or [(x.get("enum"), x.get("description")) for x in r.get("oneOf", [])], "required:", r.get("required"))
print("ServerRequest methods mentioning auth:", end=" ")
sr = json.load(open(os.path.join(d, "ServerRequest.json")))
sm = []
def walk2(o):
    if isinstance(o, dict):
        p = o.get("properties")
        if isinstance(p, dict) and "method" in p:
            e = p["method"].get("enum") or [p["method"].get("const")]
            sm.append(e[0])
        for v in o.values(): walk2(v)
    elif isinstance(o, list):
        for v in o: walk2(v)
walk2(sr)
print([m for m in sm if "uth" in m or "account" in m])
