# ⛏ Insane Host Panel

A lightweight web panel for creating and running Minecraft Java servers, with a Pterodactyl-style layout.

## Features
- Local node (on the same VPS) and multiple servers
- Admin and user accounts
- Vanilla, Paper and Fabric, with a version changer
- Live console with Start / Stop / Kill
- File manager (edit, upload, delete)
- Plugin installer (Paper) and mod installer (Fabric) powered by Modrinth
- Themes: Pterodactyl, Midnight, Purple, Light

## Requirements
- Ubuntu or Debian VPS (with systemd) and root access
- At least 2 GB RAM (4 GB or more recommended)

## Installation
Replace `USERNAME/REPO` with the address of this repository, then run as root:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/USERNAME/REPO/main/Insane-Host-Panel.sh)
```

Open the panel at `http://VPS-IP:8080`

Login: **admin** / **admin**

> ⚠️ Log in immediately after installing. The panel asks you to set a new password on first login.

## Your first server
1. **Nodes** → enter a name, location, description, total memory and port range → **Create Node**. Leave some RAM free for the system.
2. **Create Server** → choose the name, node, owner, software, version, RAM and port, then accept the EULA.
3. Wait for the installation to finish (**Refresh**), then **Manage** → **Start**.
4. Join from Minecraft using `VPS-IP:PORT`.

## Ports
| Port | Used for |
|---|---|
| 8080 | Panel |
| 25565 (or your range) | Minecraft servers (TCP) |

## Cloudflare
- **Panel:** create a Cloudflare Tunnel and set the service to `http://localhost:8080`. This gives you HTTPS. Keep port 8080 closed in your firewall when using a tunnel.
- **Minecraft:** set the A record to **DNS only** (grey cloud).

## Useful commands
```bash
systemctl status insanehost      # panel status
journalctl -u insanehost -f      # panel logs
systemctl restart insanehost     # restart (stops running servers)
```

**Update:** run the install command again. This stops running servers.

**Forgot the admin password:**
```bash
rm /home/insane/insanehost-data/admin.hash
```
Then log in right away with `admin` / `admin` and set a new password.

**Backup:** stop your servers first, then run:
```bash
tar -czf insanehost-backup.tar.gz -C /home/insane insanehost-data
```

## Uninstall
```bash
systemctl disable --now insanehost
rm -rf /opt/insanehost /etc/systemd/system/insanehost.service
systemctl daemon-reload
```
Your worlds remain in `/home/insane/insanehost-data`.

## Security and limitations
- All servers run under the same Linux user, with no Docker isolation. **Only give accounts to people you trust.** Do not use it for public or paid hosting.
- Without HTTPS, passwords are sent in plain text.
- Plugin and mod dependencies are not installed automatically.
- Back up your world before changing versions.
- This project is not affiliated with Pterodactyl and is not a full clone of it.

## Credits
Made by **Insane Host** ❤️
