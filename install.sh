#!/usr/bin/env bash
# Insane Host Panel installer v3 (Ubuntu / Debian)
# ----------------------------------------------------------------
# Theme: Fire/Ember, Insane Host logo + credits, IP alias column
# Credits: Insane Host
# ----------------------------------------------------------------
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "root se chalao (sudo)"; exit 1; }

apt-get update
apt-get install -y curl wget gpg apt-transport-https python3 python3-flask python3-waitress
mkdir -p /etc/apt/keyrings
curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public | gpg --dearmor --yes -o /etc/apt/keyrings/adoptium.gpg
. /etc/os-release
echo "deb [signed-by=/etc/apt/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb $VERSION_CODENAME main" > /etc/apt/sources.list.d/adoptium.list
apt-get update
for v in 8 17 21 25; do apt-get install -y "temurin-$v-jdk" || echo "Java $v skip"; done

id insane &>/dev/null || useradd -m -s /usr/sbin/nologin insane
mkdir -p /opt/insanehost
cat > /opt/insanehost/panel.py <<'IHPY'
#!/usr/bin/env python3
"""Insane Host Panel v3 - Minecraft server panel. Credits: Insane Host"""
import os, re, urllib.parse, json, glob, time, shutil, signal, secrets, threading, subprocess, urllib.request
from collections import deque
from flask import Flask, request, session, jsonify, abort
from werkzeug.security import generate_password_hash, check_password_hash

BASE = os.environ.get("IH_DATA", os.path.expanduser("~/insanehost-data"))
MANIFEST = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
os.makedirs(BASE, exist_ok=True)


def load_secret():
    p = BASE + "/secret.key"
    if os.path.isfile(p):
        with open(p) as f:
            return f.read().strip()
    s = secrets.token_hex(32)
    with open(p, "w") as f:
        f.write(s)
    os.chmod(p, 0o600)
    return s


app = Flask(__name__)
app.secret_key = load_secret()
app.config.update(SESSION_COOKIE_SAMESITE="Strict", MAX_CONTENT_LENGTH=512 * 1024 * 1024)
procs, logs, status = {}, {}, {}
lock = threading.Lock()


def all_servers():
    return [s for s in sorted(os.listdir(BASE)) if os.path.isfile(f"{BASE}/{s}/ih.json")]


def folder(sid):
    p = os.path.join(BASE, sid)
    if not re.fullmatch(r"[a-z0-9\-]{1,30}", sid) or not os.path.isfile(p + "/ih.json"):
        abort(404)
    return p


def safe(sid, rel):
    root = os.path.realpath(folder(sid))
    p = os.path.realpath(os.path.join(root, rel.lstrip("/")))
    if p != root and not p.startswith(root + os.sep):
        abort(403)
    return p


def meta(sid):
    with open(folder(sid) + "/ih.json") as f:
        return json.load(f)


def running(sid):
    return sid in procs and procs[sid].poll() is None


def fetch(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "InsaneHostPanel/3.0"}), timeout=60)


def get_json(url):
    with fetch(url) as r:
        return json.load(r)


def download(url, dest):
    with fetch(url) as r, open(dest + ".part", "wb") as f:
        shutil.copyfileobj(r, f)
    os.replace(dest + ".part", dest)


def save(path, data):
    with open(path, "w") as f:
        json.dump(data, f)


def read_json(name):
    try:
        with open(BASE + "/" + name) as f:
            return json.load(f)
    except (FileNotFoundError, ValueError):
        return {}


def users():
    return read_json("users.json")


def nodes():
    return read_json("nodes.json")


def check_admin(pw):
    try:
        with open(BASE + "/admin.hash") as f:
            return check_password_hash(f.read(), pw)
    except FileNotFoundError:
        return pw == "admin"


def rss_mb(sid):
    try:
        with open(f"/proc/{procs[sid].pid}/status") as f:
            for line in f:
                if line.startswith("VmRSS"):
                    return int(line.split()[1]) // 1024
    except Exception:
        pass
    return 0


def install(sid, version, software):
    try:
        status[sid] = "installing"
        logs[sid] = deque([f"Installing {software} {version} ..."], 500)
        entry = next(v for v in get_json(MANIFEST)["versions"] if v["id"] == version)
        info = get_json(entry["url"])
        major = info.get("javaVersion", {}).get("majorVersion", 8)
        if software == "paper":
            b = get_json(f"https://fill.papermc.io/v3/projects/paper/versions/{version}/builds/latest")
            url = b["downloads"]["server:default"]["url"]
        elif software == "fabric":
            api = "https://meta.fabricmc.net/v2/versions"
            loader = get_json(f"{api}/loader/{version}")[0]["loader"]["version"]
            inst = get_json(f"{api}/installer")[0]["version"]
            url = f"{api}/loader/{version}/{loader}/{inst}/server/jar"
        else:
            url = info["downloads"]["server"]["url"]
        download(url, folder(sid) + "/server.jar")
        m = meta(sid)
        m.update(version=version, software=software, java=17 if major == 16 else major)
        save(folder(sid) + "/ih.json", m)
        logs[sid].append("Install complete. Ab Start dabao.")
    except Exception as e:
        logs[sid] = deque([f"Install error: {e!r}"], 500)
    finally:
        status.pop(sid, None)


def begin_install(sid, version, software):
    status[sid] = "installing"
    threading.Thread(target=install, args=(sid, version, software), daemon=True).start()


def reader(sid, p):
    for line in p.stdout:
        logs[sid].append(line.rstrip())


def start(sid):
    with lock:
        if running(sid) or sid in status:
            return
        m = meta(sid)
        logs[sid] = deque(maxlen=500)
        if not os.path.isfile(folder(sid) + "/server.jar"):
            logs[sid].append("server.jar nahi mili. Version tab se dobara install karo.")
            return
        found = glob.glob(f"/usr/lib/jvm/temurin-{m.get('java')}-*/bin/java")
        if not found:
            logs[sid].append(f"Java {m.get('java')} installed nahi hai")
            return
        p = subprocess.Popen([found[0], f"-Xms{min(512, m['ram'])}M", f"-Xmx{m['ram']}M", "-jar", "server.jar", "nogui"],
                             cwd=folder(sid), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, errors="replace")
        procs[sid] = p
        threading.Thread(target=reader, args=(sid, p), daemon=True).start()


def send(sid, cmd):
    if running(sid):
        try:
            procs[sid].stdin.write(cmd.replace("\n", " ") + "\n")
            procs[sid].stdin.flush()
        except Exception:
            pass


def _err(code, msg):
    def h(e):
        return jsonify(error=msg), code
    return h


for _c, _m in ((401, "Login karo"), (403, "Allowed nahi hai"), (404, "Nahi mila"), (405, "Method galat"), (413, "File bohot badi hai")):
    app.register_error_handler(_c, _err(_c, _m))


@app.before_request
def auth():
    if request.path in ("/", "/api/login"):
        return
    u = session.get("user")
    if not u or (u != "admin" and u not in users()):
        abort(401)
    if u == "admin":
        if not os.path.exists(BASE + "/admin.hash") and request.path not in ("/api/me", "/api/password", "/api/logout"):
            abort(403)
        return
    sid = (request.view_args or {}).get("sid")
    if sid and meta(sid).get("owner") != u:
        abort(403)
    if (request.path in ("/api/users", "/api/nodes")
            or (request.path == "/api/servers" and request.method == "POST")
            or request.path.endswith("/delete") or request.path.endswith("/alias")):
        abort(403)


@app.post("/api/login")
def login():
    d = request.get_json(silent=True) or {}
    name, pw = d.get("user", ""), d.get("password", "")
    if name == "admin":
        ok = check_admin(pw)
    else:
        ok = name in users() and check_password_hash(users()[name], pw)
    if not ok:
        time.sleep(2)
        abort(401)
    session["user"] = name
    return jsonify(ok=True)


@app.get("/api/me")
def me():
    return jsonify(user=session["user"], change=session["user"] == "admin" and not os.path.exists(BASE + "/admin.hash"))


@app.post("/api/password")
def password():
    new = (request.get_json(silent=True) or {}).get("password", "")
    if len(new) < 8:
        return jsonify(error="Kam se kam 8 characters ka password do"), 400
    if session["user"] == "admin":
        with open(BASE + "/admin.hash", "w") as f:
            f.write(generate_password_hash(new))
    else:
        u = users()
        u[session["user"]] = generate_password_hash(new)
        save(BASE + "/users.json", u)
    return jsonify(ok=True)


@app.post("/api/logout")
def logout():
    session.clear()
    return jsonify(ok=True)


@app.route("/api/nodes", methods=["GET", "POST", "DELETE"])
def manage_nodes():
    n = nodes()
    if request.method == "GET":
        return jsonify(n)
    d = request.get_json(silent=True) or {}
    name = d.get("name", "").strip()
    if request.method == "DELETE":
        if any(meta(s).get("node") == name for s in all_servers()):
            return jsonify(error="Pehle is node ke servers delete karo"), 400
        n.pop(name, None)
    else:
        try:
            mem, first, last = int(d.get("memory") or 0), int(d.get("first") or 0), int(d.get("last") or 0)
        except ValueError:
            return jsonify(error="Numbers sahi likho"), 400
        if not name or name in n or mem < 512 or not 1024 <= first <= last <= 65535:
            return jsonify(error="Naya name, memory >= 512 aur sahi port range do"), 400
        n[name] = {"location": d.get("location", "")[:60], "description": d.get("description", "")[:100],
                   "memory": mem, "first": first, "last": last}
    save(BASE + "/nodes.json", n)
    return jsonify(ok=True)


@app.route("/api/users", methods=["GET", "POST", "DELETE"])
def manage_users():
    u = users()
    if request.method == "GET":
        return jsonify(sorted(u))
    d = request.get_json(silent=True) or {}
    name = d.get("user", "")
    if request.method == "DELETE":
        u.pop(name, None)
    elif not re.fullmatch(r"[a-z0-9]{3,20}", name) or name == "admin" or name in u or len(d.get("password", "")) < 8:
        return jsonify(error="Naya username (3-20, a-z 0-9) aur 8+ password do"), 400
    else:
        u[name] = generate_password_hash(d["password"])
    save(BASE + "/users.json", u)
    return jsonify(ok=True)


@app.get("/api/servers")
def servers():
    out = []
    for sid in all_servers():
        m = meta(sid)
        if session["user"] != "admin" and m.get("owner") != session["user"]:
            continue
        state = status.get(sid) or ("online" if running(sid) else "offline")
        out.append({"id": sid, "state": state, "used": rss_mb(sid) if state == "online" else 0, **m})
    return jsonify(out)


@app.post("/api/servers")
def create():
    d = request.get_json(silent=True) or {}
    sid = re.sub(r"[^a-z0-9\-]", "-", d.get("name", "").lower().strip())[:30]
    version, software, owner = d.get("version", "").strip(), d.get("software", "vanilla"), d.get("owner") or "admin"
    try:
        ram, port = int(d.get("ram", 2048)), int(d.get("port", 25565))
    except ValueError:
        return jsonify(error="RAM aur port number hone chahiye"), 400
    if software not in ("vanilla", "paper", "fabric") or (owner != "admin" and owner not in users()):
        return jsonify(error="Software ya owner ghalat hai"), 400
    if not sid or not version or not d.get("eula") or ram < 512 or not 1024 <= port <= 65535:
        return jsonify(error="Name, version, RAM >= 512, port aur EULA check karo"), 400
    node = nodes().get(d.get("node"))
    if not node or not node["first"] <= port <= node["last"]:
        return jsonify(error="Node chuno aur port node ki range mein rakho"), 400
    metas = [meta(s) for s in all_servers()]
    used = {m["port"] for m in metas}
    if sum(m["ram"] for m in metas if m.get("node") == d["node"]) + ram > node["memory"]:
        return jsonify(error="Node ki memory poori ho gayi"), 400
    path = f"{BASE}/{sid}"
    if os.path.exists(path) or port in used:
        return jsonify(error="Ye name ya port pehle se use mein hai"), 400
    os.makedirs(path)
    save(path + "/ih.json", {"version": version, "ram": ram, "port": port, "software": software, "owner": owner,
                             "node": d["node"], "alias": str(d.get("alias", "")).strip()[:60]})
    with open(path + "/eula.txt", "w") as f:
        f.write("eula=true\n")
    with open(path + "/server.properties", "w") as f:
        f.write(f"server-port={port}\n")
    begin_install(sid, version, software)
    return jsonify(ok=True)


@app.post("/api/<sid>/alias")
def alias(sid):
    m = meta(sid)
    m["alias"] = str((request.get_json(silent=True) or {}).get("alias", "")).strip()[:60]
    save(folder(sid) + "/ih.json", m)
    return jsonify(ok=True)


@app.post("/api/<sid>/power/<action>")
def power(sid, action):
    folder(sid)
    if action == "start":
        start(sid)
    elif action == "stop":
        send(sid, "stop")
    elif action == "kill" and running(sid):
        procs[sid].kill()
    elif action == "command":
        send(sid, (request.get_json(silent=True) or {}).get("command", ""))
    elif action == "delete" and not running(sid) and status.get(sid) != "installing":
        shutil.rmtree(folder(sid))
        status.pop(sid, None)
        logs.pop(sid, None)
    return jsonify(ok=True)


@app.get("/api/<sid>/console")
def console(sid):
    m = meta(sid)
    state = status.get(sid) or ("online" if running(sid) else "offline")
    return jsonify(lines=list(logs.get(sid, [])), state=state, used=rss_mb(sid) if state == "online" else 0, **m)


@app.post("/api/<sid>/change")
def change(sid):
    d = request.get_json(silent=True) or {}
    software, version = d.get("software"), d.get("version", "").strip()
    if running(sid) or sid in status or software not in ("vanilla", "paper", "fabric") or not version:
        return jsonify(error="Pehle server stop karo, phir version likho"), 400
    jar = safe(sid, "server.jar")
    if os.path.isfile(jar):
        shutil.copy(jar, jar + ".old")
    begin_install(sid, version, software)
    return jsonify(ok=True)


@app.route("/api/<sid>/addons", methods=["GET", "POST"])
def addons(sid):
    m = meta(sid)
    kind = m.get("software")
    if kind not in ("paper", "fabric"):
        return jsonify(error="Plugins ke liye Paper, mods ke liye Fabric par switch karo"), 400
    api, q = "https://api.modrinth.com/v2", urllib.parse.quote
    mv = m["version"]
    if request.method == "GET":
        facets = [[f"categories:{kind}"], [f"versions:{mv}"], ["server_side:!unsupported"]]
        if kind == "fabric":
            facets.append(["project_type:mod"])
        url = f"{api}/search?limit=15&query={q(request.args.get('q', ''))}&facets={q(json.dumps(facets))}"
        return jsonify([{k: h[k] for k in ("project_id", "title", "description")} for h in get_json(url)["hits"]])
    found = get_json(f"{api}/project/{q(request.json['id'], safe='')}/version?loaders={q(json.dumps([kind]))}&game_versions={q(json.dumps([mv]))}")
    if not found:
        return jsonify(error="Is version ke liye file nahi mili"), 400
    f = next((f for f in found[0]["files"] if f["primary"]), found[0]["files"][0])
    name = os.path.basename(f["filename"])
    if not name.endswith(".jar"):
        return jsonify(error="Ye jar file nahi hai"), 400
    sub = "plugins" if kind == "paper" else "mods"
    os.makedirs(safe(sid, sub), exist_ok=True)
    download(f["url"], safe(sid, sub + "/" + name))
    return jsonify(ok=True)


@app.route("/api/<sid>/files", methods=["GET", "PUT", "POST", "DELETE"])
def files(sid):
    p = safe(sid, request.args.get("path", ""))
    root = os.path.realpath(folder(sid))
    if request.method == "GET":
        if os.path.isdir(p):
            items = [{"name": n, "dir": os.path.isdir(os.path.join(p, n))} for n in os.listdir(p) if n != "ih.json"]
            return jsonify(sorted(items, key=lambda i: (not i["dir"], i["name"])))
        if not os.path.isfile(p):
            abort(404)
        if os.path.getsize(p) > 1000000:
            return jsonify(error="File edit karne ke liye bohot badi hai"), 400
        with open(p, errors="replace") as f:
            return jsonify(content=f.read())
    if os.path.basename(p) == "ih.json" or p == root:
        abort(403)
    if request.method == "PUT":
        with open(p, "w") as f:
            f.write(request.json["content"])
    elif request.method == "POST":
        up = request.files["file"]
        name = os.path.basename(up.filename or "")
        if not name or name == "ih.json":
            abort(400)
        up.save(safe(sid, os.path.join(os.path.relpath(p, root), name)))
    elif os.path.isdir(p):
        shutil.rmtree(p)
    elif os.path.exists(p):
        os.remove(p)
    return jsonify(ok=True)


# ---------------------------------------------------------------- UI
LOGO = ('<svg viewBox="0 0 64 64"><defs><linearGradient id="fg" x1="0" y1="1" x2="0" y2="0">'
        '<stop offset="0" stop-color="#ff2d00"/><stop offset=".55" stop-color="#ff8a00"/>'
        '<stop offset="1" stop-color="#ffe14d"/></linearGradient></defs>'
        '<path fill="url(#fg)" d="M32 3c2 10 15 16 15 33a15 15 0 0 1-30 0c0-8 4-12 7-16 1 5 3 7 5 8-2-9 0-18 3-25z"/>'
        '<path fill="#fff3b0" opacity=".85" d="M32 30c1 5 7 8 7 15a7 7 0 0 1-14 0c0-4 3-6 4-9 1 2 2 3 3 3-1-3-1-6 0-9z"/></svg>')

PAGE = r"""<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Insane Host</title><style>
:root{--bg:#0d0705;--nav:#1a0b06;--card:#231009;--fg:#ffe9d6;--in:#3a1a0e;--ac:#ff5a1f}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);font:14px system-ui,sans-serif;min-height:100vh;display:flex;flex-direction:column}
#fx{position:fixed;inset:0;pointer-events:none;z-index:0}
nav{position:relative;z-index:2;background:var(--nav);display:flex;gap:12px;align-items:center;flex-wrap:wrap;padding:12px 20px;border-bottom:2px solid var(--ac);box-shadow:0 2px 24px rgba(255,90,31,.35)}
.logo{display:flex;align-items:center;gap:10px}
.logo svg{width:36px;height:36px;filter:drop-shadow(0 0 8px #ff6a00);animation:flick 1.1s ease-in-out infinite alternate;transform-origin:50% 100%}
@keyframes flick{from{transform:scale(1) rotate(-2deg)}to{transform:scale(1.08,1.14) rotate(2deg)}}
.fire{font-weight:900;letter-spacing:2px;background:linear-gradient(90deg,#ff2d00,#ff8a00,#ffe14d,#ff8a00,#ff2d00);background-size:200% auto;-webkit-background-clip:text;background-clip:text;color:transparent;animation:flow 3s linear infinite;filter:drop-shadow(0 0 6px #ff5a1f)}
@keyframes flow{to{background-position:200% center}}
nav .fire{font-size:22px}
nav span.sp{flex:1}
nav select,nav button{font-size:13px}
select{background:var(--in);color:var(--fg);padding:8px;border:1px solid var(--ac);border-radius:6px}
main{position:relative;z-index:1;max-width:1000px;width:100%;margin:auto;padding:16px;flex:1}
.card{background:var(--card);border-radius:8px;padding:14px;margin-bottom:12px;border-left:4px solid var(--ac);box-shadow:0 0 14px rgba(0,0,0,.4);transition:box-shadow .2s,transform .2s}
.card:hover{box-shadow:0 0 18px rgba(255,90,31,.35)}
input,textarea{background:var(--in);color:var(--fg);border:1px solid var(--ac);border-radius:6px;padding:9px;margin:3px;max-width:100%}
button{background:var(--ac);color:#fff;border:0;border-radius:6px;padding:9px 14px;margin:3px;cursor:pointer;font-weight:600;transition:filter .15s,transform .15s}
button:hover{filter:brightness(1.2);transform:translateY(-1px)}
.g{background:#16a34a}.r{background:#dc2626}.x{background:#606d7b}
pre{background:#080403;color:#ffd9b8;height:380px;overflow:auto;padding:12px;white-space:pre-wrap;border-radius:8px;border:1px solid var(--ac);box-shadow:inset 0 0 18px rgba(255,90,31,.2)}
textarea{width:100%;height:320px;font-family:monospace}
.wrap{display:flex;gap:16px;align-items:flex-start}
.side{width:170px;flex:none;background:var(--nav);border-radius:8px;padding:8px;border:1px solid var(--ac)}
.side button{display:block;width:100%;text-align:left;background:none;color:var(--fg)}
.side button.on{background:var(--ac);color:#fff}
.body{flex:1;min-width:0}
.srv{display:grid;grid-template-columns:2fr 1.6fr 1fr auto;gap:10px;align-items:center}
.srv small,.stat small{display:block;opacity:.65;font-size:11px;letter-spacing:1px}
.addr{font-family:monospace;color:#ffb400;font-weight:700;text-shadow:0 0 8px rgba(255,140,0,.6)}
.dot{font-size:16px}.dot.online,.s-online{color:#22c55e}.dot.offline,.s-offline{color:#ef4444}.dot.installing,.s-installing{color:#eab308}
.stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px;margin-bottom:12px}
.stat{background:var(--card);border-left:4px solid var(--ac);border-radius:8px;padding:10px}
.stat b{font-size:15px}
.hero{text-align:center;padding:28px 10px}.hero svg{width:90px;height:90px;filter:drop-shadow(0 0 18px #ff6a00);animation:flick 1.1s ease-in-out infinite alternate}
.hero .fire{font-size:34px;margin:6px 0 14px}
footer{position:relative;z-index:2;text-align:center;padding:14px;background:var(--nav);border-top:1px solid var(--ac);font-size:12px}
footer .fire{letter-spacing:1px}
@media(max-width:640px){.wrap{display:block}.side{width:auto;margin-bottom:12px}.srv{grid-template-columns:1fr}}
</style></head><body><canvas id="fx"></canvas>
<nav><div class="logo">__LOGO__<span class="fire">INSANE HOST</span></div><span class="sp"></span><select id="th"></select></nav>
<main id="m"></main>
<footer>&#128293; Powered by <span class="fire">INSANE HOST</span> &#128293; &middot; Made with fire &middot; All rights reserved &copy; Insane Host</footer>
<script>
const LOGO='__LOGOJS__';
const M=document.getElementById("m");let timer,who,curTheme="Fire";
const themes={Fire:"0d0705 1a0b06 231009 ffe9d6 3a1a0e ff5a1f",Pterodactyl:"33404d 1f2933 3f4d5a cad1d8 515f6c 2563eb",Midnight:"0b0f17 111827 1a2233 d1d5db 273244 0891b2",Purple:"1e1630 150f24 2b2045 e6dcff 3b2d5c 7c3aed",Light:"f1f5f9 ffffff ffffff 1f2937 e2e8f0 2563eb"};
const th=document.getElementById("th");
for(const t in themes)th.add(new Option(t,t));
function theme(t){if(!themes[t])t="Fire";curTheme=t;th.value=t;
 themes[t].split(" ").forEach((c,i)=>document.documentElement.style.setProperty(["--bg","--nav","--card","--fg","--in","--ac"][i],"#"+c));
 document.getElementById("fx").style.display=t==="Fire"?"block":"none";
 try{localStorage.ih=t}catch(e){}}
th.onchange=()=>theme(th.value);
let saved="Fire";try{saved=localStorage.ih||"Fire"}catch(e){}
theme(saved);
const cv=document.getElementById("fx"),cx=cv.getContext("2d");let P=[];
function rs(){cv.width=innerWidth;cv.height=innerHeight}
addEventListener("resize",rs);rs();
function frame(){cx.clearRect(0,0,cv.width,cv.height);
 if(curTheme==="Fire"){
  if(P.length<80)P.push({x:Math.random()*cv.width,y:cv.height+10,r:Math.random()*2.4+.6,v:Math.random()*1.1+.4,d:Math.random()*2-1,l:1});
  P=P.filter(p=>p.l>0&&p.y>-10);
  for(const p of P){p.y-=p.v;p.x+=Math.sin(p.y/30)*.6+p.d*.2;p.l-=.003;
   cx.globalAlpha=Math.max(p.l,0);cx.fillStyle=p.l>.5?"#ffb400":"#ff4d00";cx.shadowBlur=10;cx.shadowColor="#ff5a1f";
   cx.beginPath();cx.arc(p.x,p.y,p.r,0,7);cx.fill()}
  cx.globalAlpha=1}
 requestAnimationFrame(frame)}
frame();
function pick(list,val){const e=el("select");for(const x of list)e.add(new Option(x,x));if(val)e.value=val;return e}
const types=["paper","vanilla","fabric"];
function el(tag,text,cls,click){const e=document.createElement(tag);if(text)e.textContent=text;if(cls)e.className=cls;if(click)e.onclick=click;return e}
function inp(ph,val,type){const e=el("input");e.placeholder=ph;e.value=val||"";if(type)e.type=type;return e}
async function api(url,method,body){const o={method:method||"GET"};
 if(body instanceof FormData)o.body=body;else if(body){o.body=JSON.stringify(body);o.headers={"Content-Type":"application/json"}}
 const r=await fetch(url,o);
 if(r.status===401){login();throw 0}
 const d=await r.json().catch(()=>({}));
 if(!r.ok){alert(d.error||"Error");throw 0}
 return d}
function view(){clearInterval(timer);M.replaceChildren()}
function login(){view();
 const h=el("div","","hero");const lg=el("div");lg.innerHTML=LOGO;h.append(lg,el("div","INSANE HOST","fire"),el("div","Minecraft Server Panel"));
 const u=inp("Username"),p=inp("Password","","password");
 const go=async()=>{const r=await fetch("/api/login",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({user:u.value,password:p.value})});
  r.ok?home():alert("Ghalat username ya password")};
 p.onkeydown=e=>{if(e.key==="Enter")go()};
 const c=el("div","","card");c.style.maxWidth="360px";c.style.margin="auto";c.append(u,p,el("button","Login","",go));
 M.append(h,c)}
function shell(page){view();
 const w=el("div","","wrap"),side=el("div","","side"),body=el("div","","body");
 const items=[["Servers","home"]];
 if(who==="admin")items.push(["Overview","overview"],["Nodes","nodePage"],["Create Server","createPage"],["Users","usersPage"]);
 items.push(["Account","account"]);
 for(const [t,f] of items)side.append(el("button",t,page===f?"on":"",()=>window[f]()));
 side.append(el("button","Logout","",async()=>{await api("/api/logout","POST");login()}));
 w.append(side,body);M.append(w);return body}
function card(...x){const d=el("div","","card");d.append(...x);return d}
async function account(forced){let b;
 if(forced===true){view();b=M;b.append(el("h2","Pehle admin password badlo"))}else b=shell("account");
 const p=inp("Naya password (8+)","","password");
 b.append(card(p,el("button","Change password","g",async()=>{await api("/api/password","POST",{password:p.value});alert("Password badal gaya");home()})))}
async function home(){
 const me=await api("/api/me");who=me.user;
 if(me.change)return account(true);
 const list=await api("/api/servers"),b=shell("home");
 b.append(el("button","Refresh","x",home));
 if(!list.length)b.append(el("p",who==="admin"?"Pehle Node banao, phir Create Server.":"Abhi koi server nahi."));
 for(const s of list){const r=el("div","","card srv");
  const a=el("div"),n=el("b"," "+s.id);a.append(el("span","●","dot "+s.state),n,el("small",s.software+" "+s.version+" · node "+(s.node||"-")+(who==="admin"?" · owner "+(s.owner||"admin"):"")));
  const ad=el("div");ad.append(el("small","ADDRESS"),el("div",s.alias||(location.hostname+":"+s.port),"addr"));
  const mm=el("div");mm.append(el("small","MEMORY"),el("div",(s.used||0)+" / "+s.ram+" MB"));
  r.append(a,ad,mm,el("button","Manage","",()=>server(s.id)));b.append(r)}}
async function overview(){const s=await api("/api/servers"),n=await api("/api/nodes"),u=await api("/api/users"),b=shell("overview");
 const st=el("div","","stats");
 for(const [k,v] of [["SERVERS",s.length],["ONLINE",s.filter(x=>x.state==="online").length],["NODES",Object.keys(n).length],["USERS",u.length]]){const c=el("div","","stat");c.append(el("small",k),el("b",String(v)));st.append(c)}
 b.append(st)}
async function nodePage(){const n=await api("/api/nodes"),b=shell("nodePage");
 const f={name:inp("Node name"),location:inp("Location"),description:inp("Description"),memory:inp("Total memory MB"),first:inp("Port start","25565"),last:inp("Port end","25600")};
 b.append(card(el("h3","Create local node (isi VPS par)"),...Object.values(f),el("button","Create Node","g",async()=>{const d={};for(const k in f)d[k]=f[k].value;await api("/api/nodes","POST",d);nodePage()})));
 for(const [name,x] of Object.entries(n))b.append(card(el("b",name),el("div",x.location+" "+x.description),el("div",x.memory+" MB, ports "+x.first+"-"+x.last),el("button","Delete","r",async()=>{if(confirm("Delete node "+name+"?")){await api("/api/nodes","DELETE",{name});nodePage()}})))}
async function createPage(){const nd=Object.keys(await api("/api/nodes")),names=await api("/api/users"),b=shell("createPage");
 if(!nd.length){b.append(el("p","Pehle ek node banao."),el("button","Create Node","g",nodePage));return}
 const n=inp("Server name"),node=pick(nd),own=pick(["admin",...names]),sw=pick(types),v=inp("Version e.g. 1.21.4"),ram=inp("RAM MB","2048"),port=inp("Port","25565"),alias=inp("IP alias (jo user ko dikhega) e.g. play.insane.host"),eula=inp("","","checkbox");
 b.append(card(n,el("span","Node "),node,el("span"," Owner "),own,sw,v,ram,port,alias,eula,el("span","Minecraft EULA accept (aka.ms/MinecraftEULA) "),
  el("button","Create","g",async()=>{await api("/api/servers","POST",{name:n.value,node:node.value,owner:own.value,software:sw.value,version:v.value,ram:ram.value,port:port.value,alias:alias.value,eula:eula.checked});home()})))}
async function usersPage(){const list=await api("/api/users"),b=shell("usersPage"),u=inp("Username"),p=inp("Password 8+","","password");
 b.append(card(el("h3","Create user"),u,p,el("button","Create User","g",async()=>{await api("/api/users","POST",{user:u.value,password:p.value});usersPage()})));
 for(const n of list)b.append(card(el("b",n+" "),el("button","Delete","r",async()=>{if(confirm("Delete "+n+"?")){await api("/api/users","DELETE",{user:n});usersPage()}})))}
function head(id){view();M.append(el("button","← Servers","x",home),el("button","Console","",()=>server(id)),el("button","Files","",()=>files(id,"")),el("button","Plugins/Mods","",()=>mods(id)),el("button","Version","",()=>version(id)),el("h2",id))}
function server(id){head(id);
 const out=el("pre"),cmd=inp("Command likho, Enter dabao"),addr=el("div","","addr"),st=el("b"),mem=el("b"),ver=el("b"),stats=el("div","","stats");let cur="";
 cmd.style.width="100%";
 const act=(a,b)=>api("/api/"+id+"/power/"+a,"POST",b);
 const ac=el("div");ac.append(el("small","ADDRESS"),addr);
 if(who==="admin")ac.append(el("button","Edit alias","x",async()=>{const a=prompt("IP alias (users ko ye dikhega):",cur);if(a!==null){await api("/api/"+id+"/alias","POST",{alias:a});load()}}));
 const cells=[ac];
 for(const [k,v] of [["STATUS",st],["MEMORY",mem],["VERSION",ver]]){const c=el("div");c.append(el("small",k),v);cells.push(c)}
 for(const c of cells){c.classList.add("stat");stats.append(c)}
 M.append(stats,el("button","Start","g",()=>act("start")),el("button","Stop","r",()=>act("stop")),el("button","Kill","x",()=>act("kill")),
  el("button","Delete","r",async()=>{if(confirm("Server aur world delete?")){await act("delete");home()}}),out,cmd);
 cmd.onkeydown=e=>{if(e.key==="Enter"){act("command",{command:cmd.value});cmd.value=""}};
 const load=async()=>{try{const d=await api("/api/"+id+"/console");
  const end=out.scrollHeight-out.scrollTop-out.clientHeight<40;out.textContent=d.lines.join("\n");if(end)out.scrollTop=out.scrollHeight;
  cur=d.alias||"";addr.textContent=cur||(location.hostname+":"+d.port);
  st.textContent=d.state;st.className="s-"+d.state;mem.textContent=(d.used||0)+" / "+d.ram+" MB";ver.textContent=d.software+" "+d.version}catch(e){clearInterval(timer)}};
 load();timer=setInterval(load,1500)}
async function files(id,dir){const url="/api/"+id+"/files?path="+encodeURIComponent(dir);const list=await api(url);head(id);
 const up=inp("","","file");up.onchange=async()=>{const f=new FormData();f.append("file",up.files[0]);await api(url,"POST",f);files(id,dir)};
 M.append(el("div","/"+dir),up);
 if(dir)M.append(el("button","..","x",()=>files(id,dir.split("/").slice(0,-1).join("/"))));
 for(const i of list){const p=dir?dir+"/"+i.name:i.name,row=el("div","","card");
  row.append(el("button",(i.dir?"[dir] ":"")+i.name,"x",i.dir?()=>files(id,p):()=>edit(id,p,dir)),
   el("button","Delete","r",async()=>{if(confirm("Delete "+i.name+"?")){await api("/api/"+id+"/files?path="+encodeURIComponent(p),"DELETE");files(id,dir)}}));M.append(row)}}
async function edit(id,p,dir){const url="/api/"+id+"/files?path="+encodeURIComponent(p);const d=await api(url);head(id);
 const t=el("textarea");t.value=d.content;
 M.append(el("div",p),t,el("button","Save","g",async()=>{await api(url,"PUT",{content:t.value});files(id,dir)}))}
function mods(id){head(id);
 const q=inp("Plugin ya mod ka naam"),res=el("div"),url="/api/"+id+"/addons";
 M.append(q,el("button","Search","",async()=>{const list=await api(url+"?q="+encodeURIComponent(q.value));res.replaceChildren();
  for(const a of list){const d=el("div","","card"),b=el("button","Install","g",async()=>{b.textContent="Installing...";try{await api(url,"POST",{id:a.project_id});b.textContent="Installed"}catch(e){b.textContent="Install"}});
   d.append(el("b",a.title),el("div",a.description),b);res.append(d)}}),res)}
function version(id){head(id);
 const sw=pick(types),v=inp("Naya version");
 M.append(el("p","Version badalne se pehle world ka backup lo. Purana version lagane se world kharab ho sakti hai."),sw,v,
  el("button","Change","g",async()=>{await api("/api/"+id+"/change","POST",{software:sw.value,version:v.value});server(id)}))}
api("/api/me").then(home).catch(()=>{})
</script></body></html>""".replace("__LOGO__", LOGO).replace("__LOGOJS__", LOGO.replace("'", "\\'"))


@app.get("/")
def index():
    return PAGE


def shutdown(*a):
    for sid in list(procs):
        try:
            send(sid, "stop")
            procs[sid].wait(30)
        except Exception:
            procs[sid].kill()
    raise SystemExit(0)


if __name__ == "__main__":
    from waitress import serve
    signal.signal(signal.SIGTERM, shutdown)
    serve(app, host="0.0.0.0", port=int(os.environ.get("IH_PORT", 8080)))
IHPY

cat > /etc/systemd/system/insanehost.service <<'UNIT'
[Unit]
Description=Insane Host Panel
After=network-online.target

[Service]
User=insane
WorkingDirectory=/opt/insanehost
ExecStart=/usr/bin/python3 /opt/insanehost/panel.py
KillMode=mixed
TimeoutStopSec=120
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable insanehost
systemctl restart insanehost
command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active" && ufw allow 8080/tcp || true
IP=$(curl -fsS https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')
echo
echo "Panel: http://$IP:8080"
echo "Login: admin / admin (abhi login karke password badlo)"
echo "Insane Host - fire panel ready"
