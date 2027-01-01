#!/usr/bin/env bash
# INSANE HOST Panel installer (Ubuntu/Debian)

DIR=/opt/insane-ptero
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

dc() { docker compose -f "$DIR/docker-compose.yml" "$@"; }
art() { dc exec -T panel php artisan "$@"; }

apply_theme() {
    dc exec -T panel sh -s <<'SH'
f=/app/resources/views/templates/wrapper.blade.php
grep -q insane-theme $f && exit 0
cat > /tmp/theme.html <<'HTML'
<style id="insane-theme">
body{background:linear-gradient(135deg,#0b0718,#1d1040 60%,#06283a)!important;background-attachment:fixed!important}
#app>div>div:first-child{background:#17102b!important;border-bottom:2px solid #8b5cf6}
#insane-credit{position:fixed;right:10px;bottom:6px;color:#22d3ee;font-size:12px;pointer-events:none}
</style>
<div id="insane-credit">INSANE HOST · Developed by INSANE HOST Development Team</div>
HTML
sed -i '/<\/body>/e cat /tmp/theme.html' $f
php /app/artisan view:clear
SH
}

install_panel() {
    set -e
    [ ! -e /etc/pterodactyl/config.yml ] && [ ! -e "$DIR/docker-compose.yml" ] || { echo "Pterodactyl/Wings already present. Use a fresh VPS."; exit 1; }
    loading "Installing Docker"
    apt-get update && apt-get install -y curl openssl
    command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh
    systemctl enable --now docker
    IP=$(curl -4fsS https://api.ipify.org)
    read -rp "VPS public IP [$IP]: " x; IP=${x:-$IP}
    read -rp "Your email: " EMAIL
    DBPASS=$(openssl rand -hex 16)
    mkdir -p "$DIR" /etc/pterodactyl /var/lib/pterodactyl
    cat > "$DIR/docker-compose.yml" <<YML
services:
  database:
    image: mariadb:10.11
    restart: always
    environment:
      MYSQL_ROOT_PASSWORD: $(openssl rand -hex 16)
      MYSQL_DATABASE: panel
      MYSQL_USER: pterodactyl
      MYSQL_PASSWORD: $DBPASS
    volumes: ["./database:/var/lib/mysql"]
  cache:
    image: redis:alpine
    restart: always
  panel:
    image: ghcr.io/pterodactyl/panel:v1.15.1
    restart: always
    ports: ["80:80"]
    depends_on: [database, cache]
    volumes: ["./var:/app/var", "./logs:/app/storage/logs"]
    environment:
      APP_NAME: "INSANE HOST"
      APP_URL: "http://$IP"
      APP_ENV: production
      APP_ENVIRONMENT_ONLY: "false"
      APP_TIMEZONE: UTC
      APP_SERVICE_AUTHOR: "$EMAIL"
      DB_HOST: database
      DB_PORT: "3306"
      DB_PASSWORD: $DBPASS
      CACHE_DRIVER: redis
      SESSION_DRIVER: redis
      QUEUE_DRIVER: redis
      REDIS_HOST: cache
YML
    chmod 600 "$DIR/docker-compose.yml"
    dc up -d
    loading "Waiting for panel (first start takes a few minutes)"
    for i in {1..120}; do curl -fs -o /dev/null http://127.0.0.1 && break; sleep 5; done
    curl -fs -o /dev/null http://127.0.0.1 || { echo "Panel did not start: docker compose -f $DIR/docker-compose.yml logs panel"; exit 1; }

    echo "Create your admin account (answer yes for administrator):"
    dc exec panel php artisan p:user:make

    loading "Creating local node"
    MEM=$(free -m | awk '/Mem:/{print $2-1024}')
    DISK=$(df -m /var/lib | awk 'NR==2{print int($4*0.8)}')
    art p:location:make --short=local --long="INSANE HOST Local"
    art p:node:make --name=Local-Node --description="INSANE HOST local node" --locationId=1 \
        --fqdn="$IP" --public=1 --scheme=http --proxy=0 --maintenance=0 \
        --maxMemory="$MEM" --overallocateMemory=0 --maxDisk="$DISK" --overallocateDisk=0 \
        --uploadSize=100 --daemonListeningPort=8080 --daemonSFTPPort=2022 \
        --daemonBase=/var/lib/pterodactyl/volumes
    art tinker --execute="for(\$p=25565;\$p<=25575;\$p++){Pterodactyl\\Models\\Allocation::firstOrCreate(['node_id'=>1,'ip'=>'0.0.0.0','port'=>\$p],['ip_alias'=>'$IP']);}"

    loading "Installing Wings"
    ARCH=$([ "$(uname -m)" = x86_64 ] && echo amd64 || echo arm64)
    curl -fL -o /usr/local/bin/wings "https://github.com/pterodactyl/wings/releases/download/v1.13.3/wings_linux_$ARCH"
    chmod +x /usr/local/bin/wings
    art p:node:configuration 1 > /etc/pterodactyl/config.yml
    chmod 600 /etc/pterodactyl/config.yml
    cat > /etc/systemd/system/wings.service <<'UNIT'
[Unit]
Description=Pterodactyl Wings
After=docker.service
Requires=docker.service
[Service]
WorkingDirectory=/etc/pterodactyl
ExecStart=/usr/local/bin/wings
LimitNOFILE=4096
Restart=on-failure
RestartSec=5s
[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload && systemctl enable --now wings
    apply_theme
    printf "${CYAN}Done! Panel: http://$IP  (ports 80, 8080, 2022, 25565-25575 open rakho)${RESET}\n"
}

[ "$EUID" -eq 0 ] || { echo "Run as root"; exit 1; }
clear; fire_animation; show_logo
printf "\n1) Install Panel + Local Node\n2) Re-apply theme\n3) Create user\n4) Restart\n5) Exit\n"
read -rp "Choose: " c
case "$c" in
    1) install_panel ;;
    2) apply_theme ;;
    3) dc exec panel php artisan p:user:make ;;
    4) dc restart; systemctl restart wings ;;
    *) exit 0 ;;
esac
