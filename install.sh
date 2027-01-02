#!/bin/bash

# ============================================================
#  INSANE HOST - Panel Manager (Install / Update / Control)
#  Developed by INSANE HOST Development Team
# ============================================================

# Don't exit on every non-zero (menu/read/pkill etc). Critical steps check themselves.
set +e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
GRAY='\033[0;90m'
BOLD='\033[1m'
RESET='\033[0m'

# Config
ZIP_URL="https://raw.githubusercontent.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL/main/InsaneHost-MCPanel.zip"
INSTALL_DIR="${HOME}/insane-host"
BACKUP_DIR="${HOME}/insane-host-backups"
PANEL_PORT=3000
PANEL_DIR=""
PANEL_LOG="/tmp/insanehost-panel.log"
TUNNEL_LOG="/tmp/insanehost-tunnel.log"
PANEL_PID_FILE="/tmp/insanehost-panel.pid"
TUNNEL_PID_FILE="/tmp/insanehost-tunnel.pid"

# ─────────────────────────────────────────────
# Animations & Logo
# ─────────────────────────────────────────────

spinner() {
    local message="$1"
    local frames=('🔥' '✨' '⚡' '🔥' '💫' '⚡')
    local i
    for i in {1..12}; do
        printf "\r${PURPLE}  %s ${CYAN}%s${RESET}" \
            "${frames[$((i % ${#frames[@]}))]}" "$message"
        sleep 0.08
    done
    printf "\r%*s\r" 100 ""
}

fire_animation() {
    local frames=(
        '🔥       🔥'
        ' 🔥     🔥 '
        '  🔥   🔥  '
        '   🔥 🔥   '
        '    🔥    '
        '   🔥 🔥   '
        '  🔥   🔥  '
        ' 🔥     🔥 '
    )
    local frame
    for frame in "${frames[@]}"; do
        printf "\r${RED}${BOLD}%s${RESET}" "$frame"
        sleep 0.08
    done
    printf "\r                    \r"
}

show_logo() {
    clear
    fire_animation
    printf "${BLUE}${BOLD}"
    cat <<'EOF'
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
EOF
    printf "${RESET}\n"
    printf "${WHITE}${BOLD}       INSANE HOST DEVELOPMENT${RESET}\n"
    printf "${CYAN}          Developed by INSANE HOST${RESET}\n"
    printf "${GRAY}    Credits: INSANE HOST Development Team${RESET}\n"
    echo ""
}

print_step() { echo -e "${PURPLE}${BOLD}[▶]${RESET} ${WHITE}$1${RESET}"; }
print_ok()   { echo -e "${GREEN}${BOLD}[✓]${RESET} ${GREEN}$1${RESET}"; }
print_err()  { echo -e "${RED}${BOLD}[✗]${RESET} ${RED}$1${RESET}"; }
print_info() { echo -e "${CYAN}${BOLD}[i]${RESET} ${CYAN}$1${RESET}"; }
print_warn() { echo -e "${YELLOW}${BOLD}[!]${RESET} ${YELLOW}$1${RESET}"; }

resolve_panel_dir() {
    if [ -f "$INSTALL_DIR/panel/app.js" ]; then
        PANEL_DIR="$INSTALL_DIR/panel"
    elif [ -f "$INSTALL_DIR/app.js" ]; then
        PANEL_DIR="$INSTALL_DIR"
    else
        FOUND=$(find "$INSTALL_DIR" -name "app.js" -type f 2>/dev/null | head -1)
        if [ -n "$FOUND" ]; then
            PANEL_DIR=$(dirname "$FOUND")
        else
            PANEL_DIR=""
        fi
    fi
}

# ─────────────────────────────────────────────
# Menu
# ─────────────────────────────────────────────

show_menu() {
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo -e "${WHITE}${BOLD}         INSANE HOST PANEL MANAGER${RESET}"
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo ""
    echo -e "  ${GREEN}${BOLD}1)${RESET} Install          ${GRAY}# Fresh install + tunnel${RESET}"
    echo -e "  ${CYAN}${BOLD}2)${RESET} Update           ${GRAY}# Re-download panel (keep servers)${RESET}"
    echo -e "  ${RED}${BOLD}3)${RESET} Uninstall        ${GRAY}# Delete panel + all servers${RESET}"
    echo -e "  ${GREEN}${BOLD}4)${RESET} Start            ${GRAY}# Start panel + tunnel${RESET}"
    echo -e "  ${YELLOW}${BOLD}5)${RESET} Restart          ${GRAY}# Restart panel${RESET}"
    echo -e "  ${YELLOW}${BOLD}6)${RESET} Stop             ${GRAY}# Stop panel + tunnel${RESET}"
    echo -e "  ${GRAY}${BOLD}0)${RESET} Exit"
    echo ""
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo -ne "${WHITE}${BOLD}Select option [0-6]: ${RESET}"
}

# ─────────────────────────────────────────────
# Dependencies
# ─────────────────────────────────────────────

install_deps() {
    print_step "Checking system dependencies..."

    if command -v apt-get &>/dev/null; then
        PKG_INSTALL="apt-get install -y"
        PKG_UPDATE="apt-get update -y"
    elif command -v dnf &>/dev/null; then
        PKG_INSTALL="dnf install -y"
        PKG_UPDATE="dnf check-update || true"
    elif command -v yum &>/dev/null; then
        PKG_INSTALL="yum install -y"
        PKG_UPDATE="yum check-update || true"
    else
        print_err "Unsupported package manager"
        exit 1
    fi

    for cmd in curl unzip; do
        if ! command -v $cmd &>/dev/null; then
            spinner "Installing $cmd..."
            $PKG_UPDATE >/dev/null 2>&1 || true
            $PKG_INSTALL $cmd >/dev/null 2>&1
            print_ok "$cmd installed"
        else
            print_ok "$cmd already installed"
        fi
    done

    if ! command -v node &>/dev/null; then
        spinner "Installing Node.js 20 LTS..."
        if command -v apt-get &>/dev/null; then
            curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null 2>&1
            $PKG_INSTALL nodejs >/dev/null 2>&1
        else
            curl -fsSL https://rpm.nodesource.com/setup_20.x | bash - >/dev/null 2>&1 || true
            $PKG_INSTALL nodejs >/dev/null 2>&1 || true
        fi
        if ! command -v node &>/dev/null; then
            print_err "Node.js install failed"
            exit 1
        fi
        print_ok "Node.js $(node -v) installed"
    else
        print_ok "Node.js $(node -v) already installed"
    fi

    JAVA_MAJOR=$(java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)
    if [ "${JAVA_MAJOR:-0}" -lt 21 ]; then
        print_warn "Java 21+ not found"
        spinner "Installing OpenJDK 21..."
        $PKG_UPDATE >/dev/null 2>&1 || true
        $PKG_INSTALL openjdk-21-jre-headless >/dev/null 2>&1 || \
        $PKG_INSTALL java-21-openjdk-headless >/dev/null 2>&1 || \
        $PKG_INSTALL openjdk-17-jre-headless >/dev/null 2>&1 || true
        if command -v java &>/dev/null; then
            print_ok "Java $(java -version 2>&1 | head -1) installed"
        else
            print_warn "Java auto-install failed — install manually later"
        fi
    else
        print_ok "Java found: $(java -version 2>&1 | head -1)"
    fi

    install_java25
}

install_java25() {
    local dir="/opt/java25"
    [ -w /opt ] || dir="$HOME/.local/java25"
    if [ -x "$dir/bin/java" ]; then
        print_ok "Java 25 already installed"
        return 0
    fi
    local arch
    case "$(uname -m)" in
        x86_64) arch="x64" ;;
        aarch64|arm64) arch="aarch64" ;;
        *) print_warn "Java 25: unsupported arch $(uname -m)"; return 1 ;;
    esac
    print_step "Downloading Java 25..."
    local tmp="/tmp/insanehost-java25.tar.gz"
    if curl -fL "https://api.adoptium.net/v3/binary/latest/25/ga/linux/${arch}/jre/hotspot/normal/eclipse" -o "$tmp" \
        && mkdir -p "$dir" \
        && tar -xzf "$tmp" -C "$dir" --strip-components=1 \
        && "$dir/bin/java" -version >/dev/null 2>&1; then
        print_ok "Java 25 installed at $dir"
    else
        print_warn "Java 25 install failed — Minecraft 26.1+ servers will not start"
    fi
    rm -f "$tmp"
}

install_cloudflared() {
    if command -v cloudflared &>/dev/null; then
        print_ok "cloudflared already installed"
        return 0
    fi
    spinner "Installing cloudflared..."
    ARCH=$(uname -m)
    case "$ARCH" in
        x86_64) CF_ARCH="amd64" ;;
        aarch64|arm64) CF_ARCH="arm64" ;;
        *) print_err "Unsupported arch: $ARCH"; return 1 ;;
    esac
    mkdir -p "$HOME/.local/bin"
    curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${CF_ARCH}" \
        -o /tmp/cloudflared
    chmod +x /tmp/cloudflared
    if mv /tmp/cloudflared /usr/local/bin/cloudflared 2>/dev/null; then
        :
    else
        mv /tmp/cloudflared "$HOME/.local/bin/cloudflared"
        export PATH="$HOME/.local/bin:$PATH"
    fi
    print_ok "cloudflared installed"
}

start_cloudflare_tunnel() {
    print_step "Starting Cloudflare Tunnel..."
    install_cloudflared || return 1
    pkill -f "cloudflared tunnel --url" 2>/dev/null || true
    sleep 1
    rm -f "$TUNNEL_LOG"
    nohup cloudflared tunnel --url "http://localhost:${PANEL_PORT}" > "$TUNNEL_LOG" 2>&1 &
    echo $! > "$TUNNEL_PID_FILE"
    spinner "Waiting for tunnel URL..."
    PUBLIC_URL=""
    for i in {1..25}; do
        if [ -f "$TUNNEL_LOG" ]; then
            PUBLIC_URL=$(grep -oE 'https://[a-zA-Z0-9.-]+\.trycloudflare\.com' "$TUNNEL_LOG" 2>/dev/null | head -1 || true)
            [ -n "$PUBLIC_URL" ] && break
        fi
        sleep 1
    done
    if [ -n "$PUBLIC_URL" ]; then
        print_ok "Cloudflare Tunnel live"
        echo -e "  ${GREEN}${BOLD}🌐 Public URL: ${CYAN}${PUBLIC_URL}${RESET}"
        echo "$PUBLIC_URL" > /tmp/insanehost-public-url.txt
    else
        print_warn "Tunnel started (URL may appear later). Log: $TUNNEL_LOG"
    fi
}

# ─────────────────────────────────────────────
# Core actions
# ─────────────────────────────────────────────

install_mariadb() {
    if ! command -v mariadb &>/dev/null; then
        print_step "Installing MariaDB (for the Databases page)..."
        local sudo_cmd=""
        [ "$(id -u)" -ne 0 ] && sudo_cmd="sudo"
        if command -v apt-get &>/dev/null; then
            $sudo_cmd apt-get update -qq && $sudo_cmd apt-get install -y mariadb-server
        elif command -v dnf &>/dev/null; then
            $sudo_cmd dnf install -y mariadb-server
        fi
    fi
    service mariadb start &>/dev/null || systemctl start mariadb &>/dev/null
    systemctl enable mariadb &>/dev/null
    if mariadb -e "SELECT 1" &>/dev/null; then
        print_ok "MariaDB ready"
    else
        print_warn "MariaDB not ready: Databases page will not work (panel must run as root)"
    fi
}

# Copies database, servers and uploads to BACKUP_DIR. Returns 1 if anything fails.
backup_data() {
    [ -d "$PANEL_DIR" ] || return 1
    local out="$BACKUP_DIR/$(date +%F-%H%M%S)"
    local items=() item
    mkdir -p "$out" || return 1
    for item in database.db database.db-wal database.db-journal servers uploads public/uploads backups; do
        [ -e "$PANEL_DIR/$item" ] && items+=("$item")
    done
    if [ ${#items[@]} -gt 0 ]; then
        print_step "Backing up data to $out ..."
        tar -czf "$out/data.tar.gz" -C "$PANEL_DIR" "${items[@]}" || return 1
        tar -tzf "$out/data.tar.gz" >/dev/null || return 1
    fi
    if command -v mariadb-dump &>/dev/null && mariadb -e "SELECT 1" &>/dev/null; then
        mariadb-dump --all-databases > "$out/mysql.sql" || return 1
    fi
    print_ok "Backup saved: $out"
}

servers_running() {
    local p
    for p in $(pgrep java 2>/dev/null); do
        case "$(readlink "/proc/$p/cwd" 2>/dev/null)" in
            */servers/*) return 0 ;;
        esac
    done
    return 1
}

# Never deletes the panel folder: new code is copied over the old one.
do_download_panel() {
    print_step "Downloading panel..."
    local tmp
    tmp=$(mktemp -d) || return 1
    if ! curl -fsSL "$ZIP_URL" -o "$tmp/panel.zip"; then
        print_err "Download failed from $ZIP_URL"
        rm -rf "$tmp"; return 1
    fi
    if ! unzip -q "$tmp/panel.zip" -d "$tmp/new" || [ ! -f "$tmp/new/panel/app.js" ]; then
        print_err "Bad zip file. Nothing was changed."
        rm -rf "$tmp"; return 1
    fi
    local src="$tmp/new/panel"
    # user data in the zip must never overwrite yours
    rm -rf "$src"/database.db* "$src/servers" "$src/uploads" "$src/public/uploads" "$src/backups" "$src/temp"

    resolve_panel_dir
    local target="${PANEL_DIR:-$INSTALL_DIR/panel}"
    mkdir -p "$target/servers" "$target/uploads" "$target/backups" "$target/temp" "$target/public/uploads/profiles" && cp -a "$src/." "$target/" || { print_err "Copy failed"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    PANEL_DIR="$target"
    print_ok "Panel ready at $PANEL_DIR"
    cd "$PANEL_DIR" || return 1
    spinner "npm install..."
    if ! npm install --omit=dev 2>"$PANEL_LOG" && ! npm install 2>>"$PANEL_LOG"; then
        print_err "npm install failed, see $PANEL_LOG"
        return 1
    fi
    print_ok "Dependencies installed"
}

do_start_panel() {
    resolve_panel_dir
    if [ -z "$PANEL_DIR" ] || [ ! -f "$PANEL_DIR/app.js" ]; then
        print_err "Panel not installed. Choose option 1 (Install) first."
        return 1
    fi
    cd "$PANEL_DIR"

    # Stop old instance
    if command -v pm2 &>/dev/null; then
        pm2 delete insane-host 2>/dev/null || true
    fi
    if [ -f "$PANEL_PID_FILE" ]; then
        OLD_PID=$(cat "$PANEL_PID_FILE" 2>/dev/null || true)
        if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
            kill "$OLD_PID" 2>/dev/null || true
            sleep 1
        fi
    fi
    pkill -f "node app.js" 2>/dev/null || true
    sleep 1

    print_step "Starting Insane Host Panel..."
    rm -f "$PANEL_LOG"
    if command -v pm2 &>/dev/null; then
        pm2 start app.js --name insane-host --cwd "$PANEL_DIR"
        pm2 save 2>/dev/null || true
        print_ok "Started with PM2 (insane-host)"
    else
        nohup node app.js > "$PANEL_LOG" 2>&1 &
        echo $! > "$PANEL_PID_FILE"
        sleep 3
        PID=$(cat "$PANEL_PID_FILE")
        if kill -0 "$PID" 2>/dev/null; then
            print_ok "Panel started (PID: $PID)"
        else
            print_err "Panel failed to start. Last log lines:"
            echo -e "${RED}"
            tail -40 "$PANEL_LOG" 2>/dev/null || echo "(no log)"
            echo -e "${RESET}"
            print_info "Full log: $PANEL_LOG"
            return 1
        fi
    fi
    print_info "Local: http://localhost:${PANEL_PORT}"
    print_info "Login: admin / admin123"
}

do_stop() {
    print_step "Stopping panel & tunnel..."
    if command -v pm2 &>/dev/null; then
        pm2 stop insane-host 2>/dev/null || true
        pm2 delete insane-host 2>/dev/null || true
    fi
    if [ -f "$PANEL_PID_FILE" ]; then
        kill "$(cat "$PANEL_PID_FILE")" 2>/dev/null || true
        rm -f "$PANEL_PID_FILE"
    fi
    pkill -f "node app.js" 2>/dev/null || true
    if [ -f "$TUNNEL_PID_FILE" ]; then
        kill "$(cat "$TUNNEL_PID_FILE")" 2>/dev/null || true
        rm -f "$TUNNEL_PID_FILE"
    fi
    pkill -f "cloudflared tunnel --url" 2>/dev/null || true
    print_ok "Stopped"
}

do_uninstall() {
    echo ""
    print_warn "This will DELETE panel + ALL servers + data under $INSTALL_DIR"
    echo -ne "${RED}${BOLD}Type YES to confirm: ${RESET}"
    if [ -r /dev/tty ]; then
        read -r CONFIRM < /dev/tty
    else
        CONFIRM=""
    fi
    if [ "$CONFIRM" != "YES" ]; then
        print_info "Cancelled"
        return 0
    fi
    do_stop
    resolve_panel_dir
    if [ -n "$PANEL_DIR" ] && ! backup_data; then
        print_err "Backup failed. Nothing was deleted."
        return 1
    fi
    print_step "Removing files..."
    rm -rf "$INSTALL_DIR"
    rm -f /tmp/insanehost-*.log /tmp/insanehost-*.pid /tmp/insanehost-public-url.txt
    print_ok "Uninstalled completely"
}

do_install() {
    resolve_panel_dir
    if [ -n "$PANEL_DIR" ]; then
        print_info "Panel already installed: running safe update instead"
        do_update
        return
    fi
    cd "$HOME" || return 1
    install_deps
    install_mariadb
    echo ""
    start_cloudflare_tunnel
    echo ""
    do_download_panel || return 1
    echo ""
    do_start_panel
    echo ""
    show_summary
}

do_update() {
    cd "$HOME" || return 1
    resolve_panel_dir
    if [ -z "$PANEL_DIR" ]; then
        print_err "No install found in $INSTALL_DIR (running as $(whoami)). Use Install instead."
        return 1
    fi
    if servers_running; then
        print_err "Minecraft servers are running. Stop them in the panel first, then update."
        return 1
    fi
    install_deps
    install_mariadb
    do_stop
    if ! backup_data; then
        print_err "Backup failed. Update cancelled, nothing was changed."
        do_start_panel
        return 1
    fi
    if ! do_download_panel; then
        print_err "Update failed. Your data is safe."
        do_start_panel
        return 1
    fi
    echo ""
    start_cloudflare_tunnel
    echo ""
    do_start_panel
    echo ""
    show_summary
}

show_summary() {
    echo ""
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo -e "${WHITE}${BOLD}   INSANE HOST PANEL — READY${RESET}"
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo ""
    echo -e "  ${CYAN}Local URL:${RESET}   http://localhost:${PANEL_PORT}"
    if [ -f /tmp/insanehost-public-url.txt ]; then
        echo -e "  ${CYAN}Public URL:${RESET}  $(cat /tmp/insanehost-public-url.txt)"
    else
        echo -e "  ${CYAN}Public URL:${RESET}  check $TUNNEL_LOG"
    fi
    echo ""
    echo -e "  ${YELLOW}Login:${RESET}  admin / admin123"
    echo -e "  ${RED}${BOLD}⚠  Change password after first login!${RESET}"
    echo ""
    echo -e "  ${GRAY}Path: ${PANEL_DIR:-$INSTALL_DIR}${RESET}"
    echo -e "  ${GRAY}Logs: $PANEL_LOG${RESET}"
    echo -e "  ${GRAY}Credits: INSANE HOST Development Team${RESET}"
    echo ""
}

# ─────────────────────────────────────────────
# MAIN
# ─────────────────────────────────────────────

main() {
    set +e

    # ── CRITICAL FIX ──────────────────────────────────────────
    # curl ... | bash feeds the SCRIPT itself on stdin.
    # Any read without /dev/tty eats the rest of the script → instant exit.
    # Solution: if stdin is not a terminal, re-download/copy to a file and re-exec.
    if [ ! -t 0 ] && [ -z "${INSANE_HOST_REEXEC:-}" ]; then
        SELF_TMP="/tmp/insanehost-install-$$.sh"
        # Prefer re-fetching the known raw URL so we always get a full file
        RAW_URL="https://raw.githubusercontent.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL/main/install.sh"
        if curl -fsSL "$RAW_URL" -o "$SELF_TMP" 2>/dev/null; then
            chmod +x "$SELF_TMP"
            export INSANE_HOST_REEXEC=1
            exec bash "$SELF_TMP" "$@"
        fi
        # Fallback: copy from BASH_SOURCE if available
        if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
            cp "${BASH_SOURCE[0]}" "$SELF_TMP" 2>/dev/null || true
            chmod +x "$SELF_TMP" 2>/dev/null || true
            if [ -f "$SELF_TMP" ]; then
                export INSANE_HOST_REEXEC=1
                exec bash "$SELF_TMP" "$@"
            fi
        fi
        # Last resort: continue, menu will default carefully
        echo "[!] Running from pipe without TTY — interactive menu may be limited"
    fi
    # ─────────────────────────────────────────────────────────

    show_logo

    ACTION="${1:-}"

    # If user passed an argument, run once and exit
    if [ -n "$ACTION" ]; then
        case "$ACTION" in
            install|1)   do_install ;;
            update|2)    do_update ;;
            uninstall|3) do_uninstall ;;
            start|4)
                resolve_panel_dir
                start_cloudflare_tunnel
                do_start_panel
                show_summary
                ;;
            restart|5)
                do_stop
                sleep 1
                start_cloudflare_tunnel
                do_start_panel
                show_summary
                ;;
            stop|6) do_stop ;;
            *)
                print_err "Unknown action: $ACTION"
                print_info "Use: install | update | uninstall | start | restart | stop"
                exit 1
                ;;
        esac
        exit 0
    fi

    # Interactive menu LOOP — never silent-exit
    while true; do
        show_menu

        CHOICE=""
        if [ -r /dev/tty ]; then
            # Force read from real keyboard
            read -r CHOICE < /dev/tty || true
        elif [ -t 0 ]; then
            read -r CHOICE || true
        else
            print_warn "No interactive terminal — run: bash install.sh install"
            print_info "Or: bash <(curl -fsSL https://raw.githubusercontent.com/shazadaumer2908-arch/INSANE-HOST-MINECRAFT-SERVER-PANEL/main/install.sh)"
            exit 1
        fi

        # Trim spaces
        CHOICE=$(echo "$CHOICE" | tr -d '[:space:]')

        if [ -z "$CHOICE" ]; then
            print_warn "Empty input — showing menu again"
            sleep 1
            show_logo
            continue
        fi

        echo ""
        case "$CHOICE" in
            1)
                do_install
                ;;
            2)
                do_update
                ;;
            3)
                do_uninstall
                ;;
            4)
                resolve_panel_dir
                start_cloudflare_tunnel
                do_start_panel
                show_summary
                ;;
            5)
                do_stop
                sleep 1
                start_cloudflare_tunnel
                do_start_panel
                show_summary
                ;;
            6)
                do_stop
                ;;
            0|q|Q|exit)
                print_info "Bye 👋"
                exit 0
                ;;
            *)
                print_err "Invalid option: '$CHOICE'"
                sleep 1
                show_logo
                continue
                ;;
        esac

        # After an action, pause then return to menu
        echo ""
        echo -ne "${CYAN}${BOLD}Press Enter to return to menu (or Ctrl+C to exit)...${RESET} "
        if [ -r /dev/tty ]; then
            read -r _ < /dev/tty || true
        else
            read -r _ || true
        fi
        show_logo
    done
}

main "$@"
