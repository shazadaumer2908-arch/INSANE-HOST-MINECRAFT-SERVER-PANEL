#!/bin/bash

# ============================================================
#  INSANE HOST - Automatic Panel Installer
#  Developed by INSANE HOST Development Team
# ============================================================

set -e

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
ZIP_URL="https://files.catbox.moe/t7xk9t.zip"
INSTALL_DIR="$HOME/insane-host"
PANEL_PORT=3000
PANEL_DIR=""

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

print_step() {
    echo -e "${PURPLE}${BOLD}[▶]${RESET} ${WHITE}$1${RESET}"
}

print_ok() {
    echo -e "${GREEN}${BOLD}[✓]${RESET} ${GREEN}$1${RESET}"
}

print_err() {
    echo -e "${RED}${BOLD}[✗]${RESET} ${RED}$1${RESET}"
}

print_info() {
    echo -e "${CYAN}${BOLD}[i]${RESET} ${CYAN}$1${RESET}"
}

# ─────────────────────────────────────────────
# System checks & dependencies
# ─────────────────────────────────────────────

check_root_warning() {
    if [ "$EUID" -eq 0 ]; then
        print_info "Running as root — OK, but recommended to use a normal user."
    fi
}

install_deps() {
    print_step "Checking system dependencies..."

    # Detect package manager
    if command -v apt-get &>/dev/null; then
        PKG="apt-get"
        UPDATE="apt-get update -y"
        INSTALL="apt-get install -y"
    elif command -v yum &>/dev/null; then
        PKG="yum"
        UPDATE="yum check-update || true"
        INSTALL="yum install -y"
    elif command -v dnf &>/dev/null; then
        PKG="dnf"
        UPDATE="dnf check-update || true"
        INSTALL="dnf install -y"
    else
        print_err "Unsupported package manager. Install curl, unzip, nodejs manually."
        exit 1
    fi

    # Basic tools
    for cmd in curl unzip; do
        if ! command -v $cmd &>/dev/null; then
            spinner "Installing $cmd..."
            $UPDATE >/dev/null 2>&1
            $INSTALL $cmd >/dev/null 2>&1
            print_ok "$cmd installed"
        else
            print_ok "$cmd already installed"
        fi
    done

    # Node.js
    if ! command -v node &>/dev/null; then
        spinner "Installing Node.js 20 LTS..."
        if [ "$PKG" = "apt-get" ]; then
            curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null 2>&1
            $INSTALL nodejs >/dev/null 2>&1
        else
            # Fallback: use nvm-style or nodesource for others
            curl -fsSL https://rpm.nodesource.com/setup_20.x | bash - >/dev/null 2>&1 || true
            $INSTALL nodejs >/dev/null 2>&1 || true
        fi
        if command -v node &>/dev/null; then
            print_ok "Node.js $(node -v) installed"
        else
            print_err "Node.js install failed. Install Node 18+ manually then re-run."
            exit 1
        fi
    else
        print_ok "Node.js $(node -v) already installed"
    fi

    # npm
    if ! command -v npm &>/dev/null; then
        print_err "npm not found after Node install"
        exit 1
    fi
    print_ok "npm $(npm -v) ready"
}

# ─────────────────────────────────────────────
# Cloudflare Tunnel (quick tunnel)
# ─────────────────────────────────────────────

install_cloudflared() {
    if command -v cloudflared &>/dev/null; then
        print_ok "cloudflared already installed"
        return
    fi

    spinner "Installing cloudflared..."
    ARCH=$(uname -m)
    case "$ARCH" in
        x86_64)  CF_ARCH="amd64" ;;
        aarch64|arm64) CF_ARCH="arm64" ;;
        *) print_err "Unsupported architecture: $ARCH"; exit 1 ;;
    esac

    CF_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${CF_ARCH}"
    curl -fsSL "$CF_URL" -o /tmp/cloudflared
    chmod +x /tmp/cloudflared
    mv /tmp/cloudflared /usr/local/bin/cloudflared 2>/dev/null || mv /tmp/cloudflared "$HOME/.local/bin/cloudflared"
    mkdir -p "$HOME/.local/bin"
    export PATH="$HOME/.local/bin:$PATH"

    if command -v cloudflared &>/dev/null; then
        print_ok "cloudflared installed"
    else
        print_err "cloudflared install failed"
        exit 1
    fi
}

start_cloudflare_tunnel() {
    print_step "Starting Cloudflare Tunnel..."
    install_cloudflared

    # Kill any old tunnel on same port
    pkill -f "cloudflared tunnel --url" 2>/dev/null || true
    sleep 1

    # Start quick tunnel in background, capture URL
    TUNNEL_LOG="/tmp/insanehost-tunnel.log"
    rm -f "$TUNNEL_LOG"
    nohup cloudflared tunnel --url "http://localhost:${PANEL_PORT}" > "$TUNNEL_LOG" 2>&1 &
    TUNNEL_PID=$!
    echo $TUNNEL_PID > /tmp/insanehost-tunnel.pid

    spinner "Waiting for tunnel URL..."
    PUBLIC_URL=""
    for i in {1..30}; do
        if [ -f "$TUNNEL_LOG" ]; then
            PUBLIC_URL=$(grep -oE 'https://[a-zA-Z0-9.-]+\.trycloudflare\.com' "$TUNNEL_LOG" | head -1 || true)
            if [ -n "$PUBLIC_URL" ]; then
                break
            fi
        fi
        sleep 1
    done

    if [ -n "$PUBLIC_URL" ]; then
        print_ok "Cloudflare Tunnel is live!"
        echo ""
        echo -e "${GREEN}${BOLD}  🌐 Public URL: ${CYAN}${PUBLIC_URL}${RESET}"
        echo ""
        echo "$PUBLIC_URL" > /tmp/insanehost-public-url.txt
    else
        print_info "Tunnel starting in background (URL may appear shortly in logs)"
        print_info "Check: tail -f $TUNNEL_LOG"
    fi
}

# ─────────────────────────────────────────────
# Download & Install Panel
# ─────────────────────────────────────────────

download_and_install() {
    print_step "Preparing install directory..."
    mkdir -p "$INSTALL_DIR"
    cd "$INSTALL_DIR"

    # Clean old install if exists
    if [ -d "panel" ]; then
        print_info "Removing previous panel folder..."
        rm -rf panel
    fi

    spinner "Downloading Insane Host Panel..."
    ZIP_FILE="insanehost-panel.zip"
    if ! curl -fsSL "$ZIP_URL" -o "$ZIP_FILE"; then
        print_err "Download failed. Check the URL or internet connection."
        exit 1
    fi
    print_ok "Download complete"

    spinner "Extracting panel..."
    unzip -o -q "$ZIP_FILE"
    rm -f "$ZIP_FILE"

    # Find panel folder
    if [ -d "panel" ]; then
        PANEL_DIR="$INSTALL_DIR/panel"
    else
        # Sometimes zip extracts files directly
        PANEL_DIR="$INSTALL_DIR"
    fi

    if [ ! -f "$PANEL_DIR/package.json" ] && [ ! -f "$PANEL_DIR/app.js" ]; then
        # Look one level deeper
        FOUND=$(find "$INSTALL_DIR" -name "package.json" -type f | head -1)
        if [ -n "$FOUND" ]; then
            PANEL_DIR=$(dirname "$FOUND")
        else
            print_err "Could not find panel files after unzip"
            exit 1
        fi
    fi

    print_ok "Panel extracted → $PANEL_DIR"
    cd "$PANEL_DIR"

    spinner "Installing npm packages (this may take a minute)..."
    npm install --silent 2>/dev/null || npm install
    print_ok "Dependencies installed"
}

# ─────────────────────────────────────────────
# Start Panel
# ─────────────────────────────────────────────

start_panel() {
    print_step "Starting Insane Host Panel..."
    cd "$PANEL_DIR"

    # Prefer pm2 if available
    if command -v pm2 &>/dev/null; then
        pm2 delete insane-host 2>/dev/null || true
        pm2 start app.js --name insane-host
        pm2 save 2>/dev/null || true
        print_ok "Panel started with PM2 (name: insane-host)"
        print_info "Commands: pm2 logs insane-host | pm2 restart insane-host | pm2 stop insane-host"
    else
        # Background with nohup
        nohup node app.js > /tmp/insanehost-panel.log 2>&1 &
        PANEL_PID=$!
        echo $PANEL_PID > /tmp/insanehost-panel.pid
        sleep 2
        if kill -0 $PANEL_PID 2>/dev/null; then
            print_ok "Panel started (PID: $PANEL_PID)"
            print_info "Logs: tail -f /tmp/insanehost-panel.log"
        else
            print_err "Panel failed to start. Check /tmp/insanehost-panel.log"
            exit 1
        fi
    fi
}

# ─────────────────────────────────────────────
# Final summary
# ─────────────────────────────────────────────

show_summary() {
    echo ""
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo -e "${WHITE}${BOLD}   INSANE HOST PANEL — INSTALL COMPLETE${RESET}"
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo ""
    echo -e "  ${CYAN}Local URL:${RESET}   http://localhost:${PANEL_PORT}"
    if [ -f /tmp/insanehost-public-url.txt ]; then
        echo -e "  ${CYAN}Public URL:${RESET}  $(cat /tmp/insanehost-public-url.txt)"
    else
        echo -e "  ${CYAN}Public URL:${RESET}  (check tunnel log /tmp/insanehost-tunnel.log)"
    fi
    echo ""
    echo -e "  ${YELLOW}Login:${RESET}"
    echo -e "    Username: ${BOLD}admin${RESET}"
    echo -e "    Password: ${BOLD}admin123${RESET}"
    echo ""
    echo -e "  ${RED}${BOLD}⚠  Change the password after first login!${RESET}"
    echo ""
    echo -e "  ${GRAY}Install path: $PANEL_DIR${RESET}"
    echo -e "  ${GRAY}Credits: INSANE HOST Development Team${RESET}"
    echo ""
    echo -e "${PURPLE}${BOLD}════════════════════════════════════════════${RESET}"
    echo ""
}

# ─────────────────────────────────────────────
# MAIN
# ─────────────────────────────────────────────

main() {
    show_logo
    check_root_warning

    echo -e "${YELLOW}${BOLD}  Starting fully automatic installation...${RESET}"
    echo ""

    # 1. Dependencies
    install_deps
    echo ""

    # 2. Cloudflare Tunnel FIRST (as requested)
    start_cloudflare_tunnel
    echo ""

    # 3. Download + install panel
    download_and_install
    echo ""

    # 4. Start panel
    start_panel
    echo ""

    show_summary
}

main "$@"
