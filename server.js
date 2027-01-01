const express = require('express'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const run = require('util').promisify(require('child_process').execFile);
const DATA = path.join(__dirname, 'data'), DB = path.join(DATA, 'db.json');
const PORT = Number(process.env.PORT || 7070);
fs.mkdirSync(path.join(DATA, 'servers'), { recursive: true });
fs.mkdirSync(path.join(DATA, 'backups'), { recursive: true });
const db = fs.existsSync(DB) ? JSON.parse(fs.readFileSync(DB)) : { users: {}, servers: {} };
const save = () => fs.writeFileSync(DB, JSON.stringify(db, null, 2), { mode: 0o600 });
const hash = (p, salt) => crypto.scryptSync(p, salt, 64).toString('hex');
const docker = async (...a) => { const r = await run('docker', a, { maxBuffer: 5e6 }); return r.stdout + r.stderr; };

if (process.argv[2] === 'createuser') {
  const rl = require('readline').createInterface({ input: process.stdin, output: process.stdout });
  rl.question('Username: ', u => rl.question('Password (8+ chars, visible): ', p => {
    rl.close();
    if (!u || p.length < 8) return console.log('Invalid username/password'), process.exit(1);
    const salt = crypto.randomBytes(16).toString('hex');
    db.users[u] = { salt, hash: hash(p, salt) }; save(); console.log('Admin saved.');
  }));
} else start();

function start() {
  const app = express(), sessions = new Map(), fails = new Map();
  app.use(express.json({ limit: '2mb' }));
  app.use(express.static(path.join(__dirname, 'public')));
  const wrap = f => (req, res) => Promise.resolve(f(req, res)).catch(e => res.status(400).json({ error: e.stderr || e.message }));
  const token = req => /sid=([a-f0-9]+)/.exec(req.headers.cookie || '')?.[1];

  app.post('/api/login', wrap((req, res) => {
    const f = fails.get(req.ip) || { n: 0, t: 0 };
    if (f.n >= 5 && Date.now() - f.t < 300000) throw Error('Too many tries, wait 5 minutes');
    const { username, password } = req.body;
    const u = Object.hasOwn(db.users, username) && db.users[username];
    if (!u || hash(String(password), u.salt) !== u.hash) {
      fails.set(req.ip, { n: f.n + 1, t: Date.now() }); throw Error('Wrong login');
    }
    fails.delete(req.ip);
    const sid = crypto.randomBytes(32).toString('hex');
    sessions.set(sid, Date.now() + 86400000);
    res.setHeader('Set-Cookie', `sid=${sid}; HttpOnly; SameSite=Strict; Path=/; Max-Age=86400`);
    res.json({ ok: true });
  }));
  app.use('/api', (req, res, next) => sessions.get(token(req)) > Date.now() ? next() : res.status(401).json({ error: 'Login required' }));
  app.post('/api/logout', (req, res) => { sessions.delete(token(req)); res.json({}); });

  const get = id => { if (!Object.hasOwn(db.servers, id)) throw Error('Server not found'); return db.servers[id]; };
  const root = id => path.join(DATA, 'servers', id);
  const name = id => 'ih-' + id;
  const own = p => { if (process.getuid?.() === 0) fs.chownSync(p, 1000, 1000); };
  // Blocks ../ and symlinks that point outside the server folder
  const safe = (id, rel = '') => {
    const base = fs.realpathSync(root(id)), p = path.resolve(base, '.' + path.sep + rel);
    let real;
    try { real = fs.realpathSync(p); } catch {
      if (fs.lstatSync(p, { throwIfNoEntry: false })) throw Error('Bad path');
      real = path.join(fs.realpathSync(path.dirname(p)), path.basename(p));
    }
    if (real !== base && !real.startsWith(base + path.sep)) throw Error('Bad path');
    return real;
  };

  app.get('/api/servers', wrap(async (req, res) => {
    const list = await Promise.all(Object.entries(db.servers).map(async ([id, s]) => {
      const status = await docker('inspect', '-f', '{{.State.Status}}', name(id)).catch(() => 'missing');
      return { id, ...s, status: status.trim() };
    }));
    res.json(list);
  }));

  app.post('/api/servers', wrap(async (req, res) => {
    const { name: title, version = 'LATEST', type = 'PAPER', eula } = req.body;
    const ram = Number(req.body.ram), port = Number(req.body.port);
    if (!eula) throw Error('Accept the Minecraft EULA first');
    if (!/^[\w -]{1,30}$/.test(title) || !/^(LATEST|[\d.]{3,10})$/.test(version)) throw Error('Bad name or version');
    if (!['PAPER', 'PURPUR', 'VANILLA', 'FABRIC'].includes(type)) throw Error('Bad type');
    if (!Number.isInteger(ram) || ram < 1 || ram > 64) throw Error('RAM: 1-64 GB');
    if (!Number.isInteger(port) || port < 1024 || port > 65535 || port === PORT || Object.values(db.servers).some(s => s.port === port)) throw Error('Port not available');
    const id = crypto.randomBytes(5).toString('hex');
    fs.mkdirSync(root(id)); own(root(id));
    await docker('create', '-i', '--name', name(id), '--restart', 'unless-stopped', '-p', `${port}:25565`,
      '-v', `${root(id)}:/data`, '-e', 'EULA=TRUE', '-e', `TYPE=${type}`, '-e', `VERSION=${version}`,
      '-e', `MEMORY=${ram}G`, 'itzg/minecraft-server');
    db.servers[id] = { name: title, version, type, ram, port }; save(); res.json({ id });
  }));

  app.post('/api/servers/:id/power/:action', wrap(async (req, res) => {
    const { id, action } = req.params; get(id);
    if (!['start', 'stop', 'restart', 'kill'].includes(action)) throw Error('Bad action');
    await docker(action, name(id)); res.json({});
  }));
  app.delete('/api/servers/:id', wrap(async (req, res) => {
    const { id } = req.params; get(id);
    await docker('rm', '-f', name(id));
    fs.rmSync(root(id), { recursive: true, force: true }); delete db.servers[id]; save(); res.json({});
  }));
  app.get('/api/servers/:id/console', wrap(async (req, res) => {
    const { id } = req.params; get(id);
    const logs = await docker('logs', '--tail', '200', name(id));
    const stats = await docker('stats', '--no-stream', '--format', 'CPU {{.CPUPerc}} | RAM {{.MemUsage}}', name(id));
    res.json({ logs, stats });
  }));
  app.post('/api/servers/:id/command', wrap(async (req, res) => {
    const { id } = req.params; get(id);
    const cmd = String(req.body.command || '').trim();
    if (!cmd || cmd.startsWith('-')) throw Error('Bad command');
    res.json({ out: await docker('exec', name(id), 'rcon-cli', cmd) });
  }));

  app.get('/api/servers/:id/files', wrap((req, res) => {
    const { id } = req.params; get(id);
    const p = safe(id, req.query.path), st = fs.statSync(p);
    if (st.isDirectory()) return res.json({ list: fs.readdirSync(p, { withFileTypes: true }).map(e => ({ name: e.name, dir: e.isDirectory() })) });
    if (st.size > 1e6) throw Error('File too large to edit');
    res.json({ content: fs.readFileSync(p, 'utf8') });
  }));
  app.put('/api/servers/:id/files', wrap((req, res) => {
    const { id } = req.params; get(id);
    const p = safe(id, req.body.path);
    fs.writeFileSync(p, String(req.body.content)); own(p); res.json({});
  }));

  app.post('/api/servers/:id/backup', wrap(async (req, res) => {
    const { id } = req.params; get(id);
    const file = `${id}-${Date.now()}.tar.gz`;
    await run('tar', ['-czf', path.join(DATA, 'backups', file), '-C', root(id), '.']);
    res.json({ file });
  }));

  const modrinth = async url => {
    const r = await fetch('https://api.modrinth.com/v2' + url, { headers: { 'User-Agent': 'insane-panel/1.0' } });
    if (!r.ok) throw Error('Modrinth error ' + r.status); return r.json();
  };
  app.get('/api/plugins', wrap(async (req, res) => {
    const q = encodeURIComponent(req.query.q || '');
    res.json((await modrinth(`/search?query=${q}&facets=${encodeURIComponent('[["categories:paper"]]')}&limit=10`)).hits);
  }));
  app.post('/api/servers/:id/plugins', wrap(async (req, res) => {
    const { id } = req.params, s = get(id);
    if (!['PAPER', 'PURPUR'].includes(s.type)) throw Error('Plugins need Paper or Purpur');
    let url = `/project/${encodeURIComponent(req.body.project)}/version?loaders=${encodeURIComponent('["paper"]')}`;
    if (s.version !== 'LATEST') url += `&game_versions=${encodeURIComponent(JSON.stringify([s.version]))}`;
    const v = (await modrinth(url))[0];
    const f = v?.files.find(x => x.primary) || v?.files[0];
    if (!f) throw Error('No compatible version');
    const dir = safe(id, 'plugins'); fs.mkdirSync(dir, { recursive: true }); own(dir);
    const dest = safe(id, 'plugins/' + path.basename(f.filename));
    const r = await fetch(f.url); if (!r.ok) throw Error('Download failed');
    fs.writeFileSync(dest, Buffer.from(await r.arrayBuffer())); own(dest);
    res.json({ file: f.filename });
  }));
  app.listen(PORT, () => console.log(`INSANE Panel on port ${PORT}`));
}
