#!/usr/bin/env bash
# ==============================================================================
# DSNVPS v8.0.0 - Universal Cross-OS Self-Healing Installer, Auto-Security &
#                 Enterprise 2026+ Performance Optimizer
# Repository: https://github.com/dsnbw/dsnvps
# Supports:
#   - Debian / Ubuntu (18.04–26.04+, Debian 10–13+, Mint, Pop!_OS, Armbian, Kali, Raspbian)
#   - RHEL / AlmaLinux / Rocky / Oracle / CentOS 7–10 / Fedora / Amazon Linux 2 & 2023
#   - openSUSE Leap & Tumbleweed / SLES
#   - Arch Linux / Manjaro / EndeavourOS
#   - Alpine Linux (OpenRC)
# Architectures: x86_64 (amd64), aarch64 (arm64), armv7l
# Init Systems: systemd, OpenRC, SysVinit
# ==============================================================================
set -Euo pipefail

REPO_RAW_BASE="https://raw.githubusercontent.com/dsnbw/dsnvps/main"
REPO_TAR_URL="https://github.com/dsnbw/dsnvps/archive/refs/heads/main.tar.gz"
REPO_GIT_URL="https://github.com/dsnbw/dsnvps.git"
LOG_FILE="/var/log/dsnvps-install.log"
WORK_DIR="/tmp/dsnvps-work.$$"

AUTO_MODE=0
UPGRADE_ONLY=0
NO_BLOAT_REMOVE=0
NO_SECURITY_HARDENING=0
NO_WATCHDOG=0
FORCE_INSTALL=0
PHP_VER="8.4"
ADMIN_PORT=""
MAINSITE="dsnvps.demo"
LANG_CODE="VN"
MARIADB_PASS=""
PKG_MGR=""

C_RESET=$'\033[0m'
C_RED=$'\033[1;31m'
C_GREEN=$'\033[1;32m'
C_YELLOW=$'\033[1;33m'
C_CYAN=$'\033[1;36m'

log_msg()  { echo -e "${C_CYAN}[INFO]${C_RESET} $*"; echo "[$(date '+%F %T')] [INFO] $*" >> "$LOG_FILE" 2>/dev/null || true; }
log_ok()   { echo -e "${C_GREEN}[OK]${C_RESET} $*"; echo "[$(date '+%F %T')] [OK] $*" >> "$LOG_FILE" 2>/dev/null || true; }
log_warn() { echo -e "${C_YELLOW}[WARN]${C_RESET} $*"; echo "[$(date '+%F %T')] [WARN] $*" >> "$LOG_FILE" 2>/dev/null || true; }
log_err()  { echo -e "${C_RED}[ERR]${C_RESET} $*" >&2; echo "[$(date '+%F %T')] [ERR] $*" >> "$LOG_FILE" 2>/dev/null || true; }

cleanup() {
    rm -rf "$WORK_DIR" 2>/dev/null || true
}
trap cleanup EXIT

on_error() {
    local code=$? line=$1 cmd="$2"
    log_err "Phat sinh loi tai dong ${line} (exit=${code}): ${cmd}"
    log_warn "Xem chi tiet log tai: ${LOG_FILE} — hoac chay 'dsnvps heal' sau khi cai dat."
}
trap 'on_error ${LINENO} "${BASH_COMMAND}"' ERR

show_help() {
    cat <<'HELP'
DSNVPS v8.0.0 - Universal Cross-OS Self-Healing Installer & Auto-Security Suite

Usage:
  curl -sSL https://raw.githubusercontent.com/dsnbw/dsnvps/main/install.sh | sudo bash
  bash install.sh [OPTIONS]

Options:
  -y, --auto               Unattended zero-touch install with optimal defaults
  --upgrade                Upgrade DSNVPS scripts + run self-heal, security & optimizations
  --optimize-only          Alias for --upgrade (preserves websites, DBs, configs)
  --php <ver>              PHP version to install: 8.4 (default), 8.3, 8.2, 8.1, 8.0, 7.4
  --port <port>            Admin/phpMyAdmin port (default: random 20000-59999)
  --domain <domain>        Default panel/demo domain (default: dsnvps.demo)
  --lang <vi|en>           Interface language: vi (default) or en
  --no-bloat-remove        Do not purge snapd/fwupd/multipathd/etc.
  --no-security-hardening  Skip automated SSH PQC / Fail2ban / Firewall hardening
  --no-watchdog            Do not install the 2-minute self-healing background watchdog
  --force                  Bypass competing control panel check
  -h, --help               Show this help message
HELP
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -y|--auto) AUTO_MODE=1 ;;
        --upgrade|--optimize-only) UPGRADE_ONLY=1 ;;
        --php) PHP_VER="${2:-8.4}"; shift ;;
        --port) ADMIN_PORT="${2:-}"; shift ;;
        --domain) MAINSITE="${2:-dsnvps.demo}"; shift ;;
        --lang)
            case "${2,,}" in
                en|english) LANG_CODE="EN" ;;
                *) LANG_CODE="VN" ;;
            esac
            shift
            ;;
        --no-bloat-remove) NO_BLOAT_REMOVE=1 ;;
        --no-security-hardening) NO_SECURITY_HARDENING=1 ;;
        --no-watchdog) NO_WATCHDOG=1 ;;
        --force) FORCE_INSTALL=1 ;;
        -h|--help) show_help; exit 0 ;;
        *) log_warn "Tham so khong hop le: $1" ;;
    esac
    shift
done

[[ ! -t 0 ]] && AUTO_MODE=1

if [[ "$(id -u)" != "0" ]]; then
    log_err "Vui long chay trinh cai dat voi quyen root (sudo bash)!"
    exit 1
fi

mkdir -p "$(dirname "$LOG_FILE")" "$WORK_DIR"
: > "$LOG_FILE"

export LANG=C.UTF-8 2>/dev/null || true
export LC_ALL=C.UTF-8 2>/dev/null || true

retry_cmd() {
    local max="${1:-3}"; shift
    local n=1 delay=3
    while true; do
        if "$@"; then
            return 0
        fi
        if ((n >= max)); then
            return 1
        fi
        log_warn "Lenh that bai (lan $n/$max), tu dong thu lai sau ${delay}s: $*"
        sleep "$delay"
        ((n++))
        ((delay *= 2))
    done
}

# ==============================================================================
# 1. UNIVERSAL OS, ARCHITECTURE & INIT SYSTEM DETECTION
# ==============================================================================
detect_os() {
    OS_ID="unknown"; OS_VER=""; OS_CODENAME=""; OS_LIKE=""; OS_FAMILY=""
    if [[ -r /etc/os-release ]]; then
        while IFS='=' read -r k v; do
            v="${v#\"}"; v="${v%\"}"
            case "$k" in
                ID) OS_ID="${v,,}" ;;
                VERSION_ID) OS_VER="$v" ;;
                VERSION_CODENAME) OS_CODENAME="${v,,}" ;;
                ID_LIKE) OS_LIKE="${v,,}" ;;
            esac
        done < /etc/os-release
    elif [[ -f /etc/alpine-release ]]; then
        OS_ID="alpine"; OS_VER="$(cat /etc/alpine-release)"
    fi
    OS_MAJOR="${OS_VER%%.*}"
    ARCH="$(uname -m)"

    case "$OS_ID" in
        ubuntu|debian|linuxmint|pop|kali|raspbian|armbian|devuan|elementary|zorin|mx)
            OS_FAMILY="debian" ;;
        almalinux|rocky|rhel|ol|oracle|centos|fedora|amzn|eurolinux|cloudlinux|scientific|vzlinux)
            OS_FAMILY="rhel" ;;
        opensuse*|sles|sled|suse)
            OS_FAMILY="suse" ;;
        arch|manjaro|endeavouros|garuda|artix|cachyos)
            OS_FAMILY="arch" ;;
        alpine)
            OS_FAMILY="alpine" ;;
        *)
            if [[ "$OS_LIKE" == *"debian"* || "$OS_LIKE" == *"ubuntu"* ]] || command -v apt-get >/dev/null 2>&1; then
                OS_FAMILY="debian"
            elif [[ "$OS_LIKE" == *"rhel"* || "$OS_LIKE" == *"fedora"* || "$OS_LIKE" == *"centos"* ]] || command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
                OS_FAMILY="rhel"
            elif [[ "$OS_LIKE" == *"suse"* ]] || command -v zypper >/dev/null 2>&1; then
                OS_FAMILY="suse"
            elif [[ "$OS_LIKE" == *"arch"* ]] || command -v pacman >/dev/null 2>&1; then
                OS_FAMILY="arch"
            elif command -v apk >/dev/null 2>&1; then
                OS_FAMILY="alpine"
            else
                log_err "Khong nhan dien duoc trinh quan ly goi tren: ${OS_ID} (${OS_VER})."
                exit 1
            fi
            ;;
    esac

    if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1; then
        INIT_SYS="systemd"
    elif command -v rc-service >/dev/null 2>&1; then
        INIT_SYS="openrc"
    elif command -v service >/dev/null 2>&1; then
        INIT_SYS="sysv"
    else
        INIT_SYS="direct"
    fi

    log_ok "He dieu hanh: ${OS_ID} ${OS_VER} | Family: ${OS_FAMILY} | Arch: ${ARCH} | Init: ${INIT_SYS}"
}

check_competing_panels() {
    ((UPGRADE_ONLY == 1 || FORCE_INSTALL == 1)) && return 0
    [[ -f /root/dsnvps.conf ]] && return 0

    local detected=""
    local p
    local -A panels=(
        ["/var/cpanel/cpanel.config"]="cPanel/WHM"
        ["/etc/psa/.psa.shadow"]="Plesk"
        ["/usr/local/directadmin"]="DirectAdmin"
        ["/etc/wptt/.wptt.conf"]="WPTangToc OLS"
        ["/root/vpssim.conf"]="VPSSIM"
        ["/etc/larvps/.larvps.conf"]="LarVPS"
        ["/etc/hocvps/scripts.conf"]="HocVPS"
        ["/www/server/panel"]="aaPanel/BT-Panel"
        ["/usr/local/lscp"]="CyberPanel"
        ["/etc/cyberpanel"]="CyberPanel"
        ["/usr/local/hestia"]="HestiaCP"
        ["/usr/local/vesta"]="VestaCP"
        ["/opt/cloudpanel"]="CloudPanel"
        ["/usr/local/cwpsrv"]="CWP"
        ["/opt/1panel"]="1Panel"
    )
    for p in "${!panels[@]}"; do
        [[ -e "$p" ]] && detected="${detected} ${panels[$p]}"
    done
    if [[ -n "$detected" ]]; then
        log_err "Phat hien VPS dang cai san control panel:${detected}"
        log_warn "DSNVPS khuyen nghi cai tren Fresh OS. Neu van muon tiep tuc, them co: --force"
        exit 1
    fi
}

# ==============================================================================
# 2. SELF-HEALING PREFLIGHT ENGINE (DNS, IPv4, Clock, EOL Repos, Locks, Swap, Ports)
# ==============================================================================
heal_network_dns_clock() {
    # Prefer IPv4 over broken IPv6 to prevent apt/dnf/curl stalls
    if [[ ! -f /etc/gai.conf ]]; then
        cat > /etc/gai.conf <<'GAI'
label      ::ffff:0:0/96   4
precedence ::ffff:0:0/96   100
precedence ::/0            40
GAI
    fi

    if ! getent hosts github.com >/dev/null 2>&1; then
        log_warn "DNS loi hoac khong phan giai duoc github.com -> tu dong bo sung 1.1.1.1 & 8.8.8.8..."
        cp -a /etc/resolv.conf /etc/resolv.conf.dsnvps.bak 2>/dev/null || true
        {
            echo "nameserver 1.1.1.1"
            echo "nameserver 8.8.8.8"
            cat /etc/resolv.conf.dsnvps.bak 2>/dev/null || true
        } | awk '!seen[$0]++' > /etc/resolv.conf.tmp && mv -f /etc/resolv.conf.tmp /etc/resolv.conf
    fi

    # Fix severe clock skew that breaks SSL/TLS verification
    local yr
    yr="$(date +%Y 2>/dev/null || echo 2026)"
    if ((yr < 2024)); then
        log_warn "Dong ho he thong bi lech ($yr) -> tu dong dong bo thoi gian qua HTTPS..."
        local http_date=""
        http_date="$(curl -sIk --max-time 5 https://1.1.1.1 2>/dev/null | awk -F': ' '/^[Dd]ate:/ {print $2; exit}' | tr -d '\r' || true)"
        [[ -n "$http_date" ]] && date -s "$http_date" >/dev/null 2>&1 || true
    fi
}

heal_pkg_manager() {
    case "$OS_FAMILY" in
        debian)
            export DEBIAN_FRONTEND=noninteractive
            if command -v fuser >/dev/null 2>&1; then
                local w=0
                while ((w < 30)) && (fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || fuser /var/lib/apt/lists/lock >/dev/null 2>&1); do
                    log_warn "Cho tien trinh apt/dpkg khac ket thuc (${w}s/30s)..."
                    sleep 2; ((w += 2))
                done
            fi
            if ! pgrep -x "apt|apt-get|dpkg" >/dev/null 2>&1; then
                rm -f /var/lib/apt/lists/lock /var/cache/apt/archives/lock /var/lib/dpkg/lock* 2>/dev/null || true
            fi
            dpkg --configure -a >/dev/null 2>&1 || true
            apt-get install -f -y -qq >/dev/null 2>&1 || true

            # Auto-heal Ubuntu/Debian EOL mirrors if apt-get update fails with 404
            local u_out=""
            if ! u_out="$(apt-get update 2>&1)"; then
                if echo "$u_out" | grep -qiE "404  Not Found|does not have a Release file"; then
                    if [[ "$OS_ID" == "ubuntu" ]]; then
                        log_warn "Ubuntu ${OS_VER} (${OS_CODENAME}) EOL -> tu dong chuyen sang old-releases.ubuntu.com..."
                        sed -i -E 's|https?://([a-z0-9.-]+\.)?(archive|security)\.ubuntu\.com/ubuntu|http://old-releases.ubuntu.com/ubuntu|g' /etc/apt/sources.list 2>/dev/null || true
                    elif [[ "$OS_ID" == "debian" ]]; then
                        log_warn "Debian ${OS_VER} (${OS_CODENAME}) EOL -> tu dong chuyen sang archive.debian.org..."
                        sed -i -E 's|https?://(deb|security)\.debian\.org/debian(-security)?|http://archive.debian.org/debian\2|g' /etc/apt/sources.list 2>/dev/null || true
                        sed -i '/-updates/d' /etc/apt/sources.list 2>/dev/null || true
                        echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99-dsnvps-no-valid-until
                    fi
                fi
                rm -rf /var/lib/apt/lists/*
                retry_cmd 3 apt-get update -qq || true
            fi
            retry_cmd 3 apt-get install -y -qq curl wget ca-certificates gnupg lsb-release tar unzip zip socat bc jq openssl git psmisc iproute2 cron sudo >/dev/null 2>&1 || true
            ;;

        rhel)
            PKG_MGR="dnf"; command -v dnf >/dev/null 2>&1 || PKG_MGR="yum"
            if ! pgrep -x "dnf|yum|rpm" >/dev/null 2>&1; then
                rm -f /var/run/dnf.pid /var/run/yum.pid 2>/dev/null || true
            fi
            # AlmaLinux 8 GPG key fix
            if [[ "$OS_ID" == "almalinux" && "$OS_MAJOR" == "8" ]]; then
                rpm --import https://repo.almalinux.org/almalinux/RPM-GPG-KEY-AlmaLinux >/dev/null 2>&1 || true
            fi
            # CentOS 7/8 EOL Vault auto-fix
            if [[ "$OS_ID" == "centos" && ( "$OS_MAJOR" == "7" || "$OS_VER" == "8" ) ]]; then
                if ! "$PKG_MGR" repolist >/dev/null 2>&1; then
                    log_warn "CentOS ${OS_VER} EOL -> tu dong chuyen mirror sang vault.centos.org..."
                    sed -i 's/^mirrorlist=/#mirrorlist=/g' /etc/yum.repos.d/CentOS-*.repo 2>/dev/null || true
                    sed -i 's|^#baseurl=http://mirror.centos.org|baseurl=https://vault.centos.org|g' /etc/yum.repos.d/CentOS-*.repo 2>/dev/null || true
                    sed -i 's|http://mirror.centos.org|https://vault.centos.org|g' /etc/yum.repos.d/CentOS-*.repo 2>/dev/null || true
                fi
            fi
            "$PKG_MGR" clean metadata -q >/dev/null 2>&1 || true
            retry_cmd 3 "$PKG_MGR" install -y -q curl wget ca-certificates tar unzip zip socat bc jq openssl git psmisc iproute cronie sudo >/dev/null 2>&1 || true
            [[ "$OS_ID" != "fedora" && "$OS_ID" != "amzn" ]] && "$PKG_MGR" install -y -q epel-release >/dev/null 2>&1 || true
            if command -v dnf >/dev/null 2>&1; then
                dnf config-manager --set-enabled crb >/dev/null 2>&1 || \
                dnf config-manager --set-enabled powertools >/dev/null 2>&1 || \
                dnf config-manager --set-enabled ol9_codeready_builder >/dev/null 2>&1 || \
                dnf config-manager --set-enabled ol8_codeready_builder >/dev/null 2>&1 || true
            fi
            ;;

        suse)
            zypper --non-interactive refresh >/dev/null 2>&1 || true
            retry_cmd 3 zypper --non-interactive install -y curl wget ca-certificates tar unzip zip socat bc jq openssl git psmisc iproute2 cron sudo >/dev/null 2>&1 || true
            ;;

        arch)
            if ! pgrep -x pacman >/dev/null 2>&1; then
                rm -f /var/lib/pacman/db.lck 2>/dev/null || true
            fi
            retry_cmd 3 pacman -Sy --noconfirm --needed curl wget ca-certificates tar unzip zip socat bc jq openssl git psmisc iproute2 cronie sudo >/dev/null 2>&1 || true
            ;;

        alpine)
            retry_cmd 3 apk update >/dev/null 2>&1 || true
            retry_cmd 3 apk add --no-cache bash coreutils grep sed gawk curl wget ca-certificates tar unzip zip socat bc jq openssl git iproute2 sudo shadow >/dev/null 2>&1 || true
            ;;
    esac
    log_ok "Trinh quan ly goi & thu vien nen (${OS_FAMILY}) da san sang."
}

heal_low_ram_swap() {
    local ram_mb swap_mb
    ram_mb="$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo 2>/dev/null || echo 1024)"
    swap_mb="$(free -m | awk '/^Swap:/ {print $2}' 2>/dev/null || echo 0)"
    if ((ram_mb < 1024 && swap_mb < 512)); then
        log_warn "RAM thap (${ram_mb}MB) va chua co Swap -> tu dong tao 1GB swapfile tranh OOM..."
        if fallocate -l 1G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none 2>/dev/null; then
            chmod 600 /swapfile && mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile >/dev/null 2>&1 || true
            grep -q '/swapfile' /etc/fstab 2>/dev/null || echo "/swapfile none swap sw,pri=-2 0 0" >> /etc/fstab
        fi
    fi
}

heal_port_conflicts() {
    ((UPGRADE_ONLY == 1)) && return 0
    local svc
    for svc in apache2 httpd lsws lshttpd caddy lighttpd; do
        if [[ "$INIT_SYS" == "systemd" ]]; then
            if systemctl is-active --quiet "$svc" 2>/dev/null || systemctl is-enabled --quiet "$svc" 2>/dev/null; then
                log_warn "Phat hien webserver xung dot (${svc}) -> dung va nhuong cong 80/443 cho Nginx..."
                systemctl stop "$svc" >/dev/null 2>&1 || true
                systemctl disable "$svc" >/dev/null 2>&1 || true
                systemctl mask "$svc" >/dev/null 2>&1 || true
            fi
        elif [[ "$INIT_SYS" == "openrc" ]]; then
            rc-service "$svc" stop >/dev/null 2>&1 || true
            rc-update del "$svc" default >/dev/null 2>&1 || true
        fi
    done

    # Set SELinux Permissive on RHEL/Fedora/SUSE to avoid silent Nginx/PHP/FTP denials
    if command -v setenforce >/dev/null 2>&1; then
        setenforce 0 2>/dev/null || true
        [[ -f /etc/selinux/config ]] && sed -i 's/^SELINUX=enforcing/SELINUX=permissive/' /etc/selinux/config
    fi
}

# ==============================================================================
# 3. DOWNLOAD & STAGE DSNVPS v8.0.0 PACKAGE
# ==============================================================================
stage_dsnvps_files() {
    local script_dir=""
    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    fi

    local src_root=""
    if [[ -n "$script_dir" && -d "${script_dir}/etc-dsnvps/menu" ]]; then
        src_root="$script_dir"
        log_ok "Su dung ma nguon DSNVPS tai cho: ${src_root}"
    else
        log_msg "Dang tai goi cai dat DSNVPS v8.0.0 moi nhat tu GitHub..."
        mkdir -p "${WORK_DIR}/src"
        if retry_cmd 3 curl -fsSL "$REPO_TAR_URL" -o "${WORK_DIR}/dsnvps.tar.gz"; then
            tar -xzf "${WORK_DIR}/dsnvps.tar.gz" -C "${WORK_DIR}/src" --strip-components=1
            src_root="${WORK_DIR}/src"
        elif command -v git >/dev/null 2>&1 && retry_cmd 2 git clone --depth 1 "$REPO_GIT_URL" "${WORK_DIR}/src"; then
            src_root="${WORK_DIR}/src"
        else
            log_err "Khong the tai ma nguon DSNVPS tu GitHub!"
            exit 1
        fi
    fi

    mkdir -p /etc/dsnvps/.tmp /etc/dsnvps/Backup.Vhost.SSL /etc/dsnvps/ddns-cloudflare /etc/dsnvps/domainquanly /etc/dsnvps/ssl
    if [[ -d /etc/dsnvps/menu ]]; then
        cp -a /etc/dsnvps/menu "/etc/dsnvps/menu.bak.$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
    fi
    cp -a "${src_root}/etc-dsnvps/menu" /etc/dsnvps/
    [[ -f "${src_root}/etc-dsnvps/public_suffix_list.dat" ]] && cp -af "${src_root}/etc-dsnvps/public_suffix_list.dat" /etc/dsnvps/
    cp -af "${src_root}/bin/dsnvps" /usr/bin/dsnvps
    ln -sfn /usr/bin/dsnvps /usr/bin/d 2>/dev/null || true

    chmod +x /usr/bin/dsnvps /etc/dsnvps/menu/inc/mainmenu/dsnvps
    find /etc/dsnvps/menu -type f \( ! -name "*.zip" ! -name "*.png" ! -name "*.dat" ! -name "*.jpg" ! -name "*.json" ! -name "*.conf" ! -name "*.html" ! -name "*.txt" \) -exec chmod +x {} + 2>/dev/null || true

    printf 'DSNVPS-FREE-FOR-ALL-UNLOCKED-202\n' > /usr/bin/gxred
    chmod 644 /usr/bin/gxred
    touch -a -m -t 201802180130.09 /usr/bin/gxred 2>/dev/null || true

    echo "$LANG_CODE" > /etc/dsnvps/menu/dsnvps-check-language
    # Load unified cross-OS helper library right away!
    # shellcheck source=/dev/null
    . /etc/dsnvps/menu/inc/dsnvps-common.sh
    log_ok "Da cai dat bo ma nguon DSNVPS v$(cat /etc/dsnvps/menu/inc/dsnvps.version 2>/dev/null || echo 8.0.0)."
}

# ==============================================================================
# 4. UNIVERSAL CROSS-OS LEMP STACK INSTALLATION
# ==============================================================================
setup_nginx_user() {
    if ! id -u nginx >/dev/null 2>&1; then
        groupadd -r nginx 2>/dev/null || addgroup -S nginx 2>/dev/null || true
        useradd -r -g nginx -s /sbin/nologin -d /var/cache/nginx -M nginx 2>/dev/null || \
        adduser -S -D -H -s /sbin/nologin -G nginx nginx 2>/dev/null || true
    fi
}

install_nginx_cross_os() {
    log_msg "Dang cai dat Nginx..."
    setup_nginx_user
    case "$OS_FAMILY" in
        debian)
            retry_cmd 3 apt-get install -y -qq nginx
            apt-get install -y -qq libnginx-mod-http-brotli-filter libnginx-mod-http-brotli-static libnginx-mod-http-headers-more-filter libnginx-mod-http-geoip2 2>/dev/null || true
            ;;
        rhel)
            retry_cmd 3 "$PKG_MGR" install -y -q nginx
            ;;
        suse)
            retry_cmd 3 zypper --non-interactive install -y nginx
            ;;
        arch)
            retry_cmd 3 pacman -Sy --noconfirm --needed nginx
            ;;
        alpine)
            retry_cmd 3 apk add --no-cache nginx nginx-mod-http-brotli 2>/dev/null || retry_cmd 3 apk add --no-cache nginx
            ;;
    esac

    mkdir -p /etc/nginx/conf /etc/nginx/conf.d /etc/nginx/auth-acme /etc/nginx/paidssl /etc/nginx/pwprotect /etc/nginx/geoip2 /var/cache/nginx-fastcgi /var/log/nginx
    chown -R nginx:nginx /var/cache/nginx-fastcgi /var/log/nginx 2>/dev/null || true

    local f bn
    for f in /etc/dsnvps/menu/inc/conf/*.conf; do
        [[ -f "$f" ]] || continue
        bn="$(basename "$f")"
        [[ ! -f "/etc/nginx/conf/${bn}" ]] && cp -a "$f" "/etc/nginx/conf/${bn}"
    done
    # Ensure upgraded 8G WAF & Security Headers are always copied
    for bn in 8g-waf.conf security-headers.conf block-ai-bots.conf; do
        [[ -f "/etc/dsnvps/menu/inc/conf/${bn}" ]] && cp -af "/etc/dsnvps/menu/inc/conf/${bn}" "/etc/nginx/conf/${bn}"
    done
    [[ -f /etc/nginx/conf/8g-waf.conf ]] && cp -af /etc/nginx/conf/8g-waf.conf /etc/nginx/conf/7g-waf.conf

    if ! grep -q "/etc/nginx/conf/ddos1.conf" /etc/nginx/nginx.conf 2>/dev/null; then
        cp -a /etc/nginx/nginx.conf /etc/nginx/nginx.conf.orig 2>/dev/null || true
        local mod_inc=""
        [[ -d /etc/nginx/modules-enabled ]] && mod_inc="include /etc/nginx/modules-enabled/*.conf;"
        [[ -d /usr/share/nginx/modules && -z "$mod_inc" ]] && mod_inc="include /usr/share/nginx/modules/*.conf;"
        [[ -d /etc/nginx/modules && -z "$mod_inc" ]] && mod_inc="include /etc/nginx/modules/*.conf;"
        local mime_path="/etc/nginx/mime.types"
        [[ ! -f "$mime_path" && -f /usr/local/etc/nginx/mime.types ]] && mime_path="/usr/local/etc/nginx/mime.types"
        cat > /etc/nginx/nginx.conf <<NGX
${mod_inc}
user nginx;
worker_processes auto;
worker_rlimit_nofile 65535;
pcre_jit on;

error_log /var/log/nginx/error.log crit;
pid /run/nginx.pid;

events {
    worker_connections 4096;
    use epoll;
    multi_accept on;
}

http {
    include ${mime_path};
    default_type application/octet-stream;
    include /etc/nginx/conf/ddos1.conf;

    access_log off;
    sendfile on;
    sendfile_max_chunk 512k;
    tcp_nopush on;
    tcp_nodelay on;
    server_tokens off;
    server_name_in_redirect off;
    ignore_invalid_headers on;
    reset_timedout_connection on;

    open_file_cache max=200000 inactive=60s;
    open_file_cache_valid 30s;
    open_file_cache_min_uses 2;
    open_file_cache_errors off;

    client_max_body_size 1024m;
    client_body_buffer_size 256k;
    client_header_buffer_size 64k;
    large_client_header_buffers 4 256k;
    keepalive_timeout 25;
    keepalive_requests 2000;

    gzip on;
    gzip_static on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 5;
    gzip_min_length 256;
    gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript image/svg+xml;

    include /etc/nginx/conf/real-ip-cloudflare.conf;
    include /etc/nginx/conf/websocket.conf;
    include /etc/nginx/conf.d/*.conf;
}
NGX
        rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf /etc/nginx/http.d/default.conf 2>/dev/null || true
    fi

    printf 'upstream php-fpm {\n    server 127.0.0.1:9000;\n}\n' > /etc/nginx/conf.d/php-fpm.conf
    dsnvps_svc enable nginx || true
    log_ok "Nginx v$(dsnvps_nginx_ver) da san sang."
}

install_php_cross_os() {
    log_msg "Dang cai dat PHP ${PHP_VER}-FPM & extensions..."
    case "$OS_FAMILY" in
        debian)
            if [[ "$OS_ID" == "ubuntu" ]]; then
                if [[ ! -f /etc/apt/sources.list.d/ondrej-php.list && -n "$OS_CODENAME" ]]; then
                    mkdir -p /etc/apt/keyrings
                    curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x4F4EA0AAE5267A6C" | gpg --dearmor -o /etc/apt/keyrings/ondrej-php.gpg 2>/dev/null || true
                    if [[ -s /etc/apt/keyrings/ondrej-php.gpg ]]; then
                        echo "deb [signed-by=/etc/apt/keyrings/ondrej-php.gpg] https://ppa.launchpadcontent.net/ondrej/php/ubuntu ${OS_CODENAME} main" > /etc/apt/sources.list.d/ondrej-php.list
                        apt-get update -qq || rm -f /etc/apt/sources.list.d/ondrej-php.list
                    fi
                fi
            elif [[ "$OS_ID" == "debian" ]]; then
                if [[ ! -f /etc/apt/sources.list.d/sury-php.list && -n "$OS_CODENAME" ]]; then
                    mkdir -p /etc/apt/keyrings
                    curl -fsSL https://packages.sury.org/php/apt.gpg -o /etc/apt/keyrings/sury-php.gpg 2>/dev/null || true
                    if [[ -s /etc/apt/keyrings/sury-php.gpg ]]; then
                        echo "deb [signed-by=/etc/apt/keyrings/sury-php.gpg] https://packages.sury.org/php/ ${OS_CODENAME} main" > /etc/apt/sources.list.d/sury-php.list
                        apt-get update -qq || rm -f /etc/apt/sources.list.d/sury-php.list
                    fi
                fi
            fi

            if ! apt-cache show "php${PHP_VER}-fpm" >/dev/null 2>&1; then
                log_warn "Khong tim thay php${PHP_VER}-fpm -> tu dong cai PHP mac dinh cua he thong."
                retry_cmd 3 apt-get install -y -qq php-fpm php-cli php-common php-mysql php-curl php-gd php-mbstring php-xml php-zip php-bcmath php-intl php-soap php-opcache php-sqlite3
                apt-get install -y -qq php-imagick 2>/dev/null || true
                PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
            else
                retry_cmd 3 apt-get install -y -qq \
                    "php${PHP_VER}-fpm" "php${PHP_VER}-cli" "php${PHP_VER}-common" \
                    "php${PHP_VER}-mysql" "php${PHP_VER}-curl" "php${PHP_VER}-gd" \
                    "php${PHP_VER}-mbstring" "php${PHP_VER}-xml" "php${PHP_VER}-zip" \
                    "php${PHP_VER}-bcmath" "php${PHP_VER}-intl" "php${PHP_VER}-soap" \
                    "php${PHP_VER}-opcache" "php${PHP_VER}-sqlite3" "php${PHP_VER}-readline"
                apt-get install -y -qq "php${PHP_VER}-imagick" 2>/dev/null || true
            fi

            update-alternatives --set php "/usr/bin/php${PHP_VER}" >/dev/null 2>&1 || true
            ln -sfn "/etc/php/${PHP_VER}/fpm/php.ini" /etc/php.ini
            ln -sfn "/etc/php/${PHP_VER}/fpm/php.ini" "/etc/php/${PHP_VER}/cli/php.ini" 2>/dev/null || true
            ln -sfn "/etc/php/${PHP_VER}/fpm/conf.d" /etc/php.d
            ln -sfn "/etc/php/${PHP_VER}/fpm/php-fpm.conf" /etc/php-fpm.conf
            ln -sfn "/etc/php/${PHP_VER}/fpm/pool.d" /etc/php-fpm.d
            if [[ -f "/usr/lib/systemd/system/php${PHP_VER}-fpm.service" && "$INIT_SYS" == "systemd" ]]; then
                ln -sfn "/usr/lib/systemd/system/php${PHP_VER}-fpm.service" /etc/systemd/system/php-fpm.service
                systemctl daemon-reload
            fi
            rm -f /etc/php.d/10-opcache.ini 2>/dev/null || true
            ;;

        rhel)
            if [[ "$OS_ID" != "fedora" && "$OS_ID" != "amzn" ]]; then
                local remi_rpm="https://rpms.remirepo.net/enterprise/remi-release-${OS_MAJOR}.rpm"
                "$PKG_MGR" install -y -q "$remi_rpm" >/dev/null 2>&1 || true
                if command -v dnf >/dev/null 2>&1 && dnf module list php 2>/dev/null | grep -q "remi-${PHP_VER}"; then
                    dnf -y -q module reset php >/dev/null 2>&1 || true
                    dnf -y -q module enable "php:remi-${PHP_VER}" >/dev/null 2>&1 || true
                fi
            fi
            retry_cmd 3 "$PKG_MGR" install -y -q php php-fpm php-cli php-common php-mysqlnd php-gd php-mbstring php-xml php-zip php-bcmath php-intl php-soap php-opcache php-pdo
            "$PKG_MGR" install -y -q php-pecl-imagick 2>/dev/null || true
            PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
            ;;

        suse)
            retry_cmd 3 zypper --non-interactive install -y php8 php8-fpm php8-cli php8-mysql php8-curl php8-gd php8-mbstring php8-xmlreader php8-xmlwriter php8-zip php8-bcmath php8-intl php8-opcache php8-openssl 2>/dev/null || \
            retry_cmd 3 zypper --non-interactive install -y php php-fpm php-mysql php-curl php-gd php-mbstring php-zip php-opcache
            [[ -f /etc/php8/fpm/php-fpm.conf.default && ! -f /etc/php8/fpm/php-fpm.conf ]] && cp /etc/php8/fpm/php-fpm.conf.default /etc/php8/fpm/php-fpm.conf
            [[ -f /etc/php8/fpm/php-fpm.d/www.conf.default && ! -f /etc/php8/fpm/php-fpm.d/www.conf ]] && cp /etc/php8/fpm/php-fpm.d/www.conf.default /etc/php8/fpm/php-fpm.d/www.conf
            [[ -d /etc/php8/fpm/php-fpm.d ]] && ln -sfn /etc/php8/fpm/php-fpm.d /etc/php-fpm.d
            [[ -f /etc/php8/fpm/php.ini ]] && ln -sfn /etc/php8/fpm/php.ini /etc/php.ini
            [[ -d /etc/php8/conf.d ]] && ln -sfn /etc/php8/conf.d /etc/php.d
            PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
            ;;

        arch)
            retry_cmd 3 pacman -Sy --noconfirm --needed php php-fpm php-gd php-intl php-sqlite
            ln -sfn /etc/php/php.ini /etc/php.ini
            ln -sfn /etc/php/conf.d /etc/php.d
            ln -sfn /etc/php/php-fpm.d /etc/php-fpm.d
            PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
            ;;

        alpine)
            local ap="php83"
            apk search -q php84-fpm 2>/dev/null | grep -q php84-fpm && ap="php84"
            retry_cmd 3 apk add --no-cache "$ap" "${ap}-fpm" "${ap}-mysqli" "${ap}-pdo_mysql" "${ap}-curl" "${ap}-gd" "${ap}-mbstring" "${ap}-xml" "${ap}-zip" "${ap}-bcmath" "${ap}-intl" "${ap}-opcache" "${ap}-session" "${ap}-openssl" "${ap}-ctype" "${ap}-dom" "${ap}-fileinfo" "${ap}-tokenizer"
            ln -sfn "/usr/bin/${ap}" /usr/bin/php 2>/dev/null || true
            ln -sfn "/etc/${ap}/php.ini" /etc/php.ini
            ln -sfn "/etc/${ap}/conf.d" /etc/php.d
            ln -sfn "/etc/${ap}/php-fpm.d" /etc/php-fpm.d
            PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
            ;;
    esac

    mkdir -p /var/lib/php/session /var/log/php-fpm /var/run/php-fpm
    chown -R nginx:nginx /var/lib/php/session /var/log/php-fpm /var/run/php-fpm 2>/dev/null || true

    local www_conf
    www_conf="$(dsnvps_php_fpm_pool)"
    if [[ -f "$www_conf" ]]; then
        sed -i 's/^user = .*/user = nginx/; s/^group = .*/group = nginx/' "$www_conf"
        sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' "$www_conf"
        grep -q '^listen.allowed_clients' "$www_conf" || echo "listen.allowed_clients = 127.0.0.1" >> "$www_conf"
    fi
    dsnvps_svc enable php || true
    log_ok "PHP ${PHP_VER}-FPM da san sang."
}

install_mariadb_cross_os() {
    log_msg "Dang cai dat MariaDB Server..."
    case "$OS_FAMILY" in
        debian) retry_cmd 3 apt-get install -y -qq mariadb-server mariadb-client ;;
        rhel)   retry_cmd 3 "$PKG_MGR" install -y -q mariadb-server mariadb ;;
        suse)   retry_cmd 3 zypper --non-interactive install -y mariadb mariadb-client ;;
        arch)
            retry_cmd 3 pacman -Sy --noconfirm --needed mariadb
            [[ ! -d /var/lib/mysql/mysql ]] && mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql >/dev/null 2>&1 || true
            ;;
        alpine)
            retry_cmd 3 apk add --no-cache mariadb mariadb-client
            [[ ! -d /var/lib/mysql/mysql ]] && /etc/init.d/mariadb setup >/dev/null 2>&1 || true
            ;;
    esac

    dsnvps_svc enable-now mariadb || dsnvps_svc start mariadb || true

    local db_pass
    if [[ -f /root/dsnvps.conf ]] && grep -q '^mariadbpass=' /root/dsnvps.conf; then
        db_pass="$(grep '^mariadbpass=' /root/dsnvps.conf | head -n1 | cut -d'"' -f2)"
    else
        db_pass="$(openssl rand -hex 16)"
    fi

    mariadb -u root -e "ALTER USER 'root'@'localhost' IDENTIFIED VIA mysql_native_password USING PASSWORD('${db_pass}'); FLUSH PRIVILEGES;" 2>/dev/null || \
    mysql -u root -e "SET PASSWORD FOR 'root'@'localhost' = PASSWORD('${db_pass}'); FLUSH PRIVILEGES;" 2>/dev/null || true

    cat > /root/.my.cnf <<MYCNF
[client]
user=root
password=${db_pass}
MYCNF
    chmod 600 /root/.my.cnf

    if [[ -d /etc/mysql/mariadb.conf.d ]]; then
        echo "!include /etc/my.cnf" > /etc/mysql/mariadb.conf.d/99-dsnvps.cnf
    elif [[ -d /etc/my.cnf.d ]]; then
        echo "!include /etc/my.cnf" > /etc/my.cnf.d/99-dsnvps.cnf
    fi

    MARIADB_PASS="$db_pass"
    log_ok "MariaDB Server da san sang."
}

install_tools_cross_os() {
    log_msg "Dang cai dat cong cu bo tro (WP-CLI, Composer, acme.sh, Fail2ban, YARA, jemalloc, vnStat)..."
    case "$OS_FAMILY" in
        debian) apt-get install -y -qq libjemalloc2 yara zram-tools pure-ftpd vnstat htop nftables fail2ban apache2-utils 2>/dev/null || true ;;
        rhel)   "$PKG_MGR" install -y -q jemalloc yara pure-ftpd vnstat htop nftables fail2ban httpd-tools 2>/dev/null || true ;;
        suse)   zypper --non-interactive install -y libjemalloc2 yara vnstat htop nftables fail2ban apache2-utils 2>/dev/null || true ;;
        arch)   pacman -Sy --noconfirm --needed jemalloc yara vnstat htop nftables fail2ban apache 2>/dev/null || true ;;
        alpine) apk add --no-cache jemalloc vnstat htop nftables fail2ban apache2-utils 2>/dev/null || true ;;
    esac

    if [[ ! -x /usr/local/bin/wp ]]; then
        retry_cmd 3 curl -fsSL "https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar" -o /usr/local/bin/wp && chmod +x /usr/local/bin/wp || true
    fi
    if [[ ! -x /usr/local/bin/composer ]]; then
        retry_cmd 3 curl -fsSL "https://getcomposer.org/composer-stable.phar" -o /usr/local/bin/composer && chmod +x /usr/local/bin/composer || true
    fi
    if [[ ! -x /root/.acme.sh/acme.sh ]]; then
        curl -fsSL https://get.acme.sh | sh -s email="admin@${MAINSITE}" >/dev/null 2>&1 || true
    fi
    if command -v vnstat >/dev/null 2>&1; then
        local iface
        for iface in $(ip -o link show 2>/dev/null | awk -F': ' '/state UP/ {print $2}'); do
            vnstat --add -i "$iface" >/dev/null 2>&1 || true
        done
        dsnvps_svc enable-now vnstat || true
    fi
    dsnvps_svc enable-now pure-ftpd || true
    dsnvps_svc enable-now cron || true
    log_ok "Cong cu bo tro da san sang."
}

# ==============================================================================
# 5. FINALIZE CONFIG, AUTO-SECURITY, OPTIMIZATION & SELF-HEALING WATCHDOG
# ==============================================================================
finalize_dsnvps_config() {
    local pub_ip
    pub_ip="$(curl -s4 --max-time 4 https://ifconfig.me 2>/dev/null || curl -s4 --max-time 4 https://api.ipify.org 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}' || echo 127.0.0.1)"
    [[ -z "$ADMIN_PORT" ]] && ADMIN_PORT=$((20000 + RANDOM % 39000))

    if [[ ! -f /root/dsnvps.conf ]]; then
        cat > /root/dsnvps.conf <<CONF
mainsite="${MAINSITE}"
priport="${ADMIN_PORT}"
serverip="${pub_ip}"
mariadbpass="${MARIADB_PASS}"
emailmanage="admin@${MAINSITE}"
Businesscode="DSNVPS-FREE-FOR-ALL"
CONF
        chmod 600 /root/dsnvps.conf
    fi
    # Reload conf so security/optimize scripts pick up priport & mainsite
    . /root/dsnvps.conf 2>/dev/null || true

    mkdir -p "/home/${MAINSITE}/public_html" "/home/${MAINSITE}/private_html" "/home/${MAINSITE}/logs" /etc/dsnvps/ssl
    if [[ ! -f "/home/${MAINSITE}/public_html/index.html" ]]; then
        if [[ -f /etc/dsnvps/menu/inc/index/index.zip ]]; then
            cp /etc/dsnvps/menu/inc/index/index.zip "/home/${MAINSITE}/public_html/index.html"
        else
            echo "<!DOCTYPE html><html lang=\"vi\"><head><meta charset=\"UTF-8\"><title>Website đang xây dựng</title></head><body><h1>Website đang xây dựng</h1></body></html>" > "/home/${MAINSITE}/public_html/index.html"
        fi
    fi

    # Always ensure self-signed fallback cert exists so Nginx never fails on default vhost
    if [[ ! -f /etc/dsnvps/ssl/dsnvps.demo.crt ]]; then
        openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=${MAINSITE}" \
            -keyout /etc/dsnvps/ssl/dsnvps.demo.key -out /etc/dsnvps/ssl/dsnvps.demo.crt >/dev/null 2>&1 || true
    fi

    # Ensure .htpasswd exists for Admin port
    if [[ ! -f /etc/nginx/.htpasswd ]]; then
        local admin_pass; admin_pass="$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 14)"
        if command -v htpasswd >/dev/null 2>&1; then
            htpasswd -bc /etc/nginx/.htpasswd admin "$admin_pass" >/dev/null 2>&1 || true
        else
            printf 'admin:%s\n' "$(openssl passwd -6 "$admin_pass" 2>/dev/null || echo "$admin_pass")" > /etc/nginx/.htpasswd
        fi
        chmod 640 /etc/nginx/.htpasswd
        chown root:nginx /etc/nginx/.htpasswd 2>/dev/null || true
        printf 'DSNVPS Admin Port: %s\nUser: admin\nPass: %s\n' "${priport:-$ADMIN_PORT}" "$admin_pass" > /home/DSNVPS-manage-info.txt
        chmod 600 /home/DSNVPS-manage-info.txt
    fi

    if [[ ! -f "/etc/nginx/conf.d/${MAINSITE}.conf" && -f /etc/dsnvps/menu/inc/vhost-sample/dsnvps.demo.conf ]]; then
        sed -e "s/dsnvps\.demo/${MAINSITE}/g" -e "s/34618/${priport:-$ADMIN_PORT}/g" \
            /etc/dsnvps/menu/inc/vhost-sample/dsnvps.demo.conf > "/etc/nginx/conf.d/${MAINSITE}.conf"
        dsnvps_nginx_sanitize_file "/etc/nginx/conf.d/${MAINSITE}.conf"
    fi
    chown -R nginx:nginx "/home/${MAINSITE}" 2>/dev/null || true

    # RAM-based PHP & MariaDB auto-tuning
    /etc/dsnvps/menu/inc/setup/config-php.ini-www.conf-belong-ram >/dev/null 2>&1 || true
    /etc/dsnvps/menu/inc/setup/config-server.cnf-belong-ram >/dev/null 2>&1 || true

    # 2026+ Performance Optimization Suite
    if ((NO_BLOAT_REMOVE == 1)); then
        /etc/dsnvps/menu/optimize/dsnvps-opt-zram --auto || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-kernel || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-disk || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-oom || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-jemalloc || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-journald || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-php-jit --auto || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-nginx || true
    else
        /etc/dsnvps/menu/optimize/dsnvps-opt-all || true
    fi

    # Automated Enterprise Security Hardening Suite
    if ((NO_SECURITY_HARDENING == 0)); then
        /etc/dsnvps/menu/security/dsnvps-sec-auto || true
    fi

    # Install Self-Healing Background Watchdog (runs every 2 minutes)
    if ((NO_WATCHDOG == 0)); then
        /etc/dsnvps/menu/inc/dsnvps-self-heal --install-watchdog || true
    fi

    # Restart stack & run final Self-Healing verification!
    dsnvps_svc restart nginx || true
    dsnvps_svc restart php || true
    dsnvps_svc restart mariadb || true
    /etc/dsnvps/menu/inc/dsnvps-self-heal --verify || true
}

# ==============================================================================
# MAIN EXECUTION
# ==============================================================================
clear 2>/dev/null || true
echo -e "${C_CYAN}=========================================================================${C_RESET}"
echo -e "${C_YELLOW}   DSNVPS v8.0.0 — UNIVERSAL CROSS-OS SELF-HEALING & AUTO-SECURITY${C_RESET}"
echo -e "${C_CYAN}=========================================================================${C_RESET}"

detect_os
check_competing_panels
heal_network_dns_clock
heal_pkg_manager
heal_low_ram_swap
heal_port_conflicts

if ((UPGRADE_ONLY == 1)); then
    log_msg "Che do --upgrade / --optimize-only: giu nguyen website, DB & cau hinh hien tai..."
    stage_dsnvps_files
    if ((NO_BLOAT_REMOVE == 1)); then
        /etc/dsnvps/menu/optimize/dsnvps-opt-zram --auto || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-kernel || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-disk || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-oom || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-jemalloc || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-journald || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-php-jit --auto || true
        /etc/dsnvps/menu/optimize/dsnvps-opt-nginx || true
    else
        /etc/dsnvps/menu/optimize/dsnvps-opt-all || true
    fi
    ((NO_SECURITY_HARDENING == 0)) && /etc/dsnvps/menu/security/dsnvps-sec-auto || true
    ((NO_WATCHDOG == 0)) && /etc/dsnvps/menu/inc/dsnvps-self-heal --install-watchdog || true
    /etc/dsnvps/menu/inc/dsnvps-self-heal --verify || true
else
    if ((AUTO_MODE == 0)); then
        read -r -p "Chon phien ban PHP mac dinh [8.4 / 8.3 / 8.2 / 8.1] (Enter = ${PHP_VER}): " in_php
        [[ -n "$in_php" ]] && PHP_VER="$in_php"
        read -r -p "Nhap cong quan tri Admin/phpMyAdmin (Enter = ngau nhien): " in_port
        [[ "$in_port" =~ ^[0-9]+$ ]] && ADMIN_PORT="$in_port"
    fi
    [[ -z "$ADMIN_PORT" ]] && ADMIN_PORT=$((20000 + RANDOM % 39000))

    stage_dsnvps_files
    install_nginx_cross_os
    install_php_cross_os
    install_mariadb_cross_os
    install_tools_cross_os
    finalize_dsnvps_config
fi

echo ""
echo -e "${C_GREEN}=========================================================================${C_RESET}"
echo -e "${C_GREEN} ✔ CAI DAT, BAO MAT & TOI UU HOA DSNVPS v8.0.0 HOAN TAT!${C_RESET}"
echo -e "${C_GREEN}=========================================================================${C_RESET}"
echo -e " - Mo Menu quan tri       : ${C_YELLOW}dsnvps${C_RESET} (hoac phim tat: ${C_YELLOW}d${C_RESET})"
echo -e " - Kham suc khoe & Bao mat: ${C_YELLOW}dsnvps doctor${C_RESET}"
echo -e " - Tu dong sua loi nhanh  : ${C_YELLOW}dsnvps heal${C_RESET}"
echo -e " - Gia co bao mat 1-Click : ${C_YELLOW}dsnvps harden${C_RESET}"
echo -e " - Xem toan bo lenh CLI   : ${C_YELLOW}dsnvps help${C_RESET}"
echo -e " - Log cai dat chi tiet   : ${C_CYAN}${LOG_FILE}${C_RESET}"
