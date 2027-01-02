# 🔥 INSANE HOST — Minecraft Server Panel

<p align="center">
  <img src="https://img.shields.io/badge/Insane%20Host-Panel-8b5cf6?style=for-the-badge&logo=minecraft&logoColor=white" alt="Insane Host"/>
  <img src="https://img.shields.io/badge/Node.js-20+-339933?style=for-the-badge&logo=node.js&logoColor=white" alt="Node"/>
  <img src="https://img.shields.io/badge/License-Private-red?style=for-the-badge" alt="License"/>
</p>

<p align="center">
  <b>Premium Minecraft Server Management Panel</b><br>
  Modern UI · Local Node · Real-time Console · Cloudflare Tunnel Ready
</p>

---

## ⚡ One-Line Install

```bash
curl -fsSL https://raw.githubusercontent.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL/main/install.sh | bash
```

Yeh command automatically:

1. Insane Host logo + credits dikhati hai  
2. Cloudflare Tunnel start karti hai  
3. Panel download + extract karti hai  
4. `npm install` karti hai  
5. Panel start karti hai  

---

## 🌐 Port & Access

| Type          | Address                          |
|---------------|----------------------------------|
| **Panel Port**    | `3000`                           |
| **Local URL**     | `http://localhost:3000`          |
| **Public URL**    | Cloudflare Tunnel se milta hai (install ke baad terminal mein dikhega) |

Minecraft server ports (auto-assigned):

| Server Type   | Port Range      |
|---------------|-----------------|
| Java          | `25565 – 25665` |
| Proxy         | `25700 – 25799` |
| Bedrock       | `19132 – 19232` |

---

## 🔑 Default Login

| Field    | Value      |
|----------|------------|
| Username | `admin`    |
| Password | `admin123` |

> ⚠️ **Pehli login ke baad password zaroor change karo.**

---

## ✨ Features

- **Local Node** — Admins seedha is machine pe server create kar sakte hain  
- Modern dark theme (Violet + Cyan Insane Host branding)  
- Real-time console, live CPU/RAM/Disk stats  
- File Manager, Plugins, Worlds, Backups  
- Multi-user + subusers support  
- Auto port assignment by server type  
- Supports: Vanilla, Paper, Purpur, Fabric, Forge, Velocity, BungeeCord, Bedrock (Nukkit) aur zyada  

---

## 📋 Requirements

- Linux (Ubuntu / Debian recommended)
- Node.js **18+** (script automatically 20 LTS install kar deti hai)
- Java **17** ya **21** ya **25** (Minecraft servers ke liye)
- Internet connection (download + Cloudflare Tunnel ke liye)

---

## 🛠 Manual Install (optional)

Agar one-line nahi chalana:

```bash
# 1. Repo clone / install.sh download
curl -fsSL https://raw.githubusercontent.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL/main/install.sh -o install.sh
chmod +x install.sh
./install.sh
```

Ya panel files manually:

```bash
unzip panel.zip
cd panel
npm install
npm start
```

Panel chalega: **http://localhost:3000**

---

## 🔧 Useful Commands (after install)

```bash
# Panel logs
tail -f /tmp/insanehost-panel.log

# Cloudflare Tunnel logs
tail -f /tmp/insanehost-tunnel.log

# Agar PM2 use ho raha ho
pm2 logs insane-host
pm2 restart insane-host
pm2 stop insane-host
```

---

## 📁 Project Structure

```
INSANE-HOST-MINECRAFT-SERVER-PANEL/
├── install.sh          # Full automatic installer
├── README.md
└── panel/              # (after install)
    ├── app.js
    ├── package.json
    ├── public/
    ├── views/
    └── servers/
```

---

## 👨‍💻 Credits

```
██╗███╗   ██╗███████╗ █████╗ ███╗   ██╗███████╗
██║████╗  ██║██╔════╝██╔══██╗████╗  ██║██╔════╝
██║██╔██╗ ██║███████╗███████║██╔██╗ ██║█████╗
██║██║╚██╗██║╚════██║██╔══██║██║╚██╗██║██╔══╝
██║██║ ╚████║███████║██║  ██║██║ ╚████║███████╗
╚═╝╚═╝  ╚═══╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝╚══════╝

██╗  ██╗ ██████╗ ███████╗████████╗
██║  ██║██╔═══██╗██╔════╝╚══██╔══╝
███████║██║   ██║███████╗   ██║
██╔══██║██║   ██║╚════██║   ██║
██║  ██║╚██████╔╝███████║   ██║
╚═╝  ╚═╝ ╚═════╝ ╚══════╝   ╚═╝
```

**INSANE HOST DEVELOPMENT**  
Developed by **INSANE HOST**  
Credits: **INSANE HOST Development Team**

---

## 📜 License

Private / All Rights Reserved © 2027 Insane Host

---

<p align="center">
  <b>Made with 🔥 by Insane Host</b>
</p>
