#!/bin/bash
# ==============================================================================
# DSNVPS v8.0.0 - Universal Cross-OS Helper Library
# Supports: Debian/Ubuntu, RHEL/Alma/Rocky/Oracle/CentOS/Fedora/Amazon,
#           openSUSE/SLES, Arch/Manjaro, Alpine Linux
# Init Systems: systemd, OpenRC, SysVinit, Container/Direct fallback
# ==============================================================================

[[ -f /root/dsnvps.conf ]] && . /root/dsnvps.conf 2>/dev/null || true

C_RESET=$'\033[0m'
C_RED=$'\033[1;31m'
C_GREEN=$'\033[1;32m'
C_YELLOW=$'\033[1;33m'
C_CYAN=$'\033[1;36m'
C_WHITE=$'\033[1;37m'
C_DIM=$'\033[2m'

DSNVPS_LOG_FILE="/var/log/dsnvps.log"

dsnvps_log() {
    local level="${1:-INFO}"; shift
    mkdir -p "$(dirname "$DSNVPS_LOG_FILE")" 2>/dev/null || true
    printf '[%s] [%s] %s\n' "$(date '+%F %T')" "$level" "$*" >> "$DSNVPS_LOG_FILE" 2>/dev/null || true
}

# ------------------------------------------------------------------------------
# OS & Architecture Detection
# ------------------------------------------------------------------------------
dsnvps_os_id() {
    local id="unknown"
    if [[ -r /etc/os-release ]]; then
        id="$(awk -F= '/^ID=/{gsub(/"/,"",$2); print tolower($2); exit}' /etc/os-release)"
    elif [[ -f /etc/alpine-release ]]; then
        id="alpine"
    elif [[ -f /etc/redhat-release ]]; then
        id="rhel"
    elif [[ -f /etc/debian_version ]]; then
        id="debian"
    fi
    echo "$id"
}

dsnvps_os_ver() {
    if [[ -r /etc/os-release ]]; then
        awk -F= '/^VERSION_ID=/{gsub(/"/,"",$2); print $2; exit}' /etc/os-release
    elif [[ -f /etc/alpine-release ]]; then
        cat /etc/alpine-release
    elif [[ -f /etc/debian_version ]]; then
        cat /etc/debian_version
    else
        echo "0"
    fi
}

dsnvps_os_codename() {
    if [[ -r /etc/os-release ]]; then
        awk -F= '/^VERSION_CODENAME=/{gsub(/"/,"",$2); print tolower($2); exit}' /etc/os-release
    fi
}

dsnvps_os_family() {
    local id like=""
    id="$(dsnvps_os_id)"
    [[ -r /etc/os-release ]] && like="$(awk -F= '/^ID_LIKE=/{gsub(/"/,"",$2); print tolower($2); exit}' /etc/os-release)"
    case "$id" in
        ubuntu|debian|linuxmint|pop|kali|raspbian|armbian|devuan|elementary|zorin|mx)
            echo "debian" ;;
        almalinux|rocky|rhel|ol|oracle|centos|fedora|amzn|eurolinux|cloudlinux|scientific|vzlinux)
            echo "rhel" ;;
        opensuse*|sles|sled|suse)
            echo "suse" ;;
        arch|manjaro|endeavouros|garuda|artix|cachyos)
            echo "arch" ;;
        alpine)
            echo "alpine" ;;
        *)
            if [[ "$like" == *"debian"* || "$like" == *"ubuntu"* ]]; then
                echo "debian"
            elif [[ "$like" == *"rhel"* || "$like" == *"fedora"* || "$like" == *"centos"* ]]; then
                echo "rhel"
            elif [[ "$like" == *"suse"* ]]; then
                echo "suse"
            elif [[ "$like" == *"arch"* ]]; then
                echo "arch"
            elif command -v apt-get >/dev/null 2>&1; then
                echo "debian"
            elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
                echo "rhel"
            elif command -v zypper >/dev/null 2>&1; then
                echo "suse"
            elif command -v pacman >/dev/null 2>&1; then
                echo "arch"
            elif command -v apk >/dev/null 2>&1; then
                echo "alpine"
            else
                echo "unknown"
            fi
            ;;
    esac
}

dsnvps_init_system() {
    if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1; then
        echo "systemd"
    elif command -v rc-service >/dev/null 2>&1; then
        echo "openrc"
    elif command -v service >/dev/null 2>&1; then
        echo "sysv"
    else
        echo "direct"
    fi
}

dsnvps_ram_mb() {
    awk '/MemTotal/ {printf "%.0f", $2 / 1024}' /proc/meminfo 2>/dev/null || echo 1024
}

dsnvps_cpu_cores() {
    nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1
}

# ------------------------------------------------------------------------------
# PHP / Database / Service Detection
# ------------------------------------------------------------------------------
dsnvps_php_ver() {
    php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || echo "8.4"
}

dsnvps_php_ini() {
    local ver
    ver="$(dsnvps_php_ver)"
    local ver_nodot="${ver/./}"
    for cand in \
        "/etc/php/${ver}/fpm/php.ini" \
        "/etc/php${ver_nodot}/php.ini" \
        "/etc/php8/fpm/php.ini" \
        "/etc/php/php.ini" \
        "/etc/php.ini"; do
        if [[ -f "$cand" ]]; then
            readlink -f "$cand" 2>/dev/null || echo "$cand"
            return 0
        fi
    done
    echo "/etc/php.ini"
}

dsnvps_php_confd() {
    local ver
    ver="$(dsnvps_php_ver)"
    local ver_nodot="${ver/./}"
    for cand in \
        "/etc/php/${ver}/fpm/conf.d" \
        "/etc/php${ver_nodot}/conf.d" \
        "/etc/php8/conf.d" \
        "/etc/php/conf.d" \
        "/etc/php.d"; do
        if [[ -d "$cand" ]]; then
            readlink -f "$cand" 2>/dev/null || echo "$cand"
            return 0
        fi
    done
    echo "/etc/php.d"
}

dsnvps_php_fpm_pool() {
    local ver
    ver="$(dsnvps_php_ver)"
    local ver_nodot="${ver/./}"
    for cand in \
        "/etc/php/${ver}/fpm/pool.d/www.conf" \
        "/etc/php-fpm.d/www.conf" \
        "/etc/php${ver_nodot}/php-fpm.d/www.conf" \
        "/etc/php8/fpm/php-fpm.d/www.conf" \
        "/etc/php/php-fpm.d/www.conf"; do
        if [[ -f "$cand" ]]; then
            echo "$cand"
            return 0
        fi
    done
    echo "/etc/php-fpm.d/www.conf"
}

dsnvps_php_service() {
    local ver ver_nodot init
    ver="$(dsnvps_php_ver)"
    ver_nodot="${ver/./}"
    init="$(dsnvps_init_system)"
    if [[ "$init" == "systemd" ]]; then
        for u in "php${ver}-fpm" "php-fpm" "php-fpm${ver_nodot}" "php8-fpm"; do
            if systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "${u}\.service"; then
                echo "$u"
                return 0
            fi
        done
    elif [[ "$init" == "openrc" ]]; then
        for u in "php-fpm${ver_nodot}" "php-fpm84" "php-fpm83" "php-fpm82" "php-fpm"; do
            if [[ -x "/etc/init.d/${u}" ]]; then
                echo "$u"
                return 0
            fi
        done
    fi
    echo "php-fpm"
}

dsnvps_mariadb_service() {
    local init
    init="$(dsnvps_init_system)"
    if [[ "$init" == "systemd" ]]; then
        for u in mariadb mysql mysqld; do
            if systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "^${u}\.service"; then
                echo "$u"
                return 0
            fi
        done
    elif [[ "$init" == "openrc" ]]; then
        for u in mariadb mysql; do
            [[ -x "/etc/init.d/${u}" ]] && { echo "$u"; return 0; }
        done
    fi
    echo "mariadb"
}

dsnvps_redis_service() {
    local init
    init="$(dsnvps_init_system)"
    if [[ "$init" == "systemd" ]]; then
        for u in valkey-server valkey redis-server redis; do
            if systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "^${u}\.service"; then
                echo "$u"
                return 0
            fi
        done
    elif [[ "$init" == "openrc" ]]; then
        for u in valkey redis; do
            [[ -x "/etc/init.d/${u}" ]] && { echo "$u"; return 0; }
        done
    fi
    echo "redis"
}

dsnvps_cron_service() {
    local init
    init="$(dsnvps_init_system)"
    if [[ "$init" == "systemd" ]]; then
        for u in cron crond cronie; do
            if systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "^${u}\.service"; then
                echo "$u"
                return 0
            fi
        done
    elif [[ "$init" == "openrc" ]]; then
        echo "crond"
        return 0
    fi
    echo "cron"
}

dsnvps_ssh_service() {
    local init
    init="$(dsnvps_init_system)"
    if [[ "$init" == "systemd" ]]; then
        for u in ssh sshd; do
            if systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "^${u}\.service"; then
                echo "$u"
                return 0
            fi
        done
    fi
    echo "sshd"
}

# Unified Service Control across systemd / OpenRC / SysVinit
# Usage: dsnvps_svc <start|stop|restart|reload|enable|disable|is-active> <logical-or-real-name>
dsnvps_svc() {
    local action="$1"
    local name="$2"
    local unit="$name"
    case "$name" in
        php|php-fpm) unit="$(dsnvps_php_service)" ;;
        db|mariadb|mysql|mysqld) unit="$(dsnvps_mariadb_service)" ;;
        redis|valkey) unit="$(dsnvps_redis_service)" ;;
        cron|crond) unit="$(dsnvps_cron_service)" ;;
        ssh|sshd) unit="$(dsnvps_ssh_service)" ;;
    esac

    local init
    init="$(dsnvps_init_system)"
    case "$init" in
        systemd)
            case "$action" in
                is-active) systemctl is-active --quiet "$unit" 2>/dev/null ;;
                enable-now) systemctl enable --now "$unit" >/dev/null 2>&1 ;;
                reload) systemctl reload "$unit" >/dev/null 2>&1 || systemctl restart "$unit" >/dev/null 2>&1 ;;
                *) systemctl "$action" "$unit" >/dev/null 2>&1 ;;
            esac
            ;;
        openrc)
            case "$action" in
                is-active) rc-service "$unit" status >/dev/null 2>&1 ;;
                enable) rc-update add "$unit" default >/dev/null 2>&1 ;;
                enable-now) rc-update add "$unit" default >/dev/null 2>&1; rc-service "$unit" start >/dev/null 2>&1 ;;
                disable) rc-update del "$unit" default >/dev/null 2>&1 ;;
                reload) rc-service "$unit" reload >/dev/null 2>&1 || rc-service "$unit" restart >/dev/null 2>&1 ;;
                *) rc-service "$unit" "$action" >/dev/null 2>&1 ;;
            esac
            ;;
        sysv)
            case "$action" in
                is-active) service "$unit" status >/dev/null 2>&1 ;;
                enable|disable) return 0 ;;
                enable-now) service "$unit" start >/dev/null 2>&1 ;;
                reload) service "$unit" reload >/dev/null 2>&1 || service "$unit" restart >/dev/null 2>&1 ;;
                *) service "$unit" "$action" >/dev/null 2>&1 ;;
            esac
            ;;
        *)
            case "$action" in
                is-active) pgrep -f "$unit" >/dev/null 2>&1 ;;
                *) return 1 ;;
            esac
            ;;
    esac
}

# ------------------------------------------------------------------------------
# Nginx Version Detection & Safe Config / Reload Helpers
# ------------------------------------------------------------------------------
dsnvps_nginx_ver() {
    nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || echo "1.18.0"
}

dsnvps_ver_ge() {
    # Returns 0 if $1 >= $2 (semver)
    local v1="$1" v2="$2"
    [[ "$(printf '%s\n%s\n' "$v1" "$v2" | sort -V | head -n1)" == "$v2" ]]
}

dsnvps_nginx_has_http2_directive() {
    dsnvps_ver_ge "$(dsnvps_nginx_ver)" "1.25.1"
}

dsnvps_nginx_has_http3() {
    nginx -V 2>&1 | grep -q -- '--with-http_v3_module'
}

dsnvps_nginx_has_ssl_reject() {
    dsnvps_ver_ge "$(dsnvps_nginx_ver)" "1.19.4"
}

# Generates version-safe SSL listen lines (pass "default_server" as $1 if needed)
dsnvps_nginx_ssl_listen_lines() {
    local extra="${1:-}"
    [[ -n "$extra" ]] && extra=" ${extra}"
    if dsnvps_nginx_has_http2_directive; then
        echo "    listen 443 ssl${extra};"
        echo "    listen [::]:443 ssl${extra};"
        echo "    http2 on;"
    else
        echo "    listen 443 ssl http2${extra};"
        echo "    listen [::]:443 ssl http2${extra};"
    fi
}

# Automatically fixes incompatible http2 on / http3 on directives on older Nginx
dsnvps_nginx_sanitize_file() {
    local f="$1"
    [[ -f "$f" ]] || return 0
    if ! dsnvps_nginx_has_http3; then
        sed -i '/^[[:space:]]*http3[[:space:]]\+on;/d' "$f"
    fi
    if ! dsnvps_nginx_has_http2_directive; then
        if grep -qE '^[[:space:]]*http2[[:space:]]+on;' "$f"; then
            sed -i -E 's|^([[:space:]]*listen[[:space:]]+(\[::\]:)?443[[:space:]]+ssl)([[:space:]]+default_server)?;| \1 http2\3;|g' "$f"
            sed -i '/^[[:space:]]*http2[[:space:]]\+on;/d' "$f"
        fi
    fi
}

dsnvps_nginx_safe_reload() {
    if nginx -t >/dev/null 2>&1; then
        dsnvps_svc reload nginx
        return $?
    fi
    return 1
}

# ------------------------------------------------------------------------------
# Universal Cross-OS Package Installer (with Retry)
# ------------------------------------------------------------------------------
dsnvps_pkg_install() {
    local fam
    fam="$(dsnvps_os_family)"
    case "$fam" in
        debian)
            export DEBIAN_FRONTEND=noninteractive
            apt-get update -qq >/dev/null 2>&1 || true
            apt-get install -y -qq "$@"
            ;;
        rhel)
            if command -v dnf >/dev/null 2>&1; then
                dnf install -y -q "$@"
            else
                yum install -y -q "$@"
            fi
            ;;
        suse)
            zypper --non-interactive install -y "$@"
            ;;
        arch)
            pacman -Sy --noconfirm --needed "$@"
            ;;
        alpine)
            apk add --no-cache "$@"
            ;;
        *)
            return 1
            ;;
    esac
}

# ------------------------------------------------------------------------------
# Telegram Notification (if configured by user)
# ------------------------------------------------------------------------------
dsnvps_notify_telegram() {
    local msg="$1"
    local token="" chat_id=""
    for cfg in /etc/dsnvps/telegram.conf /etc/dsnvps/tele-auto-check.conf /root/dsnvps.conf; do
        [[ -f "$cfg" ]] || continue
        [[ -z "$token" ]] && token="$(grep -E '^(TELEGRAM_BOT_TOKEN|bot_token|tele_token)=' "$cfg" 2>/dev/null | head -n1 | cut -d= -f2- | tr -d "\"' ")"
        [[ -z "$chat_id" ]] && chat_id="$(grep -E '^(TELEGRAM_CHAT_ID|chat_id|tele_chat_id)=' "$cfg" 2>/dev/null | head -n1 | cut -d= -f2- | tr -d "\"' ")"
    done
    if [[ -n "$token" && -n "$chat_id" ]]; then
        curl -s --max-time 5 -X POST "https://api.telegram.org/bot${token}/sendMessage" \
            -d "chat_id=${chat_id}" \
            --data-urlencode "text=${msg}" >/dev/null 2>&1 || true
    fi
}

# ------------------------------------------------------------------------------
# Domain & WordPress Helpers
# ------------------------------------------------------------------------------
dsnvps_list_domains() {
    local f d
    for f in /etc/nginx/conf.d/*.conf; do
        [[ -f "$f" ]] || continue
        d="${f##*/}"
        d="${d%.conf}"
        [[ "$d" == "php-fpm" || "$d" == "00-default-ssl-reject" || "$d" == "dsnvps.demo" || "$d" == "${mainsite:-dsnvps.demo}" ]] && continue
        [[ -d "/home/$d/public_html" ]] && echo "$d"
    done | sort -u
}

dsnvps_list_wp_domains() {
    local d
    for d in $(dsnvps_list_domains); do
        [[ -f "/home/$d/public_html/wp-config.php" ]] && echo "$d"
    done
}

dsnvps_pick_domain() {
    local mode="${1:-all}" # all | wp
    local domains=()
    local d
    if [[ "$mode" == "wp" ]]; then
        while IFS= read -r d; do [[ -n "$d" ]] && domains+=("$d"); done < <(dsnvps_list_wp_domains)
    else
        while IFS= read -r d; do [[ -n "$d" ]] && domains+=("$d"); done < <(dsnvps_list_domains)
    fi
    if [[ ${#domains[@]} -eq 0 ]]; then
        echo -e "${C_RED}[!] Không tìm thấy website nào phù hợp trong /home/ (ngoài ${mainsite:-dsnvps.demo}).${C_RESET}" >&2
        return 1
    fi
    echo -e "${C_CYAN}Danh sách website hiện có:${C_RESET}" >&2
    local i=1
    for d in "${domains[@]}"; do
        printf "  %2d) %s\n" "$i" "$d" >&2
        ((i++))
    done
    echo "   0) Quay lại" >&2
    local pick
    read -r -p "Chọn số website [0-${#domains[@]}]: " pick
    [[ "$pick" == "0" || -z "$pick" ]] && return 1
    if [[ "$pick" =~ ^[0-9]+$ ]] && ((pick >= 1 && pick <= ${#domains[@]})); then
        echo "${domains[$((pick-1))]}"
        return 0
    fi
    echo -e "${C_RED}Lựa chọn không hợp lệ!${C_RESET}" >&2
    return 1
}

dsnvps_wp() {
    local domain="$1"
    shift
    local wp_path="/home/${domain}/public_html"
    if [[ ! -f "${wp_path}/wp-config.php" ]]; then
        echo -e "${C_RED}[!] Không tìm thấy wp-config.php tại ${wp_path}${C_RESET}" >&2
        return 1
    fi
    sudo -u nginx -- /usr/local/bin/wp --path="$wp_path" "$@" 2>/dev/null || /usr/local/bin/wp --allow-root --path="$wp_path" "$@"
}

# ------------------------------------------------------------------------------
# Unicode Box-Drawing UI Helpers (POSIX/BusyBox-safe fallback for wc -L)
# ------------------------------------------------------------------------------
dsnvps_pad_col() {
    local text="$1"
    local width="${2:-35}"
    local plain disp_len pad
    plain="$(printf '%b' "$text" | sed -E 's/\x1B\[[0-9;]*[mK]//g')"
    disp_len="$(printf '%s' "$plain" | wc -L 2>/dev/null || printf '%s' "$plain" | wc -m 2>/dev/null || echo "${#plain}")"
    pad=$(( width - disp_len ))
    ((pad < 0)) && pad=0
    printf '%b%*s' "$text" "$pad" ""
}

dsnvps_menu_top() {
    echo -e " ${C_CYAN}╭───────────────────────────────────────────────────────────────────────────╮${C_RESET}"
}

dsnvps_menu_sep() {
    echo -e " ${C_CYAN}├─────────────────────────────────────┬─────────────────────────────────────┤${C_RESET}"
}

dsnvps_menu_full_sep() {
    echo -e " ${C_CYAN}├─────────────────────────────────────┴─────────────────────────────────────┤${C_RESET}"
}

dsnvps_menu_bot() {
    echo -e " ${C_CYAN}╰─────────────────────────────────────┴─────────────────────────────────────╯${C_RESET}"
}

dsnvps_menu_section() {
    local title="$1"
    printf " ${C_CYAN}│${C_RESET} %s ${C_CYAN}│${C_RESET}\n" "$(dsnvps_pad_col "${C_YELLOW}▸ ${title}${C_RESET}" 73)"
}

dsnvps_menu_row() {
    local left="$1"
    local right="$2"
    printf " ${C_CYAN}│${C_RESET} %s ${C_CYAN}│${C_RESET} %s ${C_CYAN}│${C_RESET}\n" \
        "$(dsnvps_pad_col "$left" 35)" \
        "$(dsnvps_pad_col "$right" 35)"
}
