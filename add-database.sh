#!/usr/bin/env bash
# Adds a Pterodactyl-style "Databases" page. Deletes nothing.
set -e
PANEL="${PANEL:-/root/insane-host/panel}"
[ -f "$PANEL/app.js" ] || { echo "Panel not found: $PANEL"; exit 1; }
MARK="app.get('/servers/:id/settings'"
grep -qF "$MARK" "$PANEL/app.js" || { echo "Unknown app.js version, nothing changed"; exit 1; }

if ! command -v mariadb >/dev/null; then
    apt-get update && apt-get install -y mariadb-server
fi
service mariadb start
systemctl enable mariadb 2>/dev/null || true
mariadb -e "SELECT 1" >/dev/null

BK="/root/panel-code-backup-$(date +%F-%H%M%S)"
mkdir -p "$BK"
cp "$PANEL/app.js" "$PANEL/database.db" "$PANEL/views/servers/dashboard.ejs" "$BK/"
echo "Backup: $BK"

cat > "$PANEL/databases.js" <<'JS'
const crypto = require('crypto');
const { execFile } = require('child_process');
const LIMIT = 3; // databases per server

function sql(statements) {
    return new Promise((resolve, reject) => {
        const child = execFile('mariadb', ['--batch'], { timeout: 15000 }, (err, out, errOut) =>
            err ? reject(new Error(errOut || err.message)) : resolve(out));
        child.stdin.end(statements);
    });
}

module.exports = (app, { requireAuth, isAuthorized, getTemplateVars, dbGet, dbAll, dbRun }) => {
    const ready = dbRun(`CREATE TABLE IF NOT EXISTS server_databases (
        id INTEGER PRIMARY KEY AUTOINCREMENT, server_id INTEGER NOT NULL,
        db_name TEXT UNIQUE NOT NULL, db_user TEXT NOT NULL, db_password TEXT NOT NULL)`);
    ready.catch(err => console.error('Databases table:', err));

    const route = (method, url, handler) => app[method](url, requireAuth, async (req, res) => {
        try {
            await ready;
            const id = parseInt(req.params.id, 10);
            if (!id || !await isAuthorized(req, String(id))) return res.status(403).send('Access denied');
            const server = await dbGet('SELECT * FROM servers WHERE id = ?', [id]);
            if (!server) return res.status(404).send('Server not found');
            await handler(req, res, server);
        } catch (err) {
            console.error('Database feature:', err.message);
            res.status(500).send('Database action failed. Check the panel log.');
        }
    });

    route('get', '/servers/:id/databases', async (req, res, server) => {
        const databases = await dbAll('SELECT * FROM server_databases WHERE server_id = ?', [server.id]);
        res.render('servers/databases', await getTemplateVars(req, server, {
            databases, limit: LIMIT, error: req.query.error || '', title: server.name + ' - Databases'
        }));
    });

    route('post', '/servers/:id/databases/create', async (req, res, server) => {
        const back = `/servers/${server.id}/databases`;
        const fail = msg => res.redirect(back + '?error=' + encodeURIComponent(msg));
        const name = String(req.body.name || '').trim().toLowerCase();
        if (!/^[a-z0-9_]{1,20}$/.test(name)) return fail('Name: 1-20 letters, numbers or _');
        const count = await dbGet('SELECT COUNT(*) AS n FROM server_databases WHERE server_id = ?', [server.id]);
        if (count.n >= LIMIT) return fail('Database limit reached');
        const db = `s${server.id}_${name}`;
        if (await dbGet('SELECT id FROM server_databases WHERE db_name = ?', [db])) return fail('Name already used');
        const user = `u${server.id}_${crypto.randomBytes(4).toString('hex')}`;
        const pass = crypto.randomBytes(16).toString('hex');
        const grant = db.replace(/_/g, '\\_');
        let statements = `CREATE DATABASE \`${db}\`;\n`;
        for (const host of ['localhost', '127.0.0.1']) {
            statements += `CREATE USER '${user}'@'${host}' IDENTIFIED BY '${pass}';\n`;
            statements += `GRANT ALL PRIVILEGES ON \`${grant}\`.* TO '${user}'@'${host}';\n`;
        }
        await sql(statements);
        await dbRun('INSERT INTO server_databases (server_id, db_name, db_user, db_password) VALUES (?, ?, ?, ?)',
            [server.id, db, user, pass]);
        res.redirect(back);
    });

    route('post', '/servers/:id/databases/:dbId/delete', async (req, res, server) => {
        const row = await dbGet('SELECT * FROM server_databases WHERE id = ? AND server_id = ?', [req.params.dbId, server.id]);
        if (row) {
            await sql(`DROP DATABASE IF EXISTS \`${row.db_name}\`;
DROP USER IF EXISTS '${row.db_user}'@'localhost', '${row.db_user}'@'127.0.0.1';`);
            await dbRun('DELETE FROM server_databases WHERE id = ?', [row.id]);
        }
        res.redirect(`/servers/${server.id}/databases`);
    });
};
JS

cat > "$PANEL/views/servers/databases.ejs" <<'EJS'
<%- include('../partials/header') %>
<div class="card" style="padding:18px;margin-bottom:16px;">
    <h2><i class="fas fa-database"></i> Databases (<%= databases.length %>/<%= limit %>)</h2>
    <a href="/servers/<%= server.id %>">Back to server</a>
    <% if (error) { %><p style="color:var(--danger);"><%= error %></p><% } %>
    <form method="POST" action="/servers/<%= server.id %>/databases/create" style="display:flex;gap:10px;flex-wrap:wrap;margin-top:14px;">
        <input class="form-control" name="name" placeholder="Database name, e.g. economy" required maxlength="20" style="flex:1;min-width:200px;">
        <button type="submit" class="btn btn-primary">New Database</button>
    </form>
</div>
<% databases.forEach(d => { %>
<div class="card" style="padding:18px;margin-bottom:12px;word-break:break-all;">
    <p>Host: <code>127.0.0.1</code> &nbsp; Port: <code>3306</code></p>
    <p>Database: <code><%= d.db_name %></code></p>
    <p>Username: <code><%= d.db_user %></code></p>
    <p>Password: <code><%= d.db_password %></code></p>
    <form method="POST" action="/servers/<%= server.id %>/databases/<%= d.id %>/delete" onsubmit="return confirm('Delete this database and all its data?')">
        <button type="submit" class="btn btn-danger">Delete</button>
    </form>
</div>
<% }) %>
<%- include('../partials/footer') %>
EJS

PANEL="$PANEL" python3 - <<'PY'
import os
p = os.environ['PANEL']
def insert(f, marker, text):
    s = open(f, newline='').read()
    if text.strip() in s: return
    if marker not in s:
        print('Button not added; open /servers/<id>/databases directly'); return
    open(f, 'w', newline='').write(s.replace(marker, text + marker, 1))
insert(p + '/app.js', "app.get('/servers/:id/settings'",
       "require('./databases')(app, { requireAuth, isAuthorized, getTemplateVars, dbGet, dbAll, dbRun });\n\n")
insert(p + '/views/servers/dashboard.ejs', '<!-- Stats Grid',
       '<a href="/servers/<%= server.id %>/databases" class="btn btn-secondary" style="margin-bottom:20px;"><i class="fas fa-database"></i> Databases</a>\n')
PY
node --check "$PANEL/app.js"
echo "DONE. Servers stop karo, phir panel restart karo."
