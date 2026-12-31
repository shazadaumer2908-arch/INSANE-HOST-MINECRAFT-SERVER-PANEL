#!/usr/bin/env bash
# Insane Host Panel installer (Ubuntu / Debian)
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
"""Insane Host Panel - Minecraft server panel. Credits: Insane Host"""
import os, re, urllib.parse, json, glob, time, shutil, signal, hmac, secrets, threading, subprocess, urllib.request
from collections import deque
from flask import Flask, request, session, jsonify, abort
from werkzeug.security import generate_password_hash, check_password_hash

BASE = os.environ.get("IH_DATA", os.path.expanduser("~/insanehost-data"))
MANIFEST = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
os.makedirs(BASE, exist_ok=True)
app = Flask(__name__)
app.secret_key = secrets.token_hex(32)
app.config.update(SESSION_COOKIE_SAMESITE="Strict", MAX_CONTENT_LENGTH=512 * 1024 * 1024)
procs, logs, status = {}, {}, {}
lock = threading.Lock()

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
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "InsaneHostPanel/2.0"}), timeout=60)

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

def users():
    try:
        with open(BASE + "/users.json") as f:
            return json.load(f)
    except FileNotFoundError:
        return {}

def nodes():
    try:
        with open(BASE + "/nodes.json") as f:
            return json.load(f)
    except FileNotFoundError:
        return {}

def check_admin(pw):
    try:
        with open(BASE + "/admin.hash") as f:
            return check_password_hash(f.read(), pw)
    except FileNotFoundError:
        return pw == "admin"

def install(sid, version, software):
    try:
        status[sid] = "installing"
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
        status.pop(sid)
    except Exception as e:
        status.pop(sid, None)
        logs[sid] = deque([f"Install error: {e!r}"], 500)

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
        found = glob.glob(f"/usr/lib/jvm/temurin-{m.get('java')}-*/bin/java")
        logs[sid] = deque(maxlen=500)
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
        procs[sid].stdin.write(cmd.replace("\n", " ") + "\n")
        procs[sid].stdin.flush()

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
    if request.path in ("/api/users", "/api/nodes") or (request.path == "/api/servers" and request.method == "POST") or request.path.endswith("/delete"):
        abort(403)

@app.post("/api/login")
def login():
    name, pw = request.json.get("user", ""), request.json.get("password", "")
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
    new = request.json.get("password", "")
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

@app.route("/api/nodes", methods=["GET", "POST", "DELETE"])
def manage_nodes():
    n = nodes()
    if request.method == "GET":
        return jsonify(n)
    d = request.json
    name = d.get("name", "").strip()
    if request.method == "DELETE":
        if any(os.path.isfile(f"{BASE}/{s}/ih.json") and meta(s).get("node") == name for s in os.listdir(BASE)):
            return jsonify(error="Pehle is node ke servers delete karo"), 400
        n.pop(name, None)
    else:
        mem, first, last = int(d.get("memory") or 0), int(d.get("first") or 0), int(d.get("last") or 0)
        if not name or name in n or mem < 512 or not 1024 <= first <= last <= 65535:
            return jsonify(error="Naya name, memory (512+) aur sahi port range do"), 400
        n[name] = {"location": d.get("location", ""), "description": d.get("description", ""),
                   "memory": mem, "first": first, "last": last}
    save(BASE + "/nodes.json", n)
    return jsonify(ok=True)

@app.post("/api/logout")
def logout():
    session.clear()
    return jsonify(ok=True)

@app.route("/api/users", methods=["GET", "POST", "DELETE"])
def manage_users():
    u = users()
    if request.method == "GET":
        return jsonify(sorted(u))
    name = request.json.get("user", "")
    if request.method == "DELETE":
        u.pop(name, None)
    elif not re.fullmatch(r"[a-z0-9]{3,20}", name) or name == "admin" or name in u or len(request.json.get("password", "")) < 8:
        return jsonify(error="Naya username (3-20, a-z 0-9) aur 8+ password do"), 400
    else:
        u[name] = generate_password_hash(request.json["password"])
    save(BASE + "/users.json", u)
    return jsonify(ok=True)

@app.get("/api/servers")
def servers():
    out = []
    for sid in sorted(os.listdir(BASE)):
        if os.path.isfile(f"{BASE}/{sid}/ih.json"):
            if session["user"] != "admin" and meta(sid).get("owner") != session["user"]:
                continue
            state = status.get(sid) or ("online" if running(sid) else "offline")
            out.append({"id": sid, "state": state, **meta(sid)})
    return jsonify(out)

@app.post("/api/servers")
def create():
    d = request.json
    sid = re.sub(r"[^a-z0-9]+", "-", d.get("name", "").lower()).strip("-")[:30]
    version, ram, port = d.get("version", "").strip(), int(d.get("ram", 2048)), int(d.get("port", 25565))
    software, owner = d.get("software", "vanilla"), d.get("owner") or "admin"
    if software not in ("vanilla", "paper", "fabric") or (owner != "admin" and owner not in users()):
        return jsonify(error="Software ya owner ghalat hai"), 400
    if not sid or not version or not d.get("eula") or ram < 512 or not 1024 <= port <= 65535:
        return jsonify(error="Name, version, RAM (512+), port aur EULA check karo"), 400
    used = [meta(s)["port"] for s in os.listdir(BASE) if os.path.isfile(f"{BASE}/{s}/ih.json")]
    node = nodes().get(d.get("node"))
    if not node or not node["first"] <= port <= node["last"]:
        return jsonify(error="Node chuno aur port node ki range mein rakho"), 400
    mine = [meta(s) for s in os.listdir(BASE) if os.path.isfile(f"{BASE}/{s}/ih.json")]
    if sum(m["ram"] for m in mine if m.get("node") == d["node"]) + ram > node["memory"]:
        return jsonify(error="Node ki memory poori ho gayi"), 400
    path = f"{BASE}/{sid}"
    if os.path.exists(path) or port in used:
        return jsonify(error="Ye name ya port pehle se use mein hai"), 400
    os.makedirs(path)
    with open(path + "/ih.json", "w") as f:
        json.dump({"version": version, "ram": ram, "port": port, "software": software, "owner": owner, "node": d["node"]}, f)
    with open(path + "/eula.txt", "w") as f:
        f.write("eula=true\n")
    with open(path + "/server.properties", "w") as f:
        f.write(f"server-port={port}\n")
    begin_install(sid, version, software)
    return jsonify(ok=True)

@app.post("/api/s/<sid>/<action>")
def power(sid, action):
    folder(sid)
    if action == "start":
        start(sid)
    elif action == "stop":
        send(sid, "stop")
    elif action == "kill" and running(sid):
        procs[sid].kill()
    elif action == "command":
        send(sid, request.json.get("command", ""))
    elif action == "delete" and not running(sid) and status.get(sid) != "installing":
        shutil.rmtree(folder(sid))
        status.pop(sid, None)
    return jsonify(ok=True)

@app.get("/api/s/<sid>/console")
def console(sid):
    folder(sid)
    return jsonify(lines=list(logs.get(sid, [])))

@app.post("/api/s/<sid>/change")
def change(sid):
    software, version = request.json.get("software"), request.json.get("version", "").strip()
    if running(sid) or sid in status or software not in ("vanilla", "paper", "fabric") or not version:
        return jsonify(error="Pehle server stop karo, phir version likho"), 400
    jar = safe(sid, "server.jar")
    if os.path.isfile(jar):
        shutil.copy(jar, jar + ".old")
    begin_install(sid, version, software)
    return jsonify(ok=True)

@app.route("/api/s/<sid>/addons", methods=["GET", "POST"])
def addons(sid):
    m = meta(sid)
    kind = m.get("software")
    if kind not in ("paper", "fabric"):
        return jsonify(error="Plugins ke liye Paper, mods ke liye Fabric par switch karo"), 400
    api, q = "https://api.modrinth.com/v2", urllib.parse.quote
    if request.method == "GET":
        facets = [[f"categories:{kind}"], [f"versions:{m['version']}"], ["server_side!=unsupported"]]
        if kind == "fabric":
            facets.append(["project_type:mod"])
        url = f"{api}/search?limit=15&query={q(request.args.get('q', ''))}&facets={q(json.dumps(facets))}"
        return jsonify([{k: h[k] for k in ("project_id", "title", "description")} for h in get_json(url)["hits"]])
    found = get_json(f"{api}/project/{q(request.json['id'], safe='')}/version?loaders={q(json.dumps([kind]))}&game_versions={q(json.dumps([m['version']]))}")
    if not found:
        return jsonify(error="Is version ke liye file nahi mili"), 400
    file = next((f for f in found[0]["files"] if f["primary"]), found[0]["files"][0])
    name = os.path.basename(file["filename"])
    if not name.endswith(".jar"):
        return jsonify(error="Ye jar file nahi hai"), 400
    sub = "plugins" if kind == "paper" else "mods"
    os.makedirs(safe(sid, sub), exist_ok=True)
    download(file["url"], safe(sid, sub + "/" + name))
    return jsonify(ok=True)

@app.route("/api/s/<sid>/files", methods=["GET", "PUT", "POST", "DELETE"])
def files(sid):
    p = safe(sid, request.args.get("path", ""))
    if request.method == "GET":
        if os.path.isdir(p):
            items = [{"name": n, "dir": os.path.isdir(os.path.join(p, n))} for n in os.listdir(p) if n != "ih.json"]
            return jsonify(sorted(items, key=lambda i: (not i["dir"], i["name"])))
        if os.path.getsize(p) > 1_000_000:
            return jsonify(error="File edit karne ke liye bohot bari hai"), 400
        with open(p, errors="replace") as f:
            return jsonify(content=f.read())
    if os.path.basename(p) == "ih.json" or p == os.path.realpath(folder(sid)):
        abort(403)
    if request.method == "PUT":
        with open(p, "w") as f:
            f.write(request.json["content"])
    elif request.method == "POST":
        up = request.files["file"]
        up.save(safe(sid, os.path.join(os.path.relpath(p, os.path.realpath(folder(sid))), os.path.basename(up.filename))))
    elif os.path.isdir(p):
        shutil.rmtree(p)
    else:
        os.remove(p)
    return jsonify(ok=True)

PAGE = """<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Insane Host</title><style>
:root{--bg:#33404d;--nav:#1f2933;--card:#3f4d5a;--fg:#cad1d8;--in:#515f6c;--ac:#2563eb}*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px system-ui}
nav{background:var(--nav);display:flex;gap:10px;align-items:center;flex-wrap:wrap;padding:14px 20px;font-size:20px;font-weight:700;color:var(--fg)}nav span{flex:1}nav select,nav button{font-size:13px}select{background:var(--in);color:var(--fg);padding:8px;border-radius:4px}
main{max-width:960px;margin:auto;padding:16px}.card{background:var(--card);border-radius:6px;padding:14px;margin-bottom:12px;border-left:4px solid #00d9f5}
input,textarea{background:var(--in);color:var(--fg);border:1px solid #606d7b;border-radius:4px;padding:9px;margin:3px;max-width:100%}
button{background:var(--ac);color:#fff;border:0;border-radius:4px;padding:9px 14px;margin:3px;cursor:pointer}
.g{background:#16a34a}.r{background:#dc2626}.x{background:#606d7b}
pre{background:#131a20;color:#d6dee6;height:380px;overflow:auto;padding:12px;white-space:pre-wrap;border-radius:6px}
textarea{width:100%;height:320px;font-family:monospace}.wrap{display:flex;gap:16px;align-items:flex-start}.side{width:170px;flex:none;background:var(--nav);border-radius:6px;padding:8px}.side button{display:block;width:100%;text-align:left;background:none;color:var(--fg)}.side button.on{background:var(--ac);color:#fff}.body{flex:1;min-width:0}@media(max-width:640px){.wrap{display:block}.side{width:auto}}</style></head><body>
<nav>⛏ INSANE HOST<span></span><select id="th"></select></nav><main id="m"></main><script>
const M=document.getElementById('m');let timer,who='';
const themes={Pterodactyl:'#33404d #1f2933 #3f4d5a #cad1d8 #515f6c #2563eb',Midnight:'#0b0f17 #111827 #1a2233 #d1d5db #273244 #0891b2',
Purple:'#1e1630 #150f24 #2b2045 #e6dcff #3b2d5c #7c3aed',Light:'#f1f5f9 #ffffff #ffffff #1f2937 #e2e8f0 #2563eb'};
const th=document.getElementById('th');for(const t in themes)th.add(new Option(t));
function theme(t){if(!themes[t])t='Pterodactyl';th.value=t;themes[t].split(' ').forEach((c,i)=>document.documentElement.style.setProperty(['--bg','--nav','--card','--fg','--in','--ac'][i],c));try{localStorage.ih=t}catch(e){}}
th.onchange=()=>theme(th.value);try{theme(localStorage.ih)}catch(e){theme()}
function pick(list,val){const e=el('select');for(const x of list)e.add(new Option(x));if(val)e.value=val;return e}
const types=['paper','vanilla','fabric'];
function el(tag,text,cls,click){const e=document.createElement(tag);if(text)e.textContent=text;if(cls)e.className=cls;if(click)e.onclick=click;return e}
function inp(ph,val,type){const e=el('input');e.placeholder=ph;e.value=val||'';if(type)e.type=type;return e}
async function api(url,method,body){const o={method:method||'GET'};
 if(body instanceof FormData)o.body=body;else if(body){o.body=JSON.stringify(body);o.headers={'Content-Type':'application/json'}}
 const r=await fetch(url,o);if(r.status==401){login();throw 0}
 const d=await r.json();if(!r.ok){alert(d.error);throw 0}return d}
function view(){clearInterval(timer);M.replaceChildren()}
function login(){view();const u=inp('Username'),p=inp('Password','','password');M.append(u,p,el('button','Login','',async()=>{
 const r=await fetch('/api/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({user:u.value,password:p.value})});
 r.ok?home():alert('Ghalat password')}))}
function shell(page){view();const w=el('div','','wrap'),side=el('div','','side'),body=el('div','','body');
 const items=[['Servers',home]];if(who=='admin')items.push(['Overview',overview],['Nodes',nodePage],['Create Server',createPage],['Users',usersPage]);
 items.push(['Account',account]);for(const [t,f] of items)side.append(el('button',t,t==page?'on':'',f));
 side.append(el('button','Logout','',async()=>{await api('/api/logout','POST');login()}));w.append(side,body);M.append(w);body.append(el('h2',page));return body}
function card(...x){const d=el('div','','card');d.append(...x);return d}
function account(forced){let b;if(forced===true){view();b=M;b.append(el('h2','Pehle admin password badlo'))}else b=shell('Account');
 const p=inp('Naya password (8+)','','password');b.append(card(p,el('button','Change password','g',async()=>{await api('/api/password','POST',{password:p.value});alert('Password badal gaya');home()})))}
async function home(){const me=await api('/api/me');who=me.user;if(me.change)return account(true);
 const list=await api('/api/servers'),b=shell('Servers');b.append(el('button','Refresh','x',home));
 if(!list.length)b.append(el('p',who=='admin'?'Pehle Node banao, phir Create Server.':'Abhi koi server nahi.'));
 for(const s of list)b.append(card(el('b',s.id),el('div',s.state+' | node '+(s.node||'-')+' | owner '+(s.owner||'admin')+' | MC '+s.version+' | '+s.ram+' MB | port '+s.port),el('button','Manage','',()=>server(s.id))))}
async function overview(){const s=await api('/api/servers'),n=await api('/api/nodes'),u=await api('/api/users'),b=shell('Overview');
 b.append(card(el('div','Servers: '+s.length),el('div','Online: '+s.filter(x=>x.state=='online').length),el('div','Nodes: '+Object.keys(n).length),el('div','Users: '+u.length)))}
async function nodePage(){const n=await api('/api/nodes'),b=shell('Nodes');
 const f={name:inp('Node name'),location:inp('Location'),description:inp('Description'),memory:inp('Total memory MB'),first:inp('Port start','25565'),last:inp('Port end','25600')};
 b.append(card(el('h3','Create local node (isi VPS par)'),...Object.values(f),el('button','Create Node','g',async()=>{const d={};for(const k in f)d[k]=f[k].value;await api('/api/nodes','POST',d);nodePage()})));
 for(const [name,x] of Object.entries(n))b.append(card(el('b',name),el('div',x.location+' | '+x.description),el('div',x.memory+' MB | ports '+x.first+'-'+x.last),
 el('button','Delete','r',async()=>{if(confirm('Delete node '+name+'?')){await api('/api/nodes','DELETE',{name});nodePage()}})))}
async function createPage(){const nd=Object.keys(await api('/api/nodes')),names=await api('/api/users'),b=shell('Create Server');
 if(!nd.length){b.append(el('p','Pehle ek node banao.'),el('button','Create Node','g',nodePage));return}
 const n=inp('Server name'),node=pick(nd),own=pick(['admin',...names]),sw=pick(types),v=inp('Version e.g. 1.21.4'),ram=inp('RAM MB','2048'),port=inp('Port','25565'),eula=inp('','','checkbox');
 b.append(card(n,el('span','Node '),node,el('span','Owner '),own,sw,v,ram,port,eula,el('span','Minecraft EULA accept (aka.ms/MinecraftEULA) '),
 el('button','Create','g',async()=>{await api('/api/servers','POST',{name:n.value,node:node.value,owner:own.value,software:sw.value,version:v.value,ram:ram.value,port:port.value,eula:eula.checked});home()})))}
async function usersPage(){const list=await api('/api/users'),b=shell('Users'),u=inp('Username'),p=inp('Password (8+)','','password');
 b.append(card(el('h3','Create user'),u,p,el('button','Create User','g',async()=>{await api('/api/users','POST',{user:u.value,password:p.value});usersPage()})));
 for(const n of list)b.append(card(el('b',n+' '),el('button','Delete','r',async()=>{if(confirm('Delete '+n+'?')){await api('/api/users','DELETE',{user:n});usersPage()}})))}
function head(id){view();M.append(el('button','← Servers','x',home),el('button','Console','',()=>server(id)),el('button','Files','',()=>files(id,'')),el('button','Plugins / Mods','',()=>mods(id)),el('button','Version','',()=>version(id)),el('h2',id))}
function server(id){head(id);const out=el('pre'),cmd=inp('Command likho, Enter dabao');cmd.style.width='100%';
 const act=(a,b)=>api('/api/s/'+id+'/'+a,'POST',b||{});
 M.append(el('button','Start','g',()=>act('start')),el('button','Stop','r',()=>act('stop')),el('button','Kill','x',()=>act('kill')),
 el('button','Delete','r',async()=>{if(confirm('Server aur world delete?')){await act('delete');home()}}),out,cmd);
 cmd.onkeydown=e=>{if(e.key=='Enter'){act('command',{command:cmd.value});cmd.value=''}};
 const load=async()=>{const d=await api('/api/s/'+id+'/console');const end=out.scrollHeight-out.scrollTop-out.clientHeight<40;out.textContent=d.lines.join('\\n');if(end)out.scrollTop=out.scrollHeight};
 load();timer=setInterval(load,1500)}
async function files(id,dir){const url=p=>'/api/s/'+id+'/files?path='+encodeURIComponent(p);const list=await api(url(dir));head(id);
 const up=inp('','','file');up.onchange=async()=>{const f=new FormData();f.append('file',up.files[0]);await api(url(dir),'POST',f);files(id,dir)};
 M.append(el('div','/'+dir),up);if(dir)M.append(el('button','Up','x',()=>files(id,dir.split('/').slice(0,-1).join('/'))));
 for(const i of list){const p=(dir?dir+'/':'')+i.name,row=el('div','','card');
 row.append(el('button',(i.dir?'📁 ':'📄 ')+i.name,'x',()=>i.dir?files(id,p):edit(id,p,dir)),
 el('button','Delete','r',async()=>{if(confirm('Delete '+i.name+'?')){await api(url(p),'DELETE');files(id,dir)}}));M.append(row)}}
async function edit(id,p,dir){const url='/api/s/'+id+'/files?path='+encodeURIComponent(p);const d=await api(url);head(id);
 const t=el('textarea');t.value=d.content;M.append(el('div',p),t,el('button','Save','g',async()=>{await api(url,'PUT',{content:t.value});files(id,dir)}))}
function mods(id){head(id);const q=inp('Plugin ya mod ka naam'),res=el('div'),url='/api/s/'+id+'/addons';
 M.append(q,el('button','Search','',async()=>{const list=await api(url+'?q='+encodeURIComponent(q.value));res.replaceChildren();
 for(const a of list){const d=el('div','','card'),b=el('button','Install','g',async()=>{b.textContent='Installing...';try{await api(url,'POST',{id:a.project_id});b.textContent='Installed ✓'}catch(e){b.textContent='Install'}});
 d.append(el('b',a.title),el('div',a.description),b);res.append(d)}}),res)}
function version(id){head(id);const sw=pick(types),v=inp('Naya version');
 M.append(el('p','Version badalne se pehle world ka backup lo. Purana version lagane se world kharab ho sakti hai.'),sw,v,
 el('button','Change','g',async()=>{await api('/api/s/'+id+'/change','POST',{software:sw.value,version:v.value});server(id)}))}
home().catch(()=>{});
</script></body></html>"""

@app.get("/")
def index():
    return PAGE

def shutdown(*_):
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


cat > /etc/systemd/system/insanehost.service <<UNIT
[Unit]
Description=Insane Host Panel
After=network-online.target
[Service]
User=insane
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
echo "Panel: http://$(curl -fsS https://api.ipify.org || echo VPS-IP):8080"
echo "Login: admin / admin (abhi login karke password badlo)"
