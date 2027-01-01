#!/usr/bin/env bash
# INSANE HOST Panel installer (Ubuntu/Debian)
REPO_URL="https://github.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL.git"
DIR=/opt/insane-panel
RED='\033[31m'; BLUE='\033[34m'; PURPLE='\033[35m'; CYAN='\033[36m'; WHITE='\033[97m'; GRAY='\033[90m'; BOLD='\033[1m'; RESET='\033[0m'

loading() {
    local message="$1"
    local frames=('🔥' '✨' '⚡' '🔥' '💫' '⚡')
    local i
    for i in {1..12}; do
        printf "\r${PURPLE}  %s ${CYAN}%s${RESET}" "${frames[$((i % ${#frames[@]}))]}" "$message"
        sleep 0.08
    done
    printf "\r%*s\r" 100 ""
}

fire_animation() {
    local frames=('🔥       🔥' ' 🔥     🔥 ' '  🔥   🔥  ' '   🔥 🔥   ' '    🔥    ' '   🔥 🔥   ' '  🔥   🔥  ' ' 🔥     🔥 ')
    local frame
    for frame in "${frames[@]}"; do
        printf "\r${RED}${BOLD}%s${RESET}" "$frame"
        sleep 0.08
    done
    printf "\r                    \r"
}

show_logo() {
    printf "${BLUE}${BOLD}"
    cat <<'LOGO'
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
LOGO
    printf "${RESET}\n"
    printf "${WHITE}${BOLD}       INSANE HOST DEVELOPMENT${RESET}\n"
    printf "${CYAN}          Developed by INSANE HOST${RESET}\n"
    printf "${GRAY}    Credits: INSANE HOST Development Team${RESET}\n"
}

install_panel() {
    set -e
    loading "Installing dependencies"
    apt-get update && apt-get install -y curl git tar
    command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh
    if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
        curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
        apt-get install -y nodejs
    fi
    [ -d "$DIR/.git" ] || git clone "$REPO_URL" "$DIR"
    cd "$DIR" && npm install --omit=dev
    npm run createuser
    cat > /etc/systemd/system/insane-panel.service <<UNIT
[Unit]
Description=INSANE HOST Panel
After=docker.service
Requires=docker.service
[Service]
WorkingDirectory=$DIR
ExecStart=$(command -v node) server.js
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload && systemctl enable --now insane-panel
    printf "${CYAN}Done! Open http://YOUR-IP:7070${RESET}\n"
}

[ "$EUID" -eq 0 ] || { echo "Run as root"; exit 1; }
clear; fire_animation; show_logo
printf "\n1) Install\n2) Update\n3) Create admin\n4) Restart\n5) Uninstall (keeps data)\n6) Exit\n"
read -rp "Choose: " c
case "$c" in
    1) install_panel ;;
    2) cd "$DIR" && git pull && npm install --omit=dev && systemctl restart insane-panel ;;
    3) cd "$DIR" && npm run createuser && systemctl restart insane-panel ;;
    4) systemctl restart insane-panel ;;
    5) systemctl disable --now insane-panel; rm -f /etc/systemd/system/insane-panel.service; systemctl daemon-reload ;;
    *) exit 0 ;;
esac
