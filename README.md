# ⚡ INSANE HOST Minecraft Server Panel

A one-command installer for [Pterodactyl Panel](https://pterodactyl.io) and Wings, with a ready local node and INSANE HOST branding.

## 🚀 Install

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL/main/install.sh)
```

Choose option **1** (Install Panel + Local Node).

## 📋 Requirements

- Fresh Ubuntu or Debian VPS with root access
- Public IPv4 address
- 4 GB RAM or more recommended
- Open ports: 80 (panel), 8080 (Wings), 2022 (SFTP), 25565-25575 (game servers)

## ✨ Features

- Local node and 11 ports configured automatically
- Console, file manager and SFTP
- Sub-users and backups
- INSANE HOST name and basic theme

A plugin installer is not included yet. Upload plugin `.jar` files to the `plugins` folder with the file manager or SFTP.

## 🎮 Create a server

1. Open `http://YOUR-IP` and log in with your admin account.
2. Go to **Admin → Servers → Create New**.
3. Select the node `Local-Node` and a free port.
4. Set **Backup Limit** above 0 if you want backups.

## 🛠 Menu

| Option | Action |
|---|---|
| 1 | Install panel and local node |
| 2 | Re-apply theme (after the panel container is recreated) |
| 3 | Create user |
| 4 | Restart panel and Wings |
| 5 | Exit |

## 🔍 Logs

```bash
docker compose -f /opt/insane-ptero/docker-compose.yml logs panel
journalctl -u wings -n 50
```

## 🔒 Security

The default setup uses HTTP. Add a domain and HTTPS before public use.

## ❤️ Credits

- Developed by **INSANE HOST**
- Credits: INSANE HOST Development Team
- Powered by [Pterodactyl](https://github.com/pterodactyl/panel) (MIT License). Pterodactyl and Wings belong to their respective authors. INSANE HOST is not affiliated with the Pterodactyl project.
