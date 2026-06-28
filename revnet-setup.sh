#!/usr/bin/env bash

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
GRAY='\033[0;90m'
RESET='\033[0m'

ok()  { echo -e "  ${GREEN}✓${RESET}  $1"; }
err() { echo -e "\n  ${RED}✗  error:${RESET} $1\n"; exit 1; }
inf() { echo -e "  ${CYAN}${BOLD}[$1]${RESET}${DIM}  $2${RESET}"; }
ask() { echo -e "  ${BLUE}?${RESET}  ${BOLD}$1${RESET}"; printf "  ${DIM}›${RESET} "; }
sep() { echo -e "  ${GRAY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"; }
warn(){ echo -e "  ${YELLOW}⚠${RESET}  $1"; }

DB="/opt/vpnctl/db.sqlite"
VPNCTL_DIR="/opt/vpnctl"
PANEL_DIR="/opt/vpnctl/panel"
LOG_DIR="/var/log/vpnctl"
CLIENT_DIR="/etc/v2ray/clients"
XRAY_DIR="/usr/local/etc/xray"

clear
echo ""
echo -e "  ${BLUE}${BOLD}██████╗ ███████╗██╗   ██╗███╗   ██╗███████╗████████╗${RESET}"
echo -e "  ${BLUE}${BOLD}██╔══██╗██╔════╝██║   ██║████╗  ██║██╔════╝╚══██╔══╝${RESET}"
echo -e "  ${CYAN}${BOLD}██████╔╝█████╗  ██║   ██║██╔██╗ ██║█████╗     ██║   ${RESET}"
echo -e "  ${CYAN}${BOLD}██╔══██╗██╔══╝  ╚██╗ ██╔╝██║╚██╗██║██╔══╝     ██║   ${RESET}"
echo -e "  ${BLUE}${BOLD}██║  ██║███████╗ ╚████╔╝ ██║ ╚████║███████╗   ██║   ${RESET}"
echo -e "  ${BLUE}${BOLD}╚═╝  ╚═╝╚══════╝  ╚═══╝  ╚═╝  ╚═══╝╚══════╝   ╚═╝   ${RESET}"
echo ""
sep
echo -e "  ${DIM}Secure Proxy Management  ·  Xray-core  ·  v3.0${RESET}"
sep
echo ""

[[ $EUID -ne 0 ]] && err "run as root: sudo bash v2ray-setup.sh"
[[ ! -f /etc/os-release ]] && err "os-release not found"
source /etc/os-release
[[ "$ID" != "ubuntu" ]] && err "ubuntu required"

inf "setup" "checking system..."
ok "ubuntu $VERSION_ID detected"
ping -c1 -W2 8.8.8.8 &>/dev/null && ok "internet connection active" || err "no internet connection"
echo ""

ask "enter panel domain (e.g. panel.example.com)"
read -r PANEL_DOMAIN
[[ -z "$PANEL_DOMAIN" ]] && err "panel domain required"

ask "enter base domain (e.g. revnet.com) — subdomains will be auto-generated"
read -r BASE_DOMAIN
[[ -z "$BASE_DOMAIN" ]] && err "base domain required"

VPN_DOMAIN="$BASE_DOMAIN"

REALITY_SUBDOMAIN_A="net.a.${BASE_DOMAIN}"
REALITY_SUBDOMAIN_B="net.b.${BASE_DOMAIN}"
REALITY_SUBDOMAIN_C="net.c.${BASE_DOMAIN}"
REALITY_SUBDOMAIN_D="net.d.${BASE_DOMAIN}"
REALITY_SUBDOMAIN_E="net.e.${BASE_DOMAIN}"

VLESS_WS_SUBDOMAIN_1="net1.${BASE_DOMAIN}"
VLESS_WS_SUBDOMAIN_2="net2.${BASE_DOMAIN}"
VLESS_WS_SUBDOMAIN_3="net3.${BASE_DOMAIN}"
VLESS_WS_SUBDOMAIN_4="net4.${BASE_DOMAIN}"
VLESS_WS_SUBDOMAIN_5="net5.${BASE_DOMAIN}"

VMESS_WS_SUBDOMAIN_1="net6.${BASE_DOMAIN}"
VMESS_WS_SUBDOMAIN_2="net7.${BASE_DOMAIN}"
VMESS_WS_SUBDOMAIN_3="net8.${BASE_DOMAIN}"

SS_SUBDOMAIN="net9.${BASE_DOMAIN}"

REALITY_IP_DOMAIN="net.a.${BASE_DOMAIN}"

echo ""
inf "subdomains" "auto-generated from base domain: $BASE_DOMAIN"
ok "reality:   $REALITY_SUBDOMAIN_A  $REALITY_SUBDOMAIN_B  $REALITY_SUBDOMAIN_C  $REALITY_SUBDOMAIN_D  $REALITY_SUBDOMAIN_E"
ok "vless-ws:  $VLESS_WS_SUBDOMAIN_1 .. $VLESS_WS_SUBDOMAIN_5"
ok "vmess-ws:  $VMESS_WS_SUBDOMAIN_1 .. $VMESS_WS_SUBDOMAIN_3"
ok "ss:        $SS_SUBDOMAIN"

ask "email for ssl certificate (optional — press enter to skip)"
read -r SSL_EMAIL
[[ -n "$SSL_EMAIL" && "$SSL_EMAIL" != *@*.* ]] && err "invalid email format"

# Auto-generate secure admin credentials
ADMIN_USER="admin_$(tr -dc 'a-z0-9' </dev/urandom | head -c 6 || true)"
ADMIN_PASS=$(PYTHONWARNINGS=ignore python3 -c "import secrets,string; chars=string.ascii_letters+string.digits+'!@#%^&*'; print(''.join(secrets.choice(chars) for _ in range(20)))")
ok "admin credentials auto-generated (shown at end)"

ask "telegram bot token (leave empty to skip)"
read -r TG_TOKEN

TG_CHAT=""
if [[ -n "$TG_TOKEN" ]]; then
    ask "telegram chat id"
    read -r TG_CHAT
fi

SSH_PORT=$(shuf -i 10000-65000 -n 1)

VLESS_REALITY_PORT=2083
VLESS_REALITY_PORT2=8443
VLESS_REALITY_PORT3=2096
VLESS_REALITY_PORT4=2087
VLESS_REALITY_PORT5=2053
VLESS_GRPC_PORT=8553
VLESS_WS_PORT=8444
VLESS_WS_PORT2=8446
VLESS_WS_PORT3=8447
VLESS_WS_PORT4=8448
VLESS_WS_PORT5=8449
VMESS_WS_PORT=8445
VMESS_WS_PORT2=8450
VMESS_WS_PORT3=8451
SS_PORT=8388
SS_CIPHER="chacha20-ietf-poly1305"

gen_path() { python3 -c "import secrets,string; chars=string.ascii_lowercase+string.digits; print('/'+secrets.token_hex(4)+''.join(secrets.choice(chars) for _ in range(2)))"; }

VLESS_WS_PATH=$(gen_path)
VLESS_WS_PATH2=$(gen_path)
VLESS_WS_PATH3=$(gen_path)
VLESS_WS_PATH4=$(gen_path)
VLESS_WS_PATH5=$(gen_path)
VMESS_WS_PATH=$(gen_path)
VMESS_WS_PATH2=$(gen_path)
VMESS_WS_PATH3=$(gen_path)

echo ""
sep
echo -e "  ${BOLD}${BLUE}starting installation${RESET}  ${DIM}— do not close this terminal${RESET}"
sep
echo ""

inf "1/9" "system update & hardening"
export DEBIAN_FRONTEND=noninteractive

if ! getent hosts archive.ubuntu.com &>/dev/null; then
    warn "DNS resolution failed — adding fallback nameservers"
    echo "nameserver 1.1.1.1" >> /etc/resolv.conf
    echo "nameserver 8.8.8.8" >> /etc/resolv.conf
fi

APT_LOG="/var/log/vpnctl/apt-install.log"
mkdir -p "$(dirname "$APT_LOG")"

apt-get update -qq > "$APT_LOG" 2>&1 || { tail -5 "$APT_LOG"; err "apt-get update failed"; }
apt-get upgrade -y -qq >> "$APT_LOG" 2>&1 || { tail -5 "$APT_LOG"; err "apt-get upgrade failed"; }

apt-get install -y -qq --fix-missing \
    unattended-upgrades apt-listchanges \
    fail2ban ufw \
    curl wget git \
    python3 python3-pip python3-venv \
    nginx certbot python3-certbot-nginx \
    iptables-persistent \
    sqlite3 \
    qrencode \
    rkhunter \
    logwatch \
    net-tools \
    jq \
    bc \
    uuid-runtime >> "$APT_LOG" 2>&1 || { tail -10 "$APT_LOG"; err "apt-get install failed — see $APT_LOG"; }
ok "packages installed"

inf "python" "checking python version"
PYTHON_BIN=$(command -v python3.12 2>/dev/null || true)
[[ -z "$PYTHON_BIN" && -x /usr/local/bin/python3.12 ]] && PYTHON_BIN="/usr/local/bin/python3.12"

if [[ -z "$PYTHON_BIN" ]]; then
    warn "python 3.12 not found"

    PY_LOG="$LOG_DIR/python312-install.log"
    mkdir -p "$LOG_DIR"
    : > "$PY_LOG"

    STANDALONE_DIR="/opt/python3.12-standalone"

    case "$(dpkg --print-architecture)" in
        amd64) PY_TARGET="x86_64-unknown-linux-gnu" ;;
        arm64) PY_TARGET="aarch64-unknown-linux-gnu" ;;
        *) err "unsupported CPU architecture '$(dpkg --print-architecture)'" ;;
    esac

    RELEASE_JSON=$(curl -fsSL --retry 3 --max-time 20 \
        "https://raw.githubusercontent.com/astral-sh/python-build-standalone/latest-release/latest-release.json" 2>>"$PY_LOG") || true
    if [[ -z "$RELEASE_JSON" ]]; then
        tail -20 "$PY_LOG"
        err "could not reach github.com to fetch python3.12 build metadata — check outbound internet, see $PY_LOG"
    fi
    TAG=$(echo "$RELEASE_JSON" | grep -o '"tag": *"[^"]*"' | head -1 | cut -d'"' -f4) || true
    [[ -z "$TAG" ]] && err "could not parse python-build-standalone release tag — see $PY_LOG"

    ASSET_URL=$(curl -fsSL --retry 3 --max-time 20 \
        "https://api.github.com/repos/astral-sh/python-build-standalone/releases/tags/${TAG}" 2>>"$PY_LOG" \
        | grep -o "https://github.com/astral-sh/python-build-standalone/releases/download/${TAG}/cpython-3\.12\.[0-9]*%2B${TAG}-${PY_TARGET}-install_only\.tar\.gz" \
        | head -1) || true
    if [[ -z "$ASSET_URL" ]]; then
        tail -20 "$PY_LOG"
        err "could not find python3.12 standalone build for ${PY_TARGET} in release ${TAG} — see $PY_LOG"
    fi

    inf "python" "downloading standalone python3.12"
    if ! curl -fsSL --retry 3 --max-time 180 -o /tmp/cpython312.tar.gz "$ASSET_URL" >> "$PY_LOG" 2>&1; then
        tail -20 "$PY_LOG"
        err "failed to download standalone python3.12 — see $PY_LOG"
    fi

    rm -rf "$STANDALONE_DIR"
    mkdir -p "$STANDALONE_DIR"
    if ! tar -xzf /tmp/cpython312.tar.gz -C "$STANDALONE_DIR" --strip-components=1 >> "$PY_LOG" 2>&1; then
        tail -20 "$PY_LOG"
        err "failed to extract standalone python3.12 — see $PY_LOG"
    fi
    rm -f /tmp/cpython312.tar.gz

    ln -sf "$STANDALONE_DIR/bin/python3.12" /usr/local/bin/python3.12
    ln -sf "$STANDALONE_DIR/bin/python3.12" /usr/local/bin/python3
    hash -r

    PYTHON_BIN=$(command -v python3.12 2>/dev/null || true)
    [[ -z "$PYTHON_BIN" && -x /usr/local/bin/python3.12 ]] && PYTHON_BIN="/usr/local/bin/python3.12"
    [[ -z "$PYTHON_BIN" ]] && err "python3.12 still not found after standalone install — see $PY_LOG"
fi

if ! "$PYTHON_BIN" -m venv --help > /dev/null 2>&1; then
    warn "venv module not available — installing via ensurepip"
    "$PYTHON_BIN" -m ensurepip --upgrade >> "$APT_LOG" 2>&1 || true
fi

ok "python $($PYTHON_BIN --version 2>&1 | awk '{print $2}') will be used for panel venv"


echo ""
inf "dns-check" "verifying domains point to this server"
SERVER_IP=$(curl -s -4 --max-time 8 https://api.ipify.org || curl -s -4 --max-time 8 https://ifconfig.me || true)
if [[ -z "$SERVER_IP" ]]; then
    warn "could not determine server public IP — skipping DNS pre-check"
else
    for d in "$PANEL_DOMAIN" "$BASE_DOMAIN" \
              "$REALITY_SUBDOMAIN_A" "$REALITY_SUBDOMAIN_B" "$REALITY_SUBDOMAIN_C" "$REALITY_SUBDOMAIN_D" "$REALITY_SUBDOMAIN_E" \
              "$VLESS_WS_SUBDOMAIN_1" "$VLESS_WS_SUBDOMAIN_2" "$VLESS_WS_SUBDOMAIN_3" "$VLESS_WS_SUBDOMAIN_4" "$VLESS_WS_SUBDOMAIN_5" \
              "$VMESS_WS_SUBDOMAIN_1" "$VMESS_WS_SUBDOMAIN_2" "$VMESS_WS_SUBDOMAIN_3" \
              "$SS_SUBDOMAIN"; do
        RESOLVED_IP=$(getent ahostsv4 "$d" 2>/dev/null | awk '{print $1}' | head -n1)
        if [[ -z "$RESOLVED_IP" ]]; then
            err "domain '$d' does not resolve — create an A record pointing to $SERVER_IP and re-run"
        elif [[ "$RESOLVED_IP" != "$SERVER_IP" ]]; then
            err "domain '$d' resolves to $RESOLVED_IP but server IP is $SERVER_IP — fix DNS before continuing"
        fi
    done
    ok "dns ok — all domains point to $SERVER_IP"
fi

cat > /etc/apt/apt.conf.d/50unattended-upgrades << 'UACONF'
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}";
    "${distro_id}:${distro_codename}-security";
};
Unattended-Upgrade::AutoFixInterruptedDpkg "true";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
UACONF

cat > /etc/apt/apt.conf.d/20auto-upgrades << 'AUCONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::AutocleanInterval "7";
APT::Periodic::Unattended-Upgrade "1";
AUCONF
ok "unattended-upgrades enabled"

inf "ssh-fallback" "checking for existing ssh key"

HAS_SSH_KEY=false
for keyfile in /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys; do
    if [[ -f "$keyfile" && -s "$keyfile" ]]; then
        HAS_SSH_KEY=true
        break
    fi
done

FALLBACK_USER=""
FALLBACK_PASS=""

if [[ "$HAS_SSH_KEY" == false ]]; then
    warn "no ssh key found — creating a random password-based sudo account"
    RAND_SUFFIX=$(tr -dc 'a-z0-9' </dev/urandom | head -c 6) || true
    FALLBACK_USER="sysadm_${RAND_SUFFIX}"
    FALLBACK_PASS=$(PYTHONWARNINGS=ignore python3 -c "import secrets,string; chars=string.ascii_letters+string.digits; print(''.join(secrets.choice(chars) for _ in range(20)))")
    useradd -m -s /bin/bash "$FALLBACK_USER"
    echo "$FALLBACK_USER:$FALLBACK_PASS" | chpasswd
    usermod -aG sudo "$FALLBACK_USER"
    ok "random fallback user '$FALLBACK_USER' created"
else
    ok "existing ssh key found — skipping fallback account"
fi

sed -i "s/^#\?Port .*/Port $SSH_PORT/" /etc/ssh/sshd_config
warn "PermitRootLogin will be set to 'no'"
sed -i "s/^#\?PermitRootLogin .*/PermitRootLogin no/" /etc/ssh/sshd_config
sed -i "s/^#\?PasswordAuthentication .*/PasswordAuthentication no/" /etc/ssh/sshd_config
sed -i "s/^#\?X11Forwarding .*/X11Forwarding no/" /etc/ssh/sshd_config
sed -i "s/^#\?MaxAuthTries .*/MaxAuthTries 3/" /etc/ssh/sshd_config
grep -q "AllowTcpForwarding" /etc/ssh/sshd_config || echo "AllowTcpForwarding no" >> /etc/ssh/sshd_config
grep -q "ClientAliveInterval" /etc/ssh/sshd_config || echo "ClientAliveInterval 300" >> /etc/ssh/sshd_config
grep -q "ClientAliveCountMax" /etc/ssh/sshd_config || echo "ClientAliveCountMax 2" >> /etc/ssh/sshd_config

if [[ -n "$FALLBACK_USER" ]]; then
    cat >> /etc/ssh/sshd_config << SSHMATCH

Match User $FALLBACK_USER
    PasswordAuthentication yes
Match all
SSHMATCH
    ok "password auth enabled only for $FALLBACK_USER"
fi

systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
ok "ssh hardened — new port: $SSH_PORT"

cat > /etc/fail2ban/jail.local << FAIL2BAN
[DEFAULT]
bantime  = 3600
findtime = 600
maxretry = 5
backend  = systemd

[sshd]
enabled  = true
port     = $SSH_PORT
filter   = sshd
maxretry = 3
bantime  = 86400

[nginx-http-auth]
enabled  = true

[nginx-limit-req]
enabled  = true
filter   = nginx-limit-req
FAIL2BAN
systemctl enable fail2ban -q
systemctl restart fail2ban
ok "fail2ban configured"

sleep 3
ufw --force reset > /dev/null
ufw default deny incoming > /dev/null
ufw default allow outgoing > /dev/null
ufw allow "$SSH_PORT"/tcp > /dev/null
ufw allow 80/tcp > /dev/null
ufw allow 443/tcp > /dev/null
ufw allow "$VLESS_REALITY_PORT"/tcp > /dev/null
ufw allow "$VLESS_REALITY_PORT2"/tcp > /dev/null
ufw allow "$VLESS_REALITY_PORT3"/tcp > /dev/null
ufw allow "$VLESS_REALITY_PORT4"/tcp > /dev/null
ufw allow "$VLESS_REALITY_PORT5"/tcp > /dev/null
ufw allow "$SS_PORT"/tcp > /dev/null
ufw allow "$SS_PORT"/udp > /dev/null
ufw --force enable > /dev/null
ok "firewall configured (80, 443, reality: $VLESS_REALITY_PORT/$VLESS_REALITY_PORT2/$VLESS_REALITY_PORT3/$VLESS_REALITY_PORT4/$VLESS_REALITY_PORT5, ss: $SS_PORT, ssh: $SSH_PORT)"

cat > /etc/sysctl.d/99-vpn-hardening.conf << 'SYSCTL'
net.ipv4.ip_forward = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.all.log_martians = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_rfc1337 = 1
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
kernel.randomize_va_space = 2
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.core.netdev_max_backlog = 16384
net.core.somaxconn = 65535
net.ipv4.tcp_max_syn_backlog = 65535
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 60
net.ipv4.tcp_keepalive_intvl = 10
net.ipv4.tcp_keepalive_probes = 6
net.ipv4.tcp_notsent_lowat = 16384
fs.file-max = 1048576
fs.nr_open = 1048576
SYSCTL

modprobe tcp_bbr > /dev/null 2>&1 || true
if sysctl net.ipv4.tcp_available_congestion_control 2>/dev/null | grep -q bbr; then
    cat >> /etc/sysctl.d/99-vpn-hardening.conf << 'BBRCONF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
BBRCONF
    ok "bbr congestion control will be enabled (better throughput on lossy/long-distance links)"
else
    warn "bbr module not available on this kernel — keeping default congestion control"
fi

sysctl -p /etc/sysctl.d/99-vpn-hardening.conf > /dev/null
ok "sysctl hardening + throughput tuning applied"

cat > /etc/security/limits.d/99-vpn-hardening.conf << 'LIMITSCONF'
*    soft nofile 1048576
*    hard nofile 1048576
root soft nofile 1048576
root hard nofile 1048576
LIMITSCONF
ok "raised open-file limits to 1048576"

rkhunter --propupd > /dev/null 2>&1 || true
rkhunter --update > /dev/null 2>&1 || true
ok "rkhunter installed"

echo ""
inf "2/9" "installing xray-core"

bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install > /dev/null 2>&1 \
    || err "xray installation failed"
ok "xray-core installed"

mkdir -p "$XRAY_DIR"
mkdir -p "$CLIENT_DIR"
mkdir -p "$LOG_DIR"
chown nobody:nogroup "$LOG_DIR"
chmod 755 "$LOG_DIR"

cat > /etc/logrotate.d/vpnctl << LOGROTATECF
$LOG_DIR/*.log {
    monthly
    rotate 12
    compress
    delaycompress
    missingok
    notifempty
    copytruncate
    dateext
    dateformat -%Y-%m
}
LOGROTATECF
ok "logrotate configured (monthly, 12-month retention)"

VLESS_GRPC_SERVICE="GrpcService"

REALITY_SNI_1="www.speedtest.net"
REALITY_SNI_2="www.cloudflare.com"
REALITY_SNI_3="cdn.jsdelivr.net"
REALITY_SNI_4="www.microsoft.com"
REALITY_SNI_5="addons.mozilla.org"
REALITY_DEST_1="${REALITY_SNI_1}:443"
REALITY_DEST_2="${REALITY_SNI_2}:443"
REALITY_DEST_3="${REALITY_SNI_3}:443"
REALITY_DEST_4="${REALITY_SNI_4}:443"
REALITY_DEST_5="${REALITY_SNI_5}:443"

echo ""
inf "3/9" "configuring xray inbounds"

REALITY_SHORT_ID=$(openssl rand -hex 8)
REALITY_SHORT_ID2=$(openssl rand -hex 8)
REALITY_SHORT_ID3=$(openssl rand -hex 8)
REALITY_SHORT_ID4=$(openssl rand -hex 8)
REALITY_SHORT_ID5=$(openssl rand -hex 8)
REALITY_PRIVATE_KEY="PLACEHOLDER_PRIVATE"
REALITY_PUBLIC_KEY="PLACEHOLDER_PUBLIC"
REALITY_PRIVATE_KEY2="PLACEHOLDER_PRIVATE2"
REALITY_PUBLIC_KEY2="PLACEHOLDER_PUBLIC2"
REALITY_PRIVATE_KEY3="PLACEHOLDER_PRIVATE3"
REALITY_PUBLIC_KEY3="PLACEHOLDER_PUBLIC3"
REALITY_PRIVATE_KEY4="PLACEHOLDER_PRIVATE4"
REALITY_PUBLIC_KEY4="PLACEHOLDER_PUBLIC4"
REALITY_PRIVATE_KEY5="PLACEHOLDER_PRIVATE5"
REALITY_PUBLIC_KEY5="PLACEHOLDER_PUBLIC5"

cat > "$XRAY_DIR/config.json" << XRAYJSON
{
  "log": {
    "loglevel": "warning",
    "access": "/var/log/vpnctl/xray-access.log",
    "error": "/var/log/vpnctl/xray-error.log"
  },
  "api": {
    "tag": "api",
    "services": ["StatsService"]
  },
  "stats": {},
  "policy": {
    "levels": {
      "0": {
        "statsUserUplink": true,
        "statsUserDownlink": true
      }
    },
    "system": {
      "statsInboundUplink": false,
      "statsInboundDownlink": false
    }
  },
  "inbounds": [
    {
      "tag": "api",
      "listen": "127.0.0.1",
      "port": 10085,
      "protocol": "dokodemo-door",
      "settings": { "address": "127.0.0.1" }
    },
    {
      "tag": "vless-ws-1",
      "listen": "127.0.0.1",
      "port": $VLESS_WS_PORT,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VLESS_WS_PATH", "headers": { "Host": "$VLESS_WS_SUBDOMAIN_1" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vless-ws-2",
      "listen": "127.0.0.1",
      "port": $VLESS_WS_PORT2,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VLESS_WS_PATH2", "headers": { "Host": "$VLESS_WS_SUBDOMAIN_2" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vless-ws-3",
      "listen": "127.0.0.1",
      "port": $VLESS_WS_PORT3,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VLESS_WS_PATH3", "headers": { "Host": "$VLESS_WS_SUBDOMAIN_3" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vless-ws-4",
      "listen": "127.0.0.1",
      "port": $VLESS_WS_PORT4,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VLESS_WS_PATH4", "headers": { "Host": "$VLESS_WS_SUBDOMAIN_4" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vless-ws-5",
      "listen": "127.0.0.1",
      "port": $VLESS_WS_PORT5,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VLESS_WS_PATH5", "headers": { "Host": "$VLESS_WS_SUBDOMAIN_5" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vless-reality-1",
      "listen": "0.0.0.0",
      "port": $VLESS_REALITY_PORT,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "$REALITY_DEST_1",
          "xver": 0,
          "serverNames": ["$REALITY_SNI_1"],
          "privateKey": "$REALITY_PRIVATE_KEY",
          "shortIds": ["$REALITY_SHORT_ID"]
        },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true, "mark": 255 }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false }
    },
    {
      "tag": "vless-reality-2",
      "listen": "0.0.0.0",
      "port": $VLESS_REALITY_PORT2,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "$REALITY_DEST_2",
          "xver": 0,
          "serverNames": ["$REALITY_SNI_2"],
          "privateKey": "$REALITY_PRIVATE_KEY2",
          "shortIds": ["$REALITY_SHORT_ID2"]
        },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true, "mark": 255 }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false }
    },
    {
      "tag": "vless-reality-3",
      "listen": "0.0.0.0",
      "port": $VLESS_REALITY_PORT3,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "$REALITY_DEST_3",
          "xver": 0,
          "serverNames": ["$REALITY_SNI_3"],
          "privateKey": "$REALITY_PRIVATE_KEY3",
          "shortIds": ["$REALITY_SHORT_ID3"]
        },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true, "mark": 255 }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false }
    },
    {
      "tag": "vless-reality-4",
      "listen": "0.0.0.0",
      "port": $VLESS_REALITY_PORT4,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "$REALITY_DEST_4",
          "xver": 0,
          "serverNames": ["$REALITY_SNI_4"],
          "privateKey": "$REALITY_PRIVATE_KEY4",
          "shortIds": ["$REALITY_SHORT_ID4"]
        },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true, "mark": 255 }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false }
    },
    {
      "tag": "vless-reality-5",
      "listen": "0.0.0.0",
      "port": $VLESS_REALITY_PORT5,
      "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "$REALITY_DEST_5",
          "xver": 0,
          "serverNames": ["$REALITY_SNI_5"],
          "privateKey": "$REALITY_PRIVATE_KEY5",
          "shortIds": ["$REALITY_SHORT_ID5"]
        },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true, "mark": 255 }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false }
    },
    {
      "tag": "vmess-ws-1",
      "listen": "127.0.0.1",
      "port": $VMESS_WS_PORT,
      "protocol": "vmess",
      "settings": { "clients": [] },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VMESS_WS_PATH", "headers": { "Host": "$VMESS_WS_SUBDOMAIN_1" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vmess-ws-2",
      "listen": "127.0.0.1",
      "port": $VMESS_WS_PORT2,
      "protocol": "vmess",
      "settings": { "clients": [] },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VMESS_WS_PATH2", "headers": { "Host": "$VMESS_WS_SUBDOMAIN_2" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vmess-ws-3",
      "listen": "127.0.0.1",
      "port": $VMESS_WS_PORT3,
      "protocol": "vmess",
      "settings": { "clients": [] },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$VMESS_WS_PATH3", "headers": { "Host": "$VMESS_WS_SUBDOMAIN_3" } },
        "sockopt": { "tcpFastOpen": true, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": true }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "shadowsocks",
      "listen": "0.0.0.0",
      "port": $SS_PORT,
      "protocol": "shadowsocks",
      "settings": {
        "method": "$SS_CIPHER",
        "password": "PLACEHOLDER_SS_MASTER",
        "clients": [],
        "network": "tcp,udp"
      },
      "streamSettings": {
        "sockopt": { "tcpFastOpen": true, "tcpNoDelay": true, "tcpKeepAliveInterval": 30 }
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct",
      "streamSettings": { "sockopt": { "tcpFastOpen": true } }
    },
    {
      "protocol": "blackhole",
      "tag": "blocked"
    }
  ],
  "routing": {
    "domainStrategy": "IPIfNonMatch",
    "rules": [
      { "type": "field", "inboundTag": ["api"], "outboundTag": "api" },
      { "type": "field", "ip": ["geoip:private"], "outboundTag": "blocked" }
    ]
  }
}
XRAYJSON

ok "xray configured (5× Reality direct · 5× VLESS WS TLS · 3× VMess WS TLS · 1× Shadowsocks)"

mkdir -p /etc/systemd/system/xray.service.d
cat > /etc/systemd/system/xray.service.d/override.conf << 'XRAYLIMITS'
[Service]
LimitNOFILE=1048576
XRAYLIMITS
systemctl daemon-reload
ok "xray service fd limit raised to 1048576"

systemctl enable xray -q
systemctl restart xray
ok "xray service started"

if [[ "$REALITY_PRIVATE_KEY" == "PLACEHOLDER_PRIVATE" ]]; then
    REALITY_KEYS=$(/usr/local/bin/xray x25519 2>/dev/null || true)
    NEW_PRIV=$(echo "$REALITY_KEYS" | grep -i 'privatekey\|private key' | awk '{print $NF}' | head -1)
    NEW_PUB=$(echo "$REALITY_KEYS"  | grep -i 'publickey\|public key\|password' | awk '{print $NF}' | head -1)
    REALITY_KEYS2=$(/usr/local/bin/xray x25519 2>/dev/null || true)
    NEW_PRIV2=$(echo "$REALITY_KEYS2" | grep -i 'privatekey\|private key' | awk '{print $NF}' | head -1)
    NEW_PUB2=$(echo "$REALITY_KEYS2"  | grep -i 'publickey\|public key\|password' | awk '{print $NF}' | head -1)
    REALITY_KEYS3=$(/usr/local/bin/xray x25519 2>/dev/null || true)
    NEW_PRIV3=$(echo "$REALITY_KEYS3" | grep -i 'privatekey\|private key' | awk '{print $NF}' | head -1)
    NEW_PUB3=$(echo "$REALITY_KEYS3"  | grep -i 'publickey\|public key\|password' | awk '{print $NF}' | head -1)
    REALITY_KEYS4=$(/usr/local/bin/xray x25519 2>/dev/null || true)
    NEW_PRIV4=$(echo "$REALITY_KEYS4" | grep -i 'privatekey\|private key' | awk '{print $NF}' | head -1)
    NEW_PUB4=$(echo "$REALITY_KEYS4"  | grep -i 'publickey\|public key\|password' | awk '{print $NF}' | head -1)
    REALITY_KEYS5=$(/usr/local/bin/xray x25519 2>/dev/null || true)
    NEW_PRIV5=$(echo "$REALITY_KEYS5" | grep -i 'privatekey\|private key' | awk '{print $NF}' | head -1)
    NEW_PUB5=$(echo "$REALITY_KEYS5"  | grep -i 'publickey\|public key\|password' | awk '{print $NF}' | head -1)
    if [[ -n "$NEW_PRIV" && -n "$NEW_PUB" ]]; then
        REALITY_PRIVATE_KEY="$NEW_PRIV"
        REALITY_PUBLIC_KEY="$NEW_PUB"
        REALITY_PRIVATE_KEY2="${NEW_PRIV2:-$NEW_PRIV}"
        REALITY_PUBLIC_KEY2="${NEW_PUB2:-$NEW_PUB}"
        REALITY_PRIVATE_KEY3="${NEW_PRIV3:-$NEW_PRIV}"
        REALITY_PUBLIC_KEY3="${NEW_PUB3:-$NEW_PUB}"
        REALITY_PRIVATE_KEY4="${NEW_PRIV4:-$NEW_PRIV}"
        REALITY_PUBLIC_KEY4="${NEW_PUB4:-$NEW_PUB}"
        REALITY_PRIVATE_KEY5="${NEW_PRIV5:-$NEW_PRIV}"
        REALITY_PUBLIC_KEY5="${NEW_PUB5:-$NEW_PUB}"
        sed -i "s|PLACEHOLDER_PRIVATE5|$REALITY_PRIVATE_KEY5|g" "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PUBLIC5|$REALITY_PUBLIC_KEY5|g"   "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PRIVATE4|$REALITY_PRIVATE_KEY4|g" "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PUBLIC4|$REALITY_PUBLIC_KEY4|g"   "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PRIVATE3|$REALITY_PRIVATE_KEY3|g" "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PUBLIC3|$REALITY_PUBLIC_KEY3|g"   "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PRIVATE2|$REALITY_PRIVATE_KEY2|g" "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PUBLIC2|$REALITY_PUBLIC_KEY2|g"   "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PRIVATE|$REALITY_PRIVATE_KEY|g"   "$XRAY_DIR/config.json"
        sed -i "s|PLACEHOLDER_PUBLIC|$REALITY_PUBLIC_KEY|g"     "$XRAY_DIR/config.json"
        ok "5× Reality x25519 key pairs generated"
        systemctl restart xray
    else
        warn "could not generate reality keys — run: /usr/local/bin/xray x25519"
        warn "then set privateKey in $XRAY_DIR/config.json"
    fi
fi

echo ""
inf "4/9" "installing nginx + ssl"

sed -i 's/^worker_processes .*/worker_processes auto;/' /etc/nginx/nginx.conf
grep -q '^worker_rlimit_nofile' /etc/nginx/nginx.conf || sed -i '/^worker_processes/a worker_rlimit_nofile 1048576;' /etc/nginx/nginx.conf
sed -i 's/worker_connections [0-9]*;/worker_connections 65535;/' /etc/nginx/nginx.conf
grep -q 'multi_accept on' /etc/nginx/nginx.conf || sed -i '/worker_connections 65535;/a\\tmulti_accept on;' /etc/nginx/nginx.conf
grep -q 'use epoll' /etc/nginx/nginx.conf || sed -i '/worker_connections 65535;/a\\tuse epoll;' /etc/nginx/nginx.conf
mkdir -p /etc/systemd/system/nginx.service.d
cat > /etc/systemd/system/nginx.service.d/override.conf << 'NGINXLIMITS'
[Service]
LimitNOFILE=1048576
NGINXLIMITS
systemctl daemon-reload
ok "nginx worker_connections raised to 65535, fd limit raised to 1048576"

systemctl enable nginx -q
systemctl start nginx

# Temp config for certbot
cat > /etc/nginx/sites-available/vpn-panel-temp << NGINXTMP
server {
    listen 80;
    server_name $PANEL_DOMAIN $BASE_DOMAIN \
        $REALITY_SUBDOMAIN_A $REALITY_SUBDOMAIN_B $REALITY_SUBDOMAIN_C $REALITY_SUBDOMAIN_D $REALITY_SUBDOMAIN_E \
        $VLESS_WS_SUBDOMAIN_1 $VLESS_WS_SUBDOMAIN_2 $VLESS_WS_SUBDOMAIN_3 $VLESS_WS_SUBDOMAIN_4 $VLESS_WS_SUBDOMAIN_5 \
        $VMESS_WS_SUBDOMAIN_1 $VMESS_WS_SUBDOMAIN_2 $VMESS_WS_SUBDOMAIN_3 \
        $SS_SUBDOMAIN;
    root /var/www/html;
    location /.well-known/acme-challenge/ { try_files \$uri =404; }
    location / { return 200 'ok'; add_header Content-Type text/plain; }
}
NGINXTMP
ln -sf /etc/nginx/sites-available/vpn-panel-temp /etc/nginx/sites-enabled/vpn-panel
rm -f /etc/nginx/sites-enabled/default
nginx -t > /dev/null 2>&1 || err "nginx config test failed (temp config) — run 'nginx -t' manually to see details"
systemctl reload nginx

if [[ -n "$SSL_EMAIL" ]]; then
    CERTBOT_EMAIL_FLAG="--email $SSL_EMAIL"
else
    CERTBOT_EMAIL_FLAG="--register-unsafely-without-email"
fi
CERTBOT_LOG="/var/log/vpnctl/certbot-issue.log"
mkdir -p "$(dirname "$CERTBOT_LOG")"
if ! certbot certonly --webroot -w /var/www/html -d "$PANEL_DOMAIN" $CERTBOT_EMAIL_FLAG --agree-tos --non-interactive >> "$CERTBOT_LOG" 2>&1; then
    warn "certbot output (last 15 lines, full log at $CERTBOT_LOG):"
    tail -n 15 "$CERTBOT_LOG"
    err "ssl certificate failed for $PANEL_DOMAIN — check dns and port 80"
fi
ok "ssl certificate issued for $PANEL_DOMAIN"

ALL_SUBDOMAINS=(
    "$REALITY_SUBDOMAIN_A" "$REALITY_SUBDOMAIN_B" "$REALITY_SUBDOMAIN_C" "$REALITY_SUBDOMAIN_D" "$REALITY_SUBDOMAIN_E"
    "$VLESS_WS_SUBDOMAIN_1" "$VLESS_WS_SUBDOMAIN_2" "$VLESS_WS_SUBDOMAIN_3" "$VLESS_WS_SUBDOMAIN_4" "$VLESS_WS_SUBDOMAIN_5"
    "$VMESS_WS_SUBDOMAIN_1" "$VMESS_WS_SUBDOMAIN_2" "$VMESS_WS_SUBDOMAIN_3"
    "$SS_SUBDOMAIN"
)

for sd in "${ALL_SUBDOMAINS[@]}"; do
    if ! certbot certonly --webroot -w /var/www/html -d "$sd" $CERTBOT_EMAIL_FLAG --agree-tos --non-interactive >> "$CERTBOT_LOG" 2>&1; then
        warn "certbot failed for $sd — check dns and port 80 (see $CERTBOT_LOG)"
    else
        ok "ssl certificate issued for $sd"
    fi
done


cat > /etc/nginx/sites-available/vpn-panel << NGINXCONF
limit_req_zone \$binary_remote_addr zone=panel:10m rate=20r/m;
limit_req_zone \$binary_remote_addr zone=panel_auth:10m rate=5r/m;

server {
    listen 80;
    server_name $PANEL_DOMAIN;
    return 301 https://\$host\$request_uri;
}

server {
    listen 443 ssl http2;
    server_name $PANEL_DOMAIN;

    ssl_certificate /etc/letsencrypt/live/$PANEL_DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$PANEL_DOMAIN/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_prefer_server_ciphers on;
    ssl_session_cache shared:SSL:10m;
    ssl_session_timeout 10m;
    ssl_stapling on;
    ssl_stapling_verify on;

    add_header Strict-Transport-Security "max-age=63072000; includeSubDomains; preload" always;
    add_header X-Frame-Options DENY always;
    add_header X-Content-Type-Options nosniff always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline' cdn.jsdelivr.net cdnjs.cloudflare.com; style-src 'self' 'unsafe-inline' cdn.jsdelivr.net cdnjs.cloudflare.com fonts.googleapis.com; font-src fonts.gstatic.com; img-src 'self' data: flagcdn.com;" always;

    location = /login {
        limit_req zone=panel_auth burst=5 nodelay;
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 120;
        proxy_send_timeout 120;
        proxy_connect_timeout 10;
    }

    location / {
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 120;
        proxy_send_timeout 120;
        proxy_connect_timeout 10;
    }
}

server {
    listen 80;
    server_name $VLESS_WS_SUBDOMAIN_1;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VLESS_WS_SUBDOMAIN_1;
    ssl_certificate /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_1/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_1/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VLESS_WS_PATH {
        proxy_pass http://127.0.0.1:$VLESS_WS_PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VLESS_WS_SUBDOMAIN_2;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VLESS_WS_SUBDOMAIN_2;
    ssl_certificate /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_2/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_2/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VLESS_WS_PATH2 {
        proxy_pass http://127.0.0.1:$VLESS_WS_PORT2;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VLESS_WS_SUBDOMAIN_3;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VLESS_WS_SUBDOMAIN_3;
    ssl_certificate /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_3/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_3/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VLESS_WS_PATH3 {
        proxy_pass http://127.0.0.1:$VLESS_WS_PORT3;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VLESS_WS_SUBDOMAIN_4;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VLESS_WS_SUBDOMAIN_4;
    ssl_certificate /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_4/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_4/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VLESS_WS_PATH4 {
        proxy_pass http://127.0.0.1:$VLESS_WS_PORT4;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VLESS_WS_SUBDOMAIN_5;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VLESS_WS_SUBDOMAIN_5;
    ssl_certificate /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_5/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VLESS_WS_SUBDOMAIN_5/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VLESS_WS_PATH5 {
        proxy_pass http://127.0.0.1:$VLESS_WS_PORT5;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VMESS_WS_SUBDOMAIN_1;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VMESS_WS_SUBDOMAIN_1;
    ssl_certificate /etc/letsencrypt/live/$VMESS_WS_SUBDOMAIN_1/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VMESS_WS_SUBDOMAIN_1/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VMESS_WS_PATH {
        proxy_pass http://127.0.0.1:$VMESS_WS_PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VMESS_WS_SUBDOMAIN_2;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VMESS_WS_SUBDOMAIN_2;
    ssl_certificate /etc/letsencrypt/live/$VMESS_WS_SUBDOMAIN_2/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VMESS_WS_SUBDOMAIN_2/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VMESS_WS_PATH2 {
        proxy_pass http://127.0.0.1:$VMESS_WS_PORT2;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}

server {
    listen 80;
    server_name $VMESS_WS_SUBDOMAIN_3;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $VMESS_WS_SUBDOMAIN_3;
    ssl_certificate /etc/letsencrypt/live/$VMESS_WS_SUBDOMAIN_3/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$VMESS_WS_SUBDOMAIN_3/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_session_cache shared:SSL:10m;
    location $VMESS_WS_PATH3 {
        proxy_pass http://127.0.0.1:$VMESS_WS_PORT3;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_buffering off;
        proxy_read_timeout 86400;
        proxy_send_timeout 86400;
        proxy_socket_keepalive on;
    }
    location / { return 404; }
}
NGINXCONF

ln -sf /etc/nginx/sites-available/vpn-panel /etc/nginx/sites-enabled/vpn-panel
rm -f /etc/nginx/sites-available/vpn-panel-temp /etc/nginx/sites-enabled/vpn-panel-temp
nginx -t > /dev/null 2>&1 || err "nginx config test failed — run 'nginx -t' for details"
systemctl reload nginx
ok "nginx configured (WS+TLS · gRPC+TLS · panel · HSTS)"

echo ""
inf "5/9" "setting up admin panel"

mkdir -p "$VPNCTL_DIR"
mkdir -p "$PANEL_DIR"

sqlite3 "$DB" "PRAGMA journal_mode=WAL; PRAGMA busy_timeout=30000; PRAGMA synchronous=NORMAL;"
sqlite3 "$DB" << 'SQLEOF'
CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT UNIQUE NOT NULL,
    created_at INTEGER NOT NULL,
    expires_at INTEGER NOT NULL,
    status TEXT DEFAULT 'active',
    bandwidth_limit INTEGER DEFAULT 0,
    bandwidth_used INTEGER DEFAULT 0,
    max_users INTEGER DEFAULT 1,
    last_seen INTEGER DEFAULT 0,
    last_ip TEXT DEFAULT '',
    uuid_vless_ws1 TEXT DEFAULT '',
    uuid_vless_ws2 TEXT DEFAULT '',
    uuid_vless_ws3 TEXT DEFAULT '',
    uuid_vless_ws4 TEXT DEFAULT '',
    uuid_vless_ws5 TEXT DEFAULT '',
    uuid_reality1 TEXT DEFAULT '',
    uuid_reality2 TEXT DEFAULT '',
    uuid_reality3 TEXT DEFAULT '',
    uuid_reality4 TEXT DEFAULT '',
    uuid_reality5 TEXT DEFAULT '',
    uuid_vmess1 TEXT DEFAULT '',
    uuid_vmess2 TEXT DEFAULT '',
    uuid_vmess3 TEXT DEFAULT '',
    uuid_ss1 TEXT DEFAULT '',
    ss_password TEXT DEFAULT '',
    protocols_enabled TEXT DEFAULT 'vless-ws-1,vless-ws-2,vless-ws-3,vless-ws-4,vless-ws-5,vless-reality-1,vless-reality-2,vless-reality-3,vless-reality-4,vless-reality-5,vmess-ws-1,vmess-ws-2,vmess-ws-3,shadowsocks',
    note TEXT DEFAULT ''
);

CREATE TABLE IF NOT EXISTS tokens (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT NOT NULL,
    token TEXT UNIQUE NOT NULL,
    created_at INTEGER NOT NULL,
    expires_at INTEGER NOT NULL,
    used INTEGER DEFAULT 0
);

CREATE TABLE IF NOT EXISTS connections (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT NOT NULL,
    connected_at INTEGER NOT NULL,
    disconnected_at INTEGER DEFAULT 0,
    last_activity INTEGER DEFAULT 0,
    bytes_sent INTEGER DEFAULT 0,
    bytes_recv INTEGER DEFAULT 0,
    ip TEXT DEFAULT ''
);

CREATE TABLE IF NOT EXISTS admin (
    id INTEGER PRIMARY KEY,
    username TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    totp_secret TEXT NOT NULL,
    totp_enabled INTEGER DEFAULT 0,
    created_at INTEGER NOT NULL
);
SQLEOF

ok "database initialized"

for col in uuid_vless_ws1 uuid_vless_ws2 uuid_vless_ws3 uuid_vless_ws4 uuid_vless_ws5 \
           uuid_reality1 uuid_reality2 uuid_reality3 uuid_reality4 uuid_reality5 \
           uuid_vmess1 uuid_vmess2 uuid_vmess3 uuid_ss1 ss_password; do
    sqlite3 "$DB" "ALTER TABLE users ADD COLUMN $col TEXT DEFAULT '';" 2>/dev/null || true
done
sqlite3 "$DB" "ALTER TABLE users ADD COLUMN max_users INTEGER DEFAULT 1;" 2>/dev/null || true
sqlite3 "$DB" "ALTER TABLE users ADD COLUMN protocols_enabled TEXT DEFAULT 'vless-ws-1,vless-ws-2,vless-ws-3,vless-ws-4,vless-ws-5,vless-reality-1,vless-reality-2,vless-reality-3,vless-reality-4,vless-reality-5,vmess-ws-1,vmess-ws-2,vmess-ws-3,shadowsocks';" 2>/dev/null || true
ok "database migration done"

sqlite3 "$DB" "SELECT username FROM users;" | while read -r user; do
    for col in uuid_vless_ws1 uuid_vless_ws2 uuid_vless_ws3 uuid_vless_ws4 uuid_vless_ws5 \
               uuid_reality1 uuid_reality2 uuid_reality3 uuid_reality4 uuid_reality5 \
               uuid_vmess1 uuid_vmess2 uuid_vmess3; do
        val=$(sqlite3 "$DB" "SELECT $col FROM users WHERE username='$user';")
        if [[ -z "$val" ]]; then
            newuid=$(uuidgen)
            sqlite3 "$DB" "UPDATE users SET $col='$newuid' WHERE username='$user';"
        fi
    done
    ss_pass=$(sqlite3 "$DB" "SELECT ss_password FROM users WHERE username='$user';")
    if [[ -z "$ss_pass" ]]; then
        newpass=$(PYTHONWARNINGS=ignore python3 -c "import secrets; print(secrets.token_urlsafe(24))")
        sqlite3 "$DB" "UPDATE users SET ss_password='$newpass' WHERE username='$user';"
    fi
done

VENV_NEEDS_REBUILD=false
if [[ -d "$VPNCTL_DIR/venv" ]]; then
    VENV_PY=$("$VPNCTL_DIR/venv/bin/python3" --version 2>&1 | awk '{print $2}' || echo "")
    WANT_PY=$("$PYTHON_BIN" --version 2>&1 | awk '{print $2}')
    if [[ "$VENV_PY" != "$WANT_PY" ]]; then
        warn "existing venv uses python $VENV_PY — rebuilding with $WANT_PY"
        rm -rf "$VPNCTL_DIR/venv"
        VENV_NEEDS_REBUILD=true
    else
        ok "existing venv ok (python $VENV_PY) — skipping rebuild"
    fi
else
    VENV_NEEDS_REBUILD=true
fi

if [[ "$VENV_NEEDS_REBUILD" == true ]]; then
    "$PYTHON_BIN" -m venv "$VPNCTL_DIR/venv"
fi

PIP_LOG="$LOG_DIR/pip-install.log"
mkdir -p "$LOG_DIR"
"$VPNCTL_DIR/venv/bin/pip" install -q \
    flask \
    flask-session \
    bcrypt \
    pyotp \
    qrcode \
    pillow \
    requests \
    gunicorn > "$PIP_LOG" 2>&1 || { tail -10 "$PIP_LOG"; err "pip install failed — see $PIP_LOG"; }
ok "python3 & flask installed"

VENV_PYTHON="$VPNCTL_DIR/venv/bin/python3"
TOTP_SECRET=$("$VENV_PYTHON" -c "import pyotp; print(pyotp.random_base32())") || err "failed to generate TOTP secret"
PASS_HASH=$("$VENV_PYTHON" -c "import bcrypt, sys; pw=sys.stdin.read().rstrip('\n'); print(bcrypt.hashpw(pw.encode(), bcrypt.gensalt()).decode())" <<< "$ADMIN_PASS") || err "failed to hash password"
NOW=$(date +%s)

sqlite3 "$DB" "INSERT INTO admin (id, username, password_hash, totp_secret, totp_enabled, created_at) VALUES (1, '$(printf '%s' "$ADMIN_USER" | sed "s/'/''/g")', '$(printf '%s' "$PASS_HASH" | sed "s/'/''/g")', '$(printf '%s' "$TOTP_SECRET" | sed "s/'/''/g")', 0, $NOW);"
ok "admin account created (2fa disabled — enable via settings)"
ok "bcrypt password hashed"

SECRET_KEY=$(python3 -c "import secrets; print(secrets.token_hex(32))") || err "failed to generate secret key"

cat > "$VPNCTL_DIR/config.env" << ENVCONF
BASE_DOMAIN=$BASE_DOMAIN
VPN_DOMAIN=$VPN_DOMAIN
PANEL_DOMAIN=$PANEL_DOMAIN
TG_TOKEN=$TG_TOKEN
TG_CHAT=$TG_CHAT
SECRET_KEY=$SECRET_KEY
DB_PATH=$DB
CLIENT_DIR=$CLIENT_DIR
XRAY_DIR=$XRAY_DIR
LOG_DIR=$LOG_DIR
VLESS_WS_PORT=$VLESS_WS_PORT
VLESS_WS_PORT2=$VLESS_WS_PORT2
VLESS_WS_PORT3=$VLESS_WS_PORT3
VLESS_WS_PORT4=$VLESS_WS_PORT4
VLESS_WS_PORT5=$VLESS_WS_PORT5
VLESS_GRPC_PORT=$VLESS_GRPC_PORT
VLESS_GRPC_SERVICE=$VLESS_GRPC_SERVICE
VLESS_REALITY_PORT=$VLESS_REALITY_PORT
VLESS_REALITY_PORT2=$VLESS_REALITY_PORT2
VLESS_REALITY_PORT3=$VLESS_REALITY_PORT3
VLESS_REALITY_PORT4=$VLESS_REALITY_PORT4
VLESS_REALITY_PORT5=$VLESS_REALITY_PORT5
VLESS_WS_PATH=$VLESS_WS_PATH
VLESS_WS_PATH2=$VLESS_WS_PATH2
VLESS_WS_PATH3=$VLESS_WS_PATH3
VLESS_WS_PATH4=$VLESS_WS_PATH4
VLESS_WS_PATH5=$VLESS_WS_PATH5
VMESS_WS_PORT=$VMESS_WS_PORT
VMESS_WS_PORT2=$VMESS_WS_PORT2
VMESS_WS_PORT3=$VMESS_WS_PORT3
VMESS_WS_PATH=$VMESS_WS_PATH
VMESS_WS_PATH2=$VMESS_WS_PATH2
VMESS_WS_PATH3=$VMESS_WS_PATH3
SS_PORT=$SS_PORT
SS_CIPHER=$SS_CIPHER
REALITY_PUBLIC_KEY=$REALITY_PUBLIC_KEY
REALITY_PUBLIC_KEY2=$REALITY_PUBLIC_KEY2
REALITY_PUBLIC_KEY3=$REALITY_PUBLIC_KEY3
REALITY_PUBLIC_KEY4=$REALITY_PUBLIC_KEY4
REALITY_PUBLIC_KEY5=$REALITY_PUBLIC_KEY5
REALITY_PRIVATE_KEY=$REALITY_PRIVATE_KEY
REALITY_PRIVATE_KEY2=$REALITY_PRIVATE_KEY2
REALITY_PRIVATE_KEY3=$REALITY_PRIVATE_KEY3
REALITY_PRIVATE_KEY4=$REALITY_PRIVATE_KEY4
REALITY_PRIVATE_KEY5=$REALITY_PRIVATE_KEY5
REALITY_SHORT_ID=$REALITY_SHORT_ID
REALITY_SHORT_ID2=$REALITY_SHORT_ID2
REALITY_SHORT_ID3=$REALITY_SHORT_ID3
REALITY_SHORT_ID4=$REALITY_SHORT_ID4
REALITY_SHORT_ID5=$REALITY_SHORT_ID5
REALITY_SNI_1=$REALITY_SNI_1
REALITY_SNI_2=$REALITY_SNI_2
REALITY_SNI_3=$REALITY_SNI_3
REALITY_SNI_4=$REALITY_SNI_4
REALITY_SNI_5=$REALITY_SNI_5
REALITY_IP_DOMAIN=$REALITY_IP_DOMAIN
REALITY_SUBDOMAIN_A=$REALITY_SUBDOMAIN_A
REALITY_SUBDOMAIN_B=$REALITY_SUBDOMAIN_B
REALITY_SUBDOMAIN_C=$REALITY_SUBDOMAIN_C
REALITY_SUBDOMAIN_D=$REALITY_SUBDOMAIN_D
REALITY_SUBDOMAIN_E=$REALITY_SUBDOMAIN_E
VLESS_WS_SUBDOMAIN_1=$VLESS_WS_SUBDOMAIN_1
VLESS_WS_SUBDOMAIN_2=$VLESS_WS_SUBDOMAIN_2
VLESS_WS_SUBDOMAIN_3=$VLESS_WS_SUBDOMAIN_3
VLESS_WS_SUBDOMAIN_4=$VLESS_WS_SUBDOMAIN_4
VLESS_WS_SUBDOMAIN_5=$VLESS_WS_SUBDOMAIN_5
VMESS_WS_SUBDOMAIN_1=$VMESS_WS_SUBDOMAIN_1
VMESS_WS_SUBDOMAIN_2=$VMESS_WS_SUBDOMAIN_2
VMESS_WS_SUBDOMAIN_3=$VMESS_WS_SUBDOMAIN_3
SS_SUBDOMAIN=$SS_SUBDOMAIN
ENVCONF
chmod 600 "$VPNCTL_DIR/config.env"

# ── Flask panel app ─────────────────────────────────────────────────────────
cat > "$PANEL_DIR/app.py" << 'PYEOF'
import os, time, secrets, sqlite3, subprocess, json, pyotp, bcrypt, qrcode, io, base64, uuid, re
from urllib.parse import quote
from flask import Flask, render_template_string, request, session, redirect, url_for, jsonify, send_file, abort, Response
from functools import wraps

app = Flask(__name__)

with open('/opt/vpnctl/config.env') as f:
    for line in f:
        line = line.strip()
        if '=' in line and not line.startswith('#'):
            k, v = line.split('=', 1)
            os.environ[k] = v

app.secret_key = os.environ.get('SECRET_KEY', secrets.token_hex(32))
app.config['SESSION_COOKIE_HTTPONLY'] = True
app.config['SESSION_COOKIE_SECURE'] = True
app.config['SESSION_COOKIE_SAMESITE'] = 'Lax'
app.config['PERMANENT_SESSION_LIFETIME'] = 28800

DB_PATH      = os.environ.get('DB_PATH', '/opt/vpnctl/db.sqlite')
CLIENT_DIR   = os.environ.get('CLIENT_DIR', '/etc/v2ray/clients')
XRAY_DIR     = os.environ.get('XRAY_DIR', '/usr/local/etc/xray')
BASE_DOMAIN  = os.environ.get('BASE_DOMAIN', '')
VPN_DOMAIN   = os.environ.get('VPN_DOMAIN', '')
PANEL_DOMAIN = os.environ.get('PANEL_DOMAIN', '')
TG_TOKEN     = os.environ.get('TG_TOKEN', '')
TG_CHAT      = os.environ.get('TG_CHAT', '')

VLESS_WS_PATH    = os.environ.get('VLESS_WS_PATH', '/api/v1/stream')
VLESS_WS_PATH2   = os.environ.get('VLESS_WS_PATH2', '/api/v1/stream')
VLESS_WS_PATH3   = os.environ.get('VLESS_WS_PATH3', '/api/v1/stream')
VLESS_WS_PATH4   = os.environ.get('VLESS_WS_PATH4', '/api/v1/stream')
VLESS_WS_PATH5   = os.environ.get('VLESS_WS_PATH5', '/api/v1/stream')
VMESS_WS_PATH    = os.environ.get('VMESS_WS_PATH', '/vmws')
VMESS_WS_PATH2   = os.environ.get('VMESS_WS_PATH2', '/vmws')
VMESS_WS_PATH3   = os.environ.get('VMESS_WS_PATH3', '/vmws')

VLESS_WS_SUBDOMAIN_1 = os.environ.get('VLESS_WS_SUBDOMAIN_1', '')
VLESS_WS_SUBDOMAIN_2 = os.environ.get('VLESS_WS_SUBDOMAIN_2', '')
VLESS_WS_SUBDOMAIN_3 = os.environ.get('VLESS_WS_SUBDOMAIN_3', '')
VLESS_WS_SUBDOMAIN_4 = os.environ.get('VLESS_WS_SUBDOMAIN_4', '')
VLESS_WS_SUBDOMAIN_5 = os.environ.get('VLESS_WS_SUBDOMAIN_5', '')
VMESS_WS_SUBDOMAIN_1 = os.environ.get('VMESS_WS_SUBDOMAIN_1', '')
VMESS_WS_SUBDOMAIN_2 = os.environ.get('VMESS_WS_SUBDOMAIN_2', '')
VMESS_WS_SUBDOMAIN_3 = os.environ.get('VMESS_WS_SUBDOMAIN_3', '')
SS_SUBDOMAIN         = os.environ.get('SS_SUBDOMAIN', '')
REALITY_IP_DOMAIN    = os.environ.get('REALITY_IP_DOMAIN', '')
REALITY_SUBDOMAIN_A  = os.environ.get('REALITY_SUBDOMAIN_A', '')
REALITY_SUBDOMAIN_B  = os.environ.get('REALITY_SUBDOMAIN_B', '')
REALITY_SUBDOMAIN_C  = os.environ.get('REALITY_SUBDOMAIN_C', '')
REALITY_SUBDOMAIN_D  = os.environ.get('REALITY_SUBDOMAIN_D', '')
REALITY_SUBDOMAIN_E  = os.environ.get('REALITY_SUBDOMAIN_E', '')

REALITY_PUBLIC_KEY   = os.environ.get('REALITY_PUBLIC_KEY', '')
REALITY_PUBLIC_KEY2  = os.environ.get('REALITY_PUBLIC_KEY2', '')
REALITY_PUBLIC_KEY3  = os.environ.get('REALITY_PUBLIC_KEY3', '')
REALITY_PUBLIC_KEY4  = os.environ.get('REALITY_PUBLIC_KEY4', '')
REALITY_PUBLIC_KEY5  = os.environ.get('REALITY_PUBLIC_KEY5', '')
REALITY_PRIVATE_KEY  = os.environ.get('REALITY_PRIVATE_KEY', '')
REALITY_PRIVATE_KEY2 = os.environ.get('REALITY_PRIVATE_KEY2', '')
REALITY_PRIVATE_KEY3 = os.environ.get('REALITY_PRIVATE_KEY3', '')
REALITY_PRIVATE_KEY4 = os.environ.get('REALITY_PRIVATE_KEY4', '')
REALITY_PRIVATE_KEY5 = os.environ.get('REALITY_PRIVATE_KEY5', '')
REALITY_SHORT_ID     = os.environ.get('REALITY_SHORT_ID', '')
REALITY_SHORT_ID2    = os.environ.get('REALITY_SHORT_ID2', '')
REALITY_SHORT_ID3    = os.environ.get('REALITY_SHORT_ID3', '')
REALITY_SHORT_ID4    = os.environ.get('REALITY_SHORT_ID4', '')
REALITY_SHORT_ID5    = os.environ.get('REALITY_SHORT_ID5', '')
REALITY_SNI_1        = os.environ.get('REALITY_SNI_1', 'www.speedtest.net')
REALITY_SNI_2        = os.environ.get('REALITY_SNI_2', 'www.cloudflare.com')
REALITY_SNI_3        = os.environ.get('REALITY_SNI_3', 'cdn.jsdelivr.net')
REALITY_SNI_4        = os.environ.get('REALITY_SNI_4', 'www..microsoft.com')
REALITY_SNI_5        = os.environ.get('REALITY_SNI_5', 'addons.mozilla.org')

VLESS_WS_PORT        = int(os.environ.get('VLESS_WS_PORT', 8444))
VLESS_WS_PORT2       = int(os.environ.get('VLESS_WS_PORT2', 8446))
VLESS_WS_PORT3       = int(os.environ.get('VLESS_WS_PORT3', 8447))
VLESS_WS_PORT4       = int(os.environ.get('VLESS_WS_PORT4', 8448))
VLESS_WS_PORT5       = int(os.environ.get('VLESS_WS_PORT5', 8449))
VLESS_REALITY_PORT   = int(os.environ.get('VLESS_REALITY_PORT', 2083))
VLESS_REALITY_PORT2  = int(os.environ.get('VLESS_REALITY_PORT2', 8443))
VLESS_REALITY_PORT3  = int(os.environ.get('VLESS_REALITY_PORT3', 2096))
VLESS_REALITY_PORT4  = int(os.environ.get('VLESS_REALITY_PORT4', 2087))
VLESS_REALITY_PORT5  = int(os.environ.get('VLESS_REALITY_PORT5', 2053))
VMESS_WS_PORT        = int(os.environ.get('VMESS_WS_PORT', 8445))
VMESS_WS_PORT2       = int(os.environ.get('VMESS_WS_PORT2', 8450))
VMESS_WS_PORT3       = int(os.environ.get('VMESS_WS_PORT3', 8451))
SS_PORT              = int(os.environ.get('SS_PORT', 8388))
SS_CIPHER            = os.environ.get('SS_CIPHER', 'chacha20-ietf-poly1305')

# ── helpers ──────────────────────────────────────────────────────────────────

def get_db():
    conn = sqlite3.connect(DB_PATH, timeout=30)
    conn.row_factory = sqlite3.Row
    conn.execute('PRAGMA journal_mode=WAL')
    conn.execute('PRAGMA busy_timeout=30000')
    conn.execute('PRAGMA synchronous=NORMAL')
    return conn

def _migrate_db():
    all_uuid_cols = [
        'uuid_vless_ws1', 'uuid_vless_ws2', 'uuid_vless_ws3', 'uuid_vless_ws4', 'uuid_vless_ws5',
        'uuid_reality1', 'uuid_reality2', 'uuid_reality3', 'uuid_reality4', 'uuid_reality5',
        'uuid_vmess1', 'uuid_vmess2', 'uuid_vmess3', 'uuid_ss1',
    ]
    default_protocols = 'vless-ws-1,vless-ws-2,vless-ws-3,vless-ws-4,vless-ws-5,vless-reality-1,vless-reality-2,vless-reality-3,vless-reality-4,vless-reality-5,vmess-ws-1,vmess-ws-2,vmess-ws-3,shadowsocks'
    db = get_db()
    for col in all_uuid_cols + ['ss_password', 'protocols_enabled', 'note']:
        try:
            default = f"'{default_protocols}'" if col == 'protocols_enabled' else "''"
            db.execute(f"ALTER TABLE users ADD COLUMN {col} TEXT DEFAULT {default}")
            db.commit()
        except Exception:
            pass
    try:
        db.execute("ALTER TABLE users ADD COLUMN max_users INTEGER DEFAULT 1")
        db.commit()
    except Exception:
        pass
    users = db.execute('SELECT username, ss_password, protocols_enabled FROM users').fetchall()
    import secrets as _secrets
    for u in users:
        for col in all_uuid_cols:
            val = db.execute(f"SELECT {col} FROM users WHERE username=?", (u['username'],)).fetchone()
            if val and not val[0]:
                db.execute(f"UPDATE users SET {col}=? WHERE username=?",
                           (str(uuid.uuid4()), u['username']))
        if not u['ss_password']:
            db.execute("UPDATE users SET ss_password=? WHERE username=?",
                       (_secrets.token_urlsafe(24), u['username']))
        if not u['protocols_enabled']:
            db.execute("UPDATE users SET protocols_enabled=? WHERE username=?",
                       (default_protocols, u['username']))
    db.commit()
    db.close()

_migrate_db()

def tg_notify(msg):
    if not TG_TOKEN or not TG_CHAT:
        return
    try:
        import urllib.request
        data = json.dumps({'chat_id': TG_CHAT, 'text': msg, 'parse_mode': 'HTML'}).encode()
        req = urllib.request.Request(
            f'https://api.telegram.org/bot{TG_TOKEN}/sendMessage',
            data=data, headers={'Content-Type': 'application/json'})
        urllib.request.urlopen(req, timeout=5)
    except:
        pass

def reload_xray():
    try:
        subprocess.run(['systemctl', 'restart', 'xray'], capture_output=True, timeout=15)
    except:
        pass

def update_xray_config():
    db = get_db()
    now = int(time.time())
    users = db.execute(
        "SELECT * FROM users WHERE status='active' AND expires_at > ?", (now,)
    ).fetchall()
    db.close()

    vless_ws_clients  = [[], [], [], [], []]
    reality_clients   = [[], [], [], [], []]
    vmess_clients     = [[], [], []]
    ss_clients        = []

    for u_row in users:
        u = dict(u_row)
        bw_ok = (u['bandwidth_limit'] == 0) or (u['bandwidth_used'] < u['bandwidth_limit'])
        if not bw_ok:
            continue
        enabled = set((u.get('protocols_enabled') or '').split(','))
        for i in range(1, 6):
            key = f'vless-ws-{i}'
            uid = u.get(f'uuid_vless_ws{i}')
            if (key in enabled) and uid:
                vless_ws_clients[i-1].append({"id": uid, "email": u['username'] + f"_vw{i}", "flow": ""})
        for i in range(1, 6):
            key = f'vless-reality-{i}'
            uid = u.get(f'uuid_reality{i}')
            if (key in enabled) and uid:
                reality_clients[i-1].append({"id": uid, "flow": "xtls-rprx-vision", "email": u['username'] + f"_r{i}"})
        for i in range(1, 4):
            key = f'vmess-ws-{i}'
            uid = u.get(f'uuid_vmess{i}')
            if (key in enabled) and uid:
                vmess_clients[i-1].append({"id": uid, "email": u['username'] + f"_vm{i}", "alterId": 0, "security": "auto"})
        if 'shadowsocks' in enabled and u.get('ss_password'):
            ss_clients.append({"password": u['ss_password'], "email": u['username'] + "_ss", "method": SS_CIPHER})

    def _sockopt(mark=False):
        s = {"tcpFastOpen": True, "tcpKeepAliveInterval": 30, "tcpKeepAliveIdle": 60, "tcpKeepAliveCount": 9, "tcpNoDelay": True}
        if mark:
            s["mark"] = 255
        return s

    ws_ports    = [VLESS_WS_PORT, VLESS_WS_PORT2, VLESS_WS_PORT3, VLESS_WS_PORT4, VLESS_WS_PORT5]
    ws_paths    = [VLESS_WS_PATH, VLESS_WS_PATH2, VLESS_WS_PATH3, VLESS_WS_PATH4, VLESS_WS_PATH5]
    ws_subs     = [VLESS_WS_SUBDOMAIN_1, VLESS_WS_SUBDOMAIN_2, VLESS_WS_SUBDOMAIN_3, VLESS_WS_SUBDOMAIN_4, VLESS_WS_SUBDOMAIN_5]
    r_ports     = [VLESS_REALITY_PORT, VLESS_REALITY_PORT2, VLESS_REALITY_PORT3, VLESS_REALITY_PORT4, VLESS_REALITY_PORT5]
    r_snis      = [REALITY_SNI_1, REALITY_SNI_2, REALITY_SNI_3, REALITY_SNI_4, REALITY_SNI_5]
    r_pubkeys   = [REALITY_PUBLIC_KEY, REALITY_PUBLIC_KEY2, REALITY_PUBLIC_KEY3, REALITY_PUBLIC_KEY4, REALITY_PUBLIC_KEY5]
    r_privkeys  = [REALITY_PRIVATE_KEY, REALITY_PRIVATE_KEY2, REALITY_PRIVATE_KEY3, REALITY_PRIVATE_KEY4, REALITY_PRIVATE_KEY5]
    r_shortids  = [REALITY_SHORT_ID, REALITY_SHORT_ID2, REALITY_SHORT_ID3, REALITY_SHORT_ID4, REALITY_SHORT_ID5]
    vm_ports    = [VMESS_WS_PORT, VMESS_WS_PORT2, VMESS_WS_PORT3]
    vm_paths    = [VMESS_WS_PATH, VMESS_WS_PATH2, VMESS_WS_PATH3]
    vm_subs     = [VMESS_WS_SUBDOMAIN_1, VMESS_WS_SUBDOMAIN_2, VMESS_WS_SUBDOMAIN_3]

    inbounds = [
        {"tag": "api", "listen": "127.0.0.1", "port": 10085,
         "protocol": "dokodemo-door", "settings": {"address": "127.0.0.1"}}
    ]
    for i in range(5):
        inbounds.append({
            "tag": f"vless-ws-{i+1}", "listen": "127.0.0.1", "port": ws_ports[i],
            "protocol": "vless",
            "settings": {"clients": vless_ws_clients[i], "decryption": "none"},
            "streamSettings": {
                "network": "ws",
                "wsSettings": {"path": ws_paths[i], "headers": {"Host": ws_subs[i]}},
                "sockopt": _sockopt()
            },
            "sniffing": {"enabled": True, "destOverride": ["http", "tls"]}
        })
    for i in range(5):
        inbounds.append({
            "tag": f"vless-reality-{i+1}", "listen": "0.0.0.0", "port": r_ports[i],
            "protocol": "vless",
            "settings": {"clients": reality_clients[i], "decryption": "none"},
            "streamSettings": {
                "network": "tcp", "security": "reality",
                "realitySettings": {
                    "show": False,
                    "dest": f"{r_snis[i]}:443",
                    "xver": 0,
                    "serverNames": [r_snis[i]],
                    "privateKey": r_privkeys[i],
                    "shortIds": [r_shortids[i]]
                },
                "sockopt": _sockopt(mark=True)
            },
            "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"], "routeOnly": False}
        })
    for i in range(3):
        inbounds.append({
            "tag": f"vmess-ws-{i+1}", "listen": "127.0.0.1", "port": vm_ports[i],
            "protocol": "vmess",
            "settings": {"clients": vmess_clients[i]},
            "streamSettings": {
                "network": "ws",
                "wsSettings": {"path": vm_paths[i], "headers": {"Host": vm_subs[i]}},
                "sockopt": _sockopt()
            },
            "sniffing": {"enabled": True, "destOverride": ["http", "tls"]}
        })
    inbounds.append({
        "tag": "shadowsocks", "listen": "0.0.0.0", "port": SS_PORT,
        "protocol": "shadowsocks",
        "settings": {"method": SS_CIPHER, "password": "placeholder_master_not_used", "clients": ss_clients, "network": "tcp,udp"},
        "streamSettings": {"sockopt": {"tcpFastOpen": True, "tcpNoDelay": True, "tcpKeepAliveInterval": 30}}
    })

    config = {
        "log": {"loglevel": "warning", "access": "/var/log/vpnctl/xray-access.log", "error": "/var/log/vpnctl/xray-error.log"},
        "api": {"tag": "api", "services": ["StatsService"]},
        "stats": {},
        "policy": {"levels": {"0": {"statsUserUplink": True, "statsUserDownlink": True}}, "system": {"statsInboundUplink": False, "statsInboundDownlink": False}},
        "inbounds": inbounds,
        "outbounds": [
            {"protocol": "freedom", "tag": "direct", "streamSettings": {"sockopt": {"tcpFastOpen": True}}},
            {"protocol": "blackhole", "tag": "blocked"}
        ],
        "routing": {
            "domainStrategy": "IPIfNonMatch",
            "rules": [
                {"type": "field", "inboundTag": ["api"], "outboundTag": "api"},
                {"type": "field", "ip": ["geoip:private"], "outboundTag": "blocked"}
            ]
        }
    }

    with open(f'{XRAY_DIR}/config.json', 'w') as f:
        json.dump(config, f, indent=2)
    reload_xray()
def _strip_protocol_suffix(email):
    m = re.match(r'^(.*?)(_vw\d+|_r\d+|_vm\d+|_ss|_g|_r1|_r2|_r3)$', email)
    return m.group(1) if m else email

def sync_traffic_usage():
    """
    Pull per-user traffic counters from Xray's StatsService and add the delta
    to bandwidth_used in the DB. Xray's `xray api statsquery -reset` returns
    the traffic accumulated since the last query and resets the counter to 0,
    so every value read here is added on top of what's already stored.
    Users whose bandwidth_limit is exceeded get suspended and the config is
    rebuilt so Xray immediately stops accepting their connections.
    """
    try:
        result = subprocess.run(
            ['/usr/local/bin/xray', 'api', 'statsquery',
             '--server=127.0.0.1:10085', '-reset'],
            capture_output=True, text=True, timeout=15
        )
        if result.returncode != 0:
            return
        data = json.loads(result.stdout or '{}')
    except Exception:
        return

    # Xray reports each metric as "user>>>email>>>traffic>>>uplink" / "...>>>downlink"
    deltas = {}
    stat_list = data.get('stat', [])
    # Handle both dict-style and list-style Xray API responses
    if isinstance(data, dict) and 'stat' not in data:
        # Try flat list format
        stat_list = data if isinstance(data, list) else []
    for stat in stat_list:
        name = stat.get('name', '')
        raw_val = stat.get('value', 0)
        # value may be string or int
        try:
            value = int(raw_val) if raw_val else 0
        except (TypeError, ValueError):
            value = 0
        if value <= 0:
            continue
        parts = name.split('>>>')
        if len(parts) == 4 and parts[0] == 'user':
            email = parts[1]
            base_user = _strip_protocol_suffix(email)
            deltas[base_user] = deltas.get(base_user, 0) + value

    if not deltas:
        return

    db = get_db()
    now = int(time.time())
    newly_suspended = []
    for username, delta in deltas.items():
        if delta <= 0:
            continue
        db.execute(
            'UPDATE users SET bandwidth_used = bandwidth_used + ? WHERE username = ?',
            (delta, username)
        )
        row = db.execute(
            'SELECT bandwidth_limit, bandwidth_used, status FROM users WHERE username = ?',
            (username,)
        ).fetchone()
        if row and row['bandwidth_limit'] > 0 and row['bandwidth_used'] >= row['bandwidth_limit'] and row['status'] == 'active':
            db.execute('UPDATE users SET status = ? WHERE username = ?', ('suspended', username))
            newly_suspended.append(username)
    db.commit()
    db.close()

    if newly_suspended:
        update_xray_config()
        for username in newly_suspended:
            tg_notify(f'🚫 حجم تمام شد، کاربر معلق شد: <b>{username}</b>')

ACCESS_LOG       = '/var/log/vpnctl/xray-access.log'
CONN_STATE_FILE  = '/var/log/vpnctl/.connections-sync-state'
CONN_IDLE_TIMEOUT = 180  # seconds of silence before a session counts as disconnected

# Matches xray access-log lines and pulls the client IP + "email:" user tag;
# tolerant of the optional "from" prefix that varies across xray-core versions.
_ACCESS_LINE_RE = re.compile(
    r'^\S+\s+\S+\s+(?:from\s+)?\[?([0-9a-fA-F:.]+)\]?:\d+\s+accepted\b[^\n]*?email:\s*(\S+)\s*$'
)

def sync_connections():
    """
    Fixes the panel's "اتصالات" (connections) page never showing client IPs.

    Two things were wrong:
    1. nginx was reverse-proxying the websocket inbounds without an
       X-Forwarded-For header, so Xray only ever saw nginx's own loopback
       address as the "source" of every connection (now fixed in the nginx
       config — Xray's ws transport reads X-Forwarded-For to learn the real
       client IP).
    2. Nothing ever read xray-access.log and wrote into the `connections`
       table or users.last_ip/last_seen — those columns just sat empty.

    This tails the access log (using a saved byte offset so it's cheap to run
    every minute), maps each "accepted ... email: <email>" line back to a
    username + IP, and:
      - updates users.last_seen / users.last_ip
      - keeps one "open" row per user in `connections` (closing/reopening it
        when the IP changes) since Xray logs new connections but never logs
        disconnects — sessions with no fresh log lines for CONN_IDLE_TIMEOUT
        seconds are closed automatically.
    """
    if not os.path.exists(ACCESS_LOG):
        return

    try:
        st = os.stat(ACCESS_LOG)
    except OSError:
        return

    offset, saved_inode = 0, None
    if os.path.exists(CONN_STATE_FILE):
        try:
            with open(CONN_STATE_FILE) as f:
                saved = json.load(f)
            offset = saved.get('offset', 0)
            saved_inode = saved.get('inode')
        except Exception:
            offset = 0

    # Log rotated/truncated/service restarted -> read from the top again
    if saved_inode != st.st_ino or st.st_size < offset:
        offset = 0

    latest_ip_for_user = {}
    try:
        with open(ACCESS_LOG, 'r', errors='ignore') as f:
            f.seek(offset)
            for line in f:
                m = _ACCESS_LINE_RE.match(line.strip())
                if not m:
                    continue
                ip, email = m.group(1), m.group(2)
                username = _strip_protocol_suffix(email)
                latest_ip_for_user[username] = ip
            new_offset = f.tell()
    except Exception:
        return

    try:
        with open(CONN_STATE_FILE, 'w') as f:
            json.dump({'offset': new_offset, 'inode': st.st_ino}, f)
    except Exception:
        pass

    now = int(time.time())
    db = get_db()

    for username, ip in latest_ip_for_user.items():
        db.execute('UPDATE users SET last_seen = ?, last_ip = ? WHERE username = ?', (now, ip, username))
        open_row = db.execute(
            "SELECT id, ip FROM connections WHERE username = ? AND disconnected_at = 0 "
            "ORDER BY connected_at DESC LIMIT 1",
            (username,)
        ).fetchone()
        if open_row and open_row['ip'] == ip:
            db.execute('UPDATE connections SET last_activity = ? WHERE id = ?', (now, open_row['id']))
        else:
            if open_row:
                db.execute('UPDATE connections SET disconnected_at = ? WHERE id = ?', (now, open_row['id']))
            db.execute(
                'INSERT INTO connections (username, connected_at, last_activity, ip) VALUES (?,?,?,?)',
                (username, now, now, ip)
            )

    # Close sessions that have gone quiet — xray never logs a disconnect event,
    # so a timeout is the only practical way to know a session ended.
    stale_cutoff = now - CONN_IDLE_TIMEOUT
    stale_rows = db.execute(
        'SELECT id, last_activity FROM connections WHERE disconnected_at = 0 AND last_activity < ?',
        (stale_cutoff,)
    ).fetchall()
    for r in stale_rows:
        db.execute('UPDATE connections SET disconnected_at = ? WHERE id = ?', (r['last_activity'], r['id']))

    db.commit()
    db.close()

def get_server_ip():
    try:
        import urllib.request
        return urllib.request.urlopen('https://api.ipify.org', timeout=5).read().decode().strip()
    except:
        return VPN_DOMAIN

def get_country_flag(ip):
    """Return emoji flag based on IP geolocation."""
    try:
        import urllib.request
        data = json.loads(urllib.request.urlopen(f'https://ipapi.co/{ip}/json/', timeout=5).read())
        cc = data.get('country_code', '').upper()
        if len(cc) == 2:
            flag = chr(0x1F1E6 + ord(cc[0]) - ord('A')) + chr(0x1F1E6 + ord(cc[1]) - ord('A'))
            country = data.get('country_name', cc)
            return flag, country, cc
    except:
        pass
    return '🌐', 'Unknown', 'XX'

_server_flag_cache = None
def get_server_flag():
    """Return (flag, country, cc) for this server's public IP. Cached after first call."""
    global _server_flag_cache
    if _server_flag_cache is not None:
        return _server_flag_cache
    try:
        ip = get_server_ip()
        _server_flag_cache = get_country_flag(ip)
    except Exception:
        _server_flag_cache = ('🌐', 'Unknown', 'XX')
    return _server_flag_cache

def _make_suffix(days_left, bw_remaining):
    """Build the suffix shown after username in link name, e.g. ' | 30d | 9.98GB'"""
    parts = []
    if days_left is not None:
        parts.append(f"{days_left}d")
    if bw_remaining is not None:
        gb = bw_remaining / (1024 ** 3)
        parts.append(f"{gb:.2f}GB")
    else:
        parts.append("∞GB")
    return (" | " + " | ".join(parts)) if parts else ""

def make_vless_ws_link(user_row, inbound=1, days_left=None, bw_remaining=None):
    u = dict(user_row) if not isinstance(user_row, dict) else user_row
    uid = u.get(f'uuid_vless_ws{inbound}')
    if not uid:
        return None
    ws_paths = [VLESS_WS_PATH, VLESS_WS_PATH2, VLESS_WS_PATH3, VLESS_WS_PATH4, VLESS_WS_PATH5]
    ws_subs  = [VLESS_WS_SUBDOMAIN_1, VLESS_WS_SUBDOMAIN_2, VLESS_WS_SUBDOMAIN_3, VLESS_WS_SUBDOMAIN_4, VLESS_WS_SUBDOMAIN_5]
    path = ws_paths[inbound - 1] if 1 <= inbound <= 5 else VLESS_WS_PATH
    host = ws_subs[inbound - 1] if 1 <= inbound <= 5 else VLESS_WS_SUBDOMAIN_1
    flag, country, cc = get_server_flag()
    suffix = _make_suffix(days_left, bw_remaining)
    ps = f"{flag} RevNet | {u['username']}{suffix}"
    from urllib.parse import urlencode
    query = urlencode({
        "type": "ws", "security": "tls",
        "host": host, "path": path,
        "sni": host, "fp": "chrome", "alpn": "h2,http/1.1",
    })
    return f"vless://{uid}@{host}:443?{query}#{quote(ps, safe='')}"

def make_vmess_ws_link(user_row, inbound=1, days_left=None, bw_remaining=None):
    u = dict(user_row) if not isinstance(user_row, dict) else user_row
    uid = u.get(f'uuid_vmess{inbound}')
    if not uid:
        return None
    vm_paths = [VMESS_WS_PATH, VMESS_WS_PATH2, VMESS_WS_PATH3]
    vm_subs  = [VMESS_WS_SUBDOMAIN_1, VMESS_WS_SUBDOMAIN_2, VMESS_WS_SUBDOMAIN_3]
    path = vm_paths[inbound - 1] if 1 <= inbound <= 3 else VMESS_WS_PATH
    host = vm_subs[inbound - 1] if 1 <= inbound <= 3 else VMESS_WS_SUBDOMAIN_1
    flag, country, cc = get_server_flag()
    suffix = _make_suffix(days_left, bw_remaining)
    ps = f"{flag} RevNet | {u['username']}{suffix}"
    config = {
        "v": "2", "ps": ps, "add": host, "port": "443",
        "id": uid, "aid": "0", "scy": "auto",
        "net": "ws", "type": "none", "host": host,
        "path": path, "tls": "tls", "sni": host,
        "fp": "chrome", "alpn": "h2,http/1.1"
    }
    import json as _json
    return "vmess://" + base64.b64encode(_json.dumps(config, separators=(',', ':')).encode()).decode()

def make_reality_link(user_row, inbound=1, days_left=None, bw_remaining=None):
    u = dict(user_row) if not isinstance(user_row, dict) else user_row
    uid = u.get(f'uuid_reality{inbound}')
    port_map = {1: VLESS_REALITY_PORT, 2: VLESS_REALITY_PORT2, 3: VLESS_REALITY_PORT3, 4: VLESS_REALITY_PORT4, 5: VLESS_REALITY_PORT5}
    pbk_map  = {1: REALITY_PUBLIC_KEY, 2: REALITY_PUBLIC_KEY2, 3: REALITY_PUBLIC_KEY3, 4: REALITY_PUBLIC_KEY4, 5: REALITY_PUBLIC_KEY5}
    sid_map  = {1: REALITY_SHORT_ID,   2: REALITY_SHORT_ID2,   3: REALITY_SHORT_ID3,   4: REALITY_SHORT_ID4,   5: REALITY_SHORT_ID5}
    sni_map  = {1: REALITY_SNI_1,      2: REALITY_SNI_2,       3: REALITY_SNI_3,       4: REALITY_SNI_4,       5: REALITY_SNI_5}
    r_subs   = {1: REALITY_SUBDOMAIN_A, 2: REALITY_SUBDOMAIN_B, 3: REALITY_SUBDOMAIN_C, 4: REALITY_SUBDOMAIN_D, 5: REALITY_SUBDOMAIN_E}
    port = port_map.get(inbound, VLESS_REALITY_PORT)
    pbk  = pbk_map.get(inbound, REALITY_PUBLIC_KEY)
    sid  = sid_map.get(inbound, REALITY_SHORT_ID)
    sni  = sni_map.get(inbound, REALITY_SNI_1)
    host = r_subs.get(inbound, REALITY_IP_DOMAIN) or REALITY_IP_DOMAIN or VPN_DOMAIN
    if not uid:
        return None
    flag, country, cc = get_server_flag()
    suffix = _make_suffix(days_left, bw_remaining)
    ps = f"{flag} RevNet | {u['username']}{suffix}"
    from urllib.parse import urlencode
    query = urlencode({
        "type": "tcp", "security": "reality",
        "flow": "xtls-rprx-vision",
        "sni": sni, "fp": "chrome",
        "pbk": pbk, "sid": sid,
    })
    return f"vless://{uid}@{host}:{port}?{query}#{quote(ps, safe='')}"

def make_ss_link(user_row, days_left=None, bw_remaining=None):
    u = dict(user_row) if not isinstance(user_row, dict) else user_row
    ss_pass = u.get('ss_password') or u.get('uuid_ss1')
    if not ss_pass:
        return None
    flag, country, cc = get_server_flag()
    suffix = _make_suffix(days_left, bw_remaining)
    ps = f"{flag} RevNet | {u['username']}{suffix}"
    from urllib.parse import quote
    userinfo = base64.b64encode(f"{SS_CIPHER}:{ss_pass}".encode()).decode()
    host = SS_SUBDOMAIN or VPN_DOMAIN
    return f"ss://{userinfo}@{host}:{SS_PORT}#{quote(ps, safe='')}"

def generate_subscription(username):
    db = get_db()
    u_row = db.execute('SELECT * FROM users WHERE username = ?', (username,)).fetchone()
    db.close()
    if not u_row:
        return None

    u = dict(u_row)
    now      = int(time.time())
    exp      = u['expires_at']
    bw_limit = u['bandwidth_limit']
    bw_used  = u['bandwidth_used']
    days_left = max(0, (exp - now) // 86400)
    bw_rem = max(0, bw_limit - bw_used) if bw_limit > 0 else None

    enabled = set((u.get('protocols_enabled') or '').split(','))
    lines = []
    for i in range(1, 6):
        key = f'vless-reality-{i}'
        if key in enabled or not enabled:
            lnk = make_reality_link(u, i, days_left=days_left, bw_remaining=bw_rem)
            if lnk: lines.append(lnk)
    for i in range(1, 6):
        key = f'vless-ws-{i}'
        if key in enabled or not enabled:
            lnk = make_vless_ws_link(u, i, days_left=days_left, bw_remaining=bw_rem)
            if lnk: lines.append(lnk)
    for i in range(1, 4):
        key = f'vmess-ws-{i}'
        if key in enabled or not enabled:
            lnk = make_vmess_ws_link(u, i, days_left=days_left, bw_remaining=bw_rem)
            if lnk: lines.append(lnk)
    if 'shadowsocks' in enabled or not enabled:
        lnk = make_ss_link(u, days_left=days_left, bw_remaining=bw_rem)
        if lnk: lines.append(lnk)

    sub_content = '\n'.join(lines)
    return sub_content, exp, bw_limit, bw_used, days_left

def login_required(f):
    @wraps(f)
    def decorated(*args, **kwargs):
        if not session.get('admin'):
            return redirect(url_for('login'))
        if time.time() - session.get('login_time', 0) > 28800:
            session.clear()
            return redirect(url_for('login'))
        return f(*args, **kwargs)
    return decorated

# ── HTML templates ────────────────────────────────────────────────────────────

BASE_HTML = '''<!DOCTYPE html>
<html lang="fa" dir="rtl">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>RevNet — Proxy Management</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<style>
:root{
  --bg:#060810;
  --surface:#0b0f1a;
  --surface2:#111827;
  --surface3:#1a2235;
  --border:#1e2d45;
  --border2:#243452;
  --text:#e8edf5;
  --text2:#8da0bc;
  --text3:#4a6080;
  --accent:#1d6ef5;
  --accent2:#4d8fff;
  --accent-glow:rgba(29,110,245,.2);
  --accent-bg:rgba(29,110,245,.1);
  --green:#10d9a0;
  --green-bg:rgba(16,217,160,.1);
  --red:#f04f5a;
  --red-bg:rgba(240,79,90,.1);
  --yellow:#f5a623;
  --yellow-bg:rgba(245,166,35,.1);
  --cyan:#38c4f8;
  --radius:14px;
  --radius-sm:9px;
  --radius-xs:7px;
  --sidebar-w:228px;
}
*{box-sizing:border-box;margin:0;padding:0}
html{scroll-behavior:smooth}
body{background:var(--bg);color:var(--text);font-family:'Inter',system-ui,sans-serif;font-size:14px;line-height:1.6;-webkit-font-smoothing:antialiased}
a{color:inherit;text-decoration:none}

/* ── CARD ── */
.card{background:var(--surface);border:1px solid var(--border);border-radius:var(--radius)}
.card-glow{box-shadow:0 0 0 1px var(--accent-glow),0 4px 32px rgba(0,0,0,.5)}

/* ── BUTTONS ── */
.btn{display:inline-flex;align-items:center;gap:6px;padding:8px 16px;border-radius:var(--radius-xs);font-size:13px;font-weight:500;cursor:pointer;border:1px solid var(--border2);background:var(--surface2);color:var(--text);transition:all .15s ease;white-space:nowrap;line-height:1}
.btn:hover{background:var(--surface3);border-color:var(--accent);color:var(--text);transform:translateY(-1px)}
.btn:active{transform:translateY(0)}
.btn-primary{background:linear-gradient(135deg,#1d6ef5,#0d52cc);border-color:#1d6ef5;color:#fff;box-shadow:0 2px 16px rgba(29,110,245,.35)}
.btn-primary:hover{background:linear-gradient(135deg,#3d84ff,#1d6ef5);border-color:#4d8fff;box-shadow:0 4px 20px rgba(29,110,245,.5)}
.btn-danger{background:var(--red-bg);border-color:rgba(240,79,90,.3);color:var(--red)}
.btn-danger:hover{background:var(--red);border-color:var(--red);color:#fff}
.btn-sm{padding:4px 10px;font-size:12px;border-radius:var(--radius-xs)}
.btn-ghost{background:transparent;border-color:transparent;color:var(--text2)}
.btn-ghost:hover{background:var(--surface2);color:var(--text);border-color:var(--border)}
.btn-icon{padding:7px;border-radius:var(--radius-xs)}

/* ── INPUTS ── */
.inp{background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);padding:9px 13px;color:var(--text);width:100%;font-size:13px;font-family:inherit;transition:all .15s}
.inp:focus{outline:none;border-color:var(--accent);background:var(--surface3);box-shadow:0 0 0 3px var(--accent-glow)}
.inp::placeholder{color:var(--text3)}
select.inp{cursor:pointer}

/* ── BADGES ── */
.badge{display:inline-flex;align-items:center;gap:5px;padding:3px 10px;border-radius:20px;font-size:11px;font-weight:600;letter-spacing:.02em}
.badge-green{background:var(--green-bg);color:var(--green);border:1px solid rgba(16,217,160,.2)}
.badge-red{background:var(--red-bg);color:var(--red);border:1px solid rgba(240,79,90,.2)}
.badge-yellow{background:var(--yellow-bg);color:var(--yellow);border:1px solid rgba(245,166,35,.2)}
.badge-gray{background:var(--surface3);color:var(--text3);border:1px solid var(--border2)}
.badge-accent{background:var(--accent-bg);color:var(--accent2);border:1px solid rgba(29,110,245,.25)}

/* ── TABLE ── */
table{width:100%;border-collapse:collapse;font-size:13px}
th{text-align:right;padding:10px 16px;color:var(--text3);font-weight:500;font-size:11px;text-transform:uppercase;letter-spacing:.06em;white-space:nowrap;border-bottom:1px solid var(--border)}
td{padding:13px 16px;border-bottom:1px solid var(--border);vertical-align:middle}
tr:last-child td{border-bottom:none}
tbody tr{transition:background .1s}
tbody tr:hover td{background:var(--surface2)}

/* ── MODAL ── */
.modal-bg{position:fixed;inset:0;background:rgba(0,0,0,.85);backdrop-filter:blur(8px);display:flex;align-items:center;justify-content:center;z-index:50;padding:16px}

/* ── SIDEBAR ── */
.sidebar-link{display:flex;align-items:center;gap:10px;padding:9px 14px;border-radius:var(--radius-xs);color:var(--text3);font-size:13px;font-weight:500;transition:all .15s;position:relative}
.sidebar-link:hover{background:var(--surface2);color:var(--text2)}
.sidebar-link.active{background:var(--accent-bg);color:var(--accent2);border:1px solid rgba(29,110,245,.2)}
.sidebar-link svg{flex-shrink:0}
.sidebar-link.active::before{content:'';position:absolute;right:0;top:50%;transform:translateY(-50%);width:3px;height:18px;background:var(--accent);border-radius:3px 0 0 3px}

/* ── NAV TOGGLE ── */
.nav-toggle{display:none;background:none;border:none;color:var(--text);font-size:22px;cursor:pointer;padding:4px 8px}

/* ── STAT CARDS ── */
.stat-card{padding:22px 24px;position:relative;overflow:hidden}
.stat-card::after{content:'';position:absolute;top:-30px;left:-30px;width:120px;height:120px;border-radius:50%;background:var(--accent-glow);filter:blur(40px);pointer-events:none}
.stat-label{font-size:11px;color:var(--text3);font-weight:600;text-transform:uppercase;letter-spacing:.07em;margin-bottom:10px}
.stat-value{font-size:32px;font-weight:800;letter-spacing:-.02em;line-height:1}
.stat-sub{font-size:12px;color:var(--text3);margin-top:6px}

/* ── CODE BLOCK ── */
.code-block{background:var(--bg);border:1px solid var(--border);border-radius:var(--radius-xs);padding:12px 16px;font-family:'Cascadia Code','Fira Code','JetBrains Mono',monospace;font-size:11.5px;word-break:break-all;color:var(--cyan);line-height:1.6}

/* ── SECTION HEADER ── */
.section-header{display:flex;align-items:center;justify-content:space-between;margin-bottom:24px;padding-bottom:16px;border-bottom:1px solid var(--border)}
.section-title{font-size:18px;font-weight:700;color:var(--text);letter-spacing:-.02em}
.section-sub{font-size:12px;color:var(--text3);margin-top:3px}

/* ── LOGO MARK ── */
.revnet-logo{display:flex;align-items:center;gap:10px}
.revnet-logo-icon{width:34px;height:34px;border-radius:9px;background:linear-gradient(135deg,#1d6ef5,#0a3fa8);display:flex;align-items:center;justify-content:center;box-shadow:0 2px 16px rgba(29,110,245,.45);flex-shrink:0}
.revnet-logo-text{font-size:16px;font-weight:800;color:var(--text);letter-spacing:-.04em}
.revnet-logo-sub{font-size:10px;color:var(--text3);font-weight:500;letter-spacing:.05em;text-transform:uppercase}

/* ── PROTOCOL PILL ── */
.proto-pill{display:inline-flex;align-items:center;gap:4px;padding:2px 8px;border-radius:20px;font-size:10px;font-weight:600;letter-spacing:.04em;text-transform:uppercase}
.proto-vmess{background:rgba(56,196,248,.1);color:var(--cyan);border:1px solid rgba(56,196,248,.2)}
.proto-vless{background:var(--accent-bg);color:var(--accent2);border:1px solid rgba(29,110,245,.25)}
.proto-reality{background:rgba(16,217,160,.08);color:var(--green);border:1px solid rgba(16,217,160,.2)}
.proto-grpc{background:rgba(245,166,35,.08);color:var(--yellow);border:1px solid rgba(245,166,35,.2)}
.proto-trojan{background:rgba(240,79,90,.08);color:var(--red);border:1px solid rgba(240,79,90,.2)}

/* ── NOTIFICATION TOAST ── */
#toast{position:fixed;bottom:28px;left:50%;transform:translateX(-50%) translateY(20px);background:var(--surface3);color:var(--text);padding:10px 22px;border-radius:var(--radius-sm);font-size:13px;z-index:9999;border:1px solid var(--border2);opacity:0;transition:all .3s ease;pointer-events:none;box-shadow:0 8px 32px rgba(0,0,0,.5)}
#toast.show{opacity:1;transform:translateX(-50%) translateY(0)}

@media(max-width:768px){
  .sidebar{position:fixed;top:0;right:-250px;height:100vh;z-index:100;transition:right .25s cubic-bezier(.4,0,.2,1);width:210px!important;border-radius:0}
  .sidebar.open{right:0;box-shadow:-12px 0 40px rgba(0,0,0,.8)}
  .nav-toggle{display:block}
  .topbar{display:flex!important}
  .main-wrap{flex-direction:column!important}
  .content-area{padding:16px!important}
  .stat-grid{grid-template-columns:repeat(2,1fr)!important}
  table{display:block;overflow-x:auto;-webkit-overflow-scrolling:touch}
  .modal-bg .card{width:100%!important;max-width:400px}
  .overlay{display:none;position:fixed;inset:0;background:rgba(0,0,0,.6);z-index:99;backdrop-filter:blur(2px)}
  .overlay.show{display:block}
  .action-btns{flex-wrap:wrap;gap:4px}
  .hide-mobile{display:none!important}
  .section-header{flex-direction:column;align-items:flex-start;gap:12px}
}

/* ── SCROLLBAR ── */
::-webkit-scrollbar{width:5px;height:5px}
::-webkit-scrollbar-track{background:transparent}
::-webkit-scrollbar-thumb{background:var(--border2);border-radius:10px}
::-webkit-scrollbar-thumb:hover{background:var(--text3)}
</style>
</head>
<body>
'''

LAYOUT = BASE_HTML + '''
<div class="overlay" id="overlay" onclick="closeSidebar()"></div>
<div style="display:flex;flex-direction:column;min-height:100vh" class="main-wrap">

<!-- mobile topbar -->
<div class="topbar" style="display:none;background:var(--surface);border-bottom:1px solid var(--border);padding:10px 16px;align-items:center;gap:12px;position:sticky;top:0;z-index:50">
  <button class="nav-toggle" onclick="toggleSidebar()">&#9776;</button>
  <div class="revnet-logo">
    <div class="revnet-logo-icon">
      <svg width="18" height="18" viewBox="0 0 24 24" fill="none"><circle cx="12" cy="12" r="10" stroke="white" stroke-opacity=".25" stroke-width="1"/><path d="M12 2 L20 7 L20 17 L12 22 L4 17 L4 7 Z" fill="white" fill-opacity=".15"/><path d="M8 12 L11 15 L16 9" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>
    </div>
    <span style="font-size:15px;font-weight:800;letter-spacing:-.03em">RevNet</span>
  </div>
</div>

<div style="display:flex;flex:1">
<!-- sidebar -->
<div class="sidebar card" style="width:var(--sidebar-w);border-radius:0;border-top:none;border-bottom:none;border-right:none;padding:18px 12px;flex-shrink:0;display:flex;flex-direction:column;gap:2px">

  <!-- Logo -->
  <div style="padding:8px 10px;margin-bottom:20px">
    <div class="revnet-logo">
      <div class="revnet-logo-icon">
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none"><circle cx="12" cy="12" r="10" stroke="white" stroke-opacity=".25" stroke-width="1"/><path d="M12 2 L20 7 L20 17 L12 22 L4 17 L4 7 Z" fill="white" fill-opacity=".15"/><path d="M8 12 L11 15 L16 9" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>
      </div>
      <div>
        <div class="revnet-logo-text">RevNet</div>
        <div class="revnet-logo-sub">Proxy Manager</div>
      </div>
    </div>
  </div>

  <!-- Nav items -->
  <div style="font-size:10px;font-weight:600;color:var(--text3);letter-spacing:.08em;text-transform:uppercase;padding:4px 14px;margin-bottom:4px">منو</div>

  <a href="/dashboard" class="sidebar-link {{act_dash}}">
    <svg width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/></svg>
    داشبورد
  </a>
  <a href="/users" class="sidebar-link {{act_users}}">
    <svg width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
    کاربران
  </a>
  <a href="/connections" class="sidebar-link {{act_conn}}">
    <svg width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M20.2 20.2a9 9 0 1 0-12.73 0"/><path d="M16.95 16.95a5 5 0 1 0-7.07 0"/></svg>
    اتصالات
  </a>

  <div style="font-size:10px;font-weight:600;color:var(--text3);letter-spacing:.08em;text-transform:uppercase;padding:4px 14px;margin:10px 0 4px">سیستم</div>

  <a href="/logs" class="sidebar-link {{act_logs}}">
    <svg width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/><line x1="16" y1="13" x2="8" y2="13"/><line x1="16" y1="17" x2="8" y2="17"/></svg>
    لاگ‌ها
  </a>
  <a href="/settings" class="sidebar-link {{act_sets}}">
    <svg width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
    تنظیمات
  </a>

  <div style="flex:1"></div>
  <div style="height:1px;background:var(--border);margin:8px 0"></div>
  <a href="/logout" class="sidebar-link" style="color:var(--red)">
    <svg width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><polyline points="16 17 21 12 16 7"/><line x1="21" y1="12" x2="9" y2="12"/></svg>
    خروج
  </a>
</div>

<!-- main content -->
<div class="content-area" style="flex:1;padding:28px 32px;overflow:auto;min-width:0">
{{content}}
</div>
</div>
</div>
<div id="toast"></div>
<script>
function toggleSidebar(){
  document.querySelector('.sidebar').classList.toggle('open');
  document.getElementById('overlay').classList.toggle('show');
}
function closeSidebar(){
  document.querySelector('.sidebar').classList.remove('open');
  document.getElementById('overlay').classList.remove('show');
}
function copyText(text){
  navigator.clipboard.writeText(text).then(()=>{
    showToast('کپی شد ✓');
  }).catch(()=>{
    // fallback
    const ta=document.createElement('textarea');
    ta.value=text;ta.style.position='fixed';ta.style.opacity='0';
    document.body.appendChild(ta);ta.select();document.execCommand('copy');
    document.body.removeChild(ta);showToast('کپی شد ✓');
  });
}
function showToast(msg, duration=2000){
  const t=document.getElementById('toast');
  t.textContent=msg;t.classList.add('show');
  setTimeout(()=>t.classList.remove('show'),duration);
}
</script>
</body></html>
'''

LOGIN_HTML = BASE_HTML + '''
<style>
.login-wrap{display:flex;align-items:center;justify-content:center;min-height:100vh;padding:20px;background:radial-gradient(ellipse at 50% 0%,rgba(29,110,245,.12) 0%,transparent 60%)}
.login-card{width:100%;max-width:380px;padding:44px 38px}
.shield-svg{display:block;margin:0 auto 26px}
.login-title{text-align:center;font-size:24px;font-weight:800;margin-bottom:4px;letter-spacing:-.03em}
.login-sub{text-align:center;font-size:13px;color:var(--text3);margin-bottom:34px}
.form-label{font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px}
.form-group{margin-bottom:16px}
.totp-input{letter-spacing:8px;text-align:center;font-size:22px;font-weight:700;font-family:monospace}
.error-box{background:var(--red-bg);color:var(--red);padding:11px 14px;border-radius:var(--radius-sm);font-size:13px;margin-bottom:18px;border:1px solid rgba(240,79,90,.25)}
.totp-section{border:1px solid var(--border);border-radius:var(--radius-sm);padding:16px;margin-bottom:20px;display:none}
.totp-section.visible{display:block}
.totp-hint{font-size:11px;color:var(--text3);text-align:center;margin-top:8px}
</style>
<div class="login-wrap">
<div class="card login-card" style="box-shadow:0 0 0 1px var(--border2),0 24px 64px rgba(0,0,0,.6)">
  <!-- RevNet Shield Logo -->
  <svg class="shield-svg" width="56" height="56" viewBox="0 0 56 56" fill="none" xmlns="http://www.w3.org/2000/svg">
    <defs>
      <linearGradient id="bg1" x1="0" y1="0" x2="56" y2="56" gradientUnits="userSpaceOnUse">
        <stop offset="0%" stop-color="#1d6ef5"/>
        <stop offset="100%" stop-color="#0a3fa8"/>
      </linearGradient>
      <linearGradient id="ring1" x1="0" y1="0" x2="56" y2="56" gradientUnits="userSpaceOnUse">
        <stop offset="0%" stop-color="#4d8fff"/>
        <stop offset="100%" stop-color="#1d6ef5"/>
      </linearGradient>
    </defs>
    <rect width="56" height="56" rx="16" fill="url(#bg1)" opacity=".15"/>
    <rect width="56" height="56" rx="16" fill="none" stroke="url(#ring1)" stroke-opacity=".4" stroke-width="1"/>
    <path d="M28 8 L44 15 L44 32 C44 41 36.4 49 28 52 C19.6 49 12 41 12 32 L12 15 Z" fill="url(#bg1)" opacity=".9"/>
    <path d="M21 28 L26 33 L35 22" stroke="white" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
  </svg>

  <div class="login-title">RevNet</div>
  <div class="login-sub">پنل مدیریت پروکسی</div>

  {% if error %}<div class="error-box">{{ error }}</div>{% endif %}

  <form method="post" id="loginForm">
    <div class="form-group">
      <label class="form-label">نام کاربری</label>
      <input name="username" class="inp" placeholder="نام کاربری" autocomplete="username" autofocus>
    </div>
    <div class="form-group">
      <label class="form-label">رمز عبور</label>
      <input name="password" type="password" class="inp" placeholder="••••••••" autocomplete="current-password">
    </div>

    <div class="totp-section" id="totpSection">
      <label class="form-label" style="text-align:center;display:block;margin-bottom:10px">کد Google Authenticator</label>
      <input name="totp" class="inp totp-input" placeholder="000000" maxlength="6" id="totpInput" autocomplete="one-time-code">
      <div class="totp-hint">کد ۶ رقمی از اپ Authenticator خود وارد کنید</div>
    </div>

    <input type="hidden" name="show_totp" id="showTotp" value="{{ show_totp }}">
    <button type="submit" class="btn btn-primary" style="width:100%;justify-content:center;padding:12px;font-size:14px;margin-top:6px">
      ورود به پنل
    </button>
  </form>
</div>
</div>
<script>
const showTotp = document.getElementById('showTotp').value;
if(showTotp === '1'){
  document.getElementById('totpSection').classList.add('visible');
}
</script>
</body></html>
'''

def render_layout(content, act_dash='', act_users='', act_conn='', act_sets='', act_logs=''):
    return render_template_string(
        LAYOUT
        .replace('{{act_dash}}', act_dash)
        .replace('{{act_users}}', act_users)
        .replace('{{act_conn}}', act_conn)
        .replace('{{act_sets}}', act_sets)
        .replace('{{act_logs}}', act_logs)
        .replace('{{content}}', content)
    )

# ── routes ────────────────────────────────────────────────────────────────────

@app.route('/login', methods=['GET', 'POST'])
def login():
    if session.get('admin'):
        return redirect(url_for('dashboard'))
    error = None
    show_totp = '0'
    if request.method == 'POST':
        uname = request.form.get('username', '').strip()
        pwd = request.form.get('password', '')
        totp_code = request.form.get('totp', '').strip()
        db = get_db()
        admin = db.execute('SELECT * FROM admin WHERE username = ?', (uname,)).fetchone()
        db.close()
        if not admin:
            time.sleep(1)
            error = 'نام کاربری یا رمز عبور اشتباه است'
        elif not bcrypt.checkpw(pwd.encode(), admin['password_hash'].encode()):
            time.sleep(1)
            error = 'نام کاربری یا رمز عبور اشتباه است'
        else:
            totp_on = admin['totp_enabled']
            if totp_on:
                show_totp = '1'
                if not totp_code:
                    error = 'کد ۲FA را وارد کنید'
                elif not pyotp.TOTP(admin['totp_secret']).verify(totp_code, valid_window=1):
                    error = 'کد 2FA اشتباه است'
                else:
                    session.permanent = True
                    session['admin'] = uname
                    session['login_time'] = time.time()
                    return redirect(url_for('dashboard'))
            else:
                session.permanent = True
                session['admin'] = uname
                session['login_time'] = time.time()
                return redirect(url_for('dashboard'))
    else:
        try:
            db = get_db()
            admin = db.execute('SELECT totp_enabled FROM admin LIMIT 1').fetchone()
            db.close()
            if admin and admin['totp_enabled']:
                show_totp = '1'
        except:
            pass
    return render_template_string(LOGIN_HTML, error=error, show_totp=show_totp)

@app.route('/logout')
def logout():
    session.clear()
    return redirect(url_for('login'))

@app.route('/')
@login_required
def index():
    return redirect(url_for('dashboard'))

@app.route('/dashboard')
@login_required
def dashboard():
    db = get_db()
    now = int(time.time())
    total     = db.execute('SELECT COUNT(*) FROM users').fetchone()[0]
    active    = db.execute('SELECT COUNT(*) FROM users WHERE status="active" AND expires_at > ?', (now,)).fetchone()[0]
    expired   = db.execute('SELECT COUNT(*) FROM users WHERE expires_at <= ? OR status="expired"', (now,)).fetchone()[0]
    suspended = db.execute('SELECT COUNT(*) FROM users WHERE status="suspended"').fetchone()[0]
    recent    = db.execute('SELECT username, last_seen, last_ip FROM users ORDER BY last_seen DESC LIMIT 8').fetchall()
    db.close()

    flag, country, cc = get_server_flag()
    server_ip = get_server_ip()

    rows = ''
    for r in recent:
        last = time.strftime('%Y-%m-%d %H:%M', time.localtime(r['last_seen'])) if r['last_seen'] else '—'
        rows += f'<tr><td style="font-weight:500">{r["username"]}</td><td style="color:var(--text3)">{r["last_ip"] or "—"}</td><td style="color:var(--text3)">{last}</td></tr>'

    content = f'''
<div class="section-header">
  <div>
    <div class="section-title">داشبورد</div>
    <div class="section-sub">خلاصه وضعیت سرور</div>
  </div>
  <div style="background:var(--surface2);border:1px solid var(--border);border-radius:var(--radius-sm);padding:8px 14px;font-size:13px;display:flex;align-items:center;gap:8px">
    <span style="font-size:20px">{flag}</span>
    <div>
      <div style="font-weight:600;font-size:13px">{country}</div>
      <div style="font-size:11px;color:var(--text3)">{server_ip}</div>
    </div>
  </div>
</div>

<div class="stat-grid" style="display:grid;grid-template-columns:repeat(4,1fr);gap:14px;margin-bottom:28px">
  <div class="card stat-card">
    <div class="stat-label">فعال</div>
    <div class="stat-value" style="color:var(--green)">{active}</div>
    <div class="stat-sub">کاربر فعال</div>
  </div>
  <div class="card stat-card">
    <div class="stat-label">منقضی</div>
    <div class="stat-value" style="color:var(--red)">{expired}</div>
    <div class="stat-sub">نیاز به تمدید</div>
  </div>
  <div class="card stat-card">
    <div class="stat-label">معلق</div>
    <div class="stat-value" style="color:var(--yellow)">{suspended}</div>
    <div class="stat-sub">موقتاً غیرفعال</div>
  </div>
  <div class="card stat-card">
    <div class="stat-label">مجموع</div>
    <div class="stat-value">{total}</div>
    <div class="stat-sub">کل کاربران</div>
  </div>
</div>

<div class="card">
  <div style="padding:16px 20px;border-bottom:1px solid var(--border);font-weight:600;font-size:14px">آخرین فعالیت‌ها</div>
  <table>
    <thead><tr><th>کاربر</th><th>آخرین IP</th><th>آخرین اتصال</th></tr></thead>
    <tbody>{rows if rows else '<tr><td colspan="3" style="text-align:center;color:var(--text3);padding:24px">هنوز کاربری وجود ندارد</td></tr>'}</tbody>
  </table>
</div>
'''
    return render_layout(content, act_dash='active')

@app.route('/users')
@login_required
def users():
    db = get_db()
    now = int(time.time())
    all_users = db.execute('SELECT * FROM users ORDER BY created_at DESC').fetchall()
    db.close()
    rows = ''
    for u in all_users:
        days_left = max(0, (u['expires_at'] - now) // 86400)
        bw_gb = round(u['bandwidth_used'] / 1024 / 1024 / 1024, 2)
        bw_limit_gb = round(u['bandwidth_limit'] / 1024 / 1024 / 1024, 1) if u['bandwidth_limit'] else '∞'
        if u['status'] == 'suspended':
            badge = '<span class="badge badge-gray">معلق</span>'
        elif u['expires_at'] <= now:
            badge = '<span class="badge badge-red">منقضی</span>'
        elif days_left <= 3:
            badge = f'<span class="badge badge-yellow">⚠ {days_left} روز</span>'
        else:
            badge = f'<span class="badge badge-green">● {days_left} روز</span>'
        rows += f'''<tr>
          <td style="font-weight:600">{u["username"]}</td>
          <td>{badge}</td>
          <td style="color:var(--text3);font-size:12px">{bw_gb} GB / {bw_limit_gb} GB</td>
          <td style="color:var(--text3);font-size:12px">{u["max_users"]} کاربر</td>
          <td>
            <div class="action-btns" style="display:flex;gap:6px;flex-wrap:wrap">
              <a href="/user/configs/{u["username"]}" class="btn btn-sm">کانفیگ‌ها</a>
              <a href="/user/renew/{u["username"]}" class="btn btn-sm">تمدید</a>
              <a href="/user/toggle/{u["username"]}" class="btn btn-sm">تعلیق</a>
              <a href="/user/delete/{u["username"]}" class="btn btn-sm btn-danger" onclick="return confirm('آیا مطمئنید؟')">حذف</a>
            </div>
          </td>
        </tr>'''

    content = f'''
<div class="section-header">
  <div>
    <div class="section-title">کاربران</div>
    <div class="section-sub">مدیریت کاربران VPN</div>
  </div>
  <button class="btn btn-primary" onclick="document.getElementById('add-modal').style.display='flex'">
    <svg width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.5" viewBox="0 0 24 24"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>
    کاربر جدید
  </button>
</div>

<div class="card">
  <table>
    <thead><tr><th>کاربر</th><th>وضعیت</th><th>مصرف</th><th>همزمان</th><th>عملیات</th></tr></thead>
    <tbody>{rows if rows else '<tr><td colspan="5" style="text-align:center;color:var(--text3);padding:32px">کاربری ثبت نشده</td></tr>'}</tbody>
  </table>
</div>

<!-- add modal -->
<div id="add-modal" class="modal-bg" style="display:none">
  <div class="card" style="width:520px;padding:28px;max-height:90vh;overflow-y:auto">
    <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:22px">
      <div style="font-size:16px;font-weight:700">کاربر جدید</div>
      <button class="btn btn-ghost btn-sm" onclick="document.getElementById('add-modal').style.display='none'">✕</button>
    </div>
    <form method="post" action="/user/add">
      <div class="form-group" style="margin-bottom:14px">
        <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">نام کاربری</label>
        <input name="username" class="inp" placeholder="مثلاً: john_doe" required>
      </div>
      <div style="display:grid;grid-template-columns:1fr 1fr 1fr;gap:12px;margin-bottom:14px">
        <div>
          <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">مدت (روز)</label>
          <input name="days" type="number" value="30" min="1" class="inp" required>
        </div>
        <div>
          <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">حجم GB (0=∞)</label>
          <input name="bandwidth" type="number" value="0" min="0" class="inp">
        </div>
        <div>
          <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">کاربر همزمان</label>
          <input name="max_users" type="number" value="1" min="1" class="inp">
        </div>
      </div>
      <div style="margin-bottom:16px">
        <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:8px">پروتکل‌ها</label>
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px">
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-reality-1" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-reality">Reality #1</span> speedtest</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-reality-2" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-reality">Reality #2</span> cloudflare</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-reality-3" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-reality">Reality #3</span> jsdelivr</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-reality-4" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-reality">Reality #4</span> microsoft</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-reality-5" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-reality">Reality #5</span> mozilla</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-ws-1" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vless">VLESS WS #1</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-ws-2" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vless">VLESS WS #2</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-ws-3" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vless">VLESS WS #3</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-ws-4" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vless">VLESS WS #4</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vless-ws-5" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vless">VLESS WS #5</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vmess-ws-1" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vmess">VMess WS #1</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vmess-ws-2" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vmess">VMess WS #2</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="vmess-ws-3" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-vmess">VMess WS #3</span> TLS·443</span>
          </label>
          <label style="display:flex;align-items:center;gap:8px;padding:8px 10px;background:var(--surface2);border:1px solid var(--border2);border-radius:var(--radius-xs);cursor:pointer;font-size:12px">
            <input type="checkbox" name="protocols" value="shadowsocks" checked style="accent-color:var(--accent)">
            <span><span class="proto-pill proto-trojan">SS</span> chacha20·8388</span>
          </label>
        </div>
      </div>
      <div style="margin-bottom:20px">
        <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">یادداشت (اختیاری)</label>
        <input name="note" class="inp" placeholder="مثلاً: مشتری تهران">
      </div>
      <div style="display:flex;gap:10px">
        <button type="submit" class="btn btn-primary" style="flex:1;justify-content:center;padding:10px">ایجاد کاربر</button>
        <button type="button" class="btn" onclick="document.getElementById('add-modal').style.display='none'" style="padding:10px 16px">انصراف</button>
      </div>
    </form>
  </div>
</div>
'''
    return render_layout(content, act_users='active')

@app.route('/user/add', methods=['POST'])
@login_required
def user_add():
    import secrets as _secrets
    username  = request.form.get('username', '').strip().lower()
    days      = int(request.form.get('days', 30))
    bandwidth = int(request.form.get('bandwidth', 0)) * 1024 * 1024 * 1024
    max_users = max(1, int(request.form.get('max_users', 1)))
    note      = request.form.get('note', '').strip()[:100]
    proto_list = request.form.getlist('protocols')
    default_protos = 'vless-ws-1,vless-ws-2,vless-ws-3,vless-ws-4,vless-ws-5,vless-reality-1,vless-reality-2,vless-reality-3,vless-reality-4,vless-reality-5,vmess-ws-1,vmess-ws-2,vmess-ws-3,shadowsocks'
    protocols_enabled = ','.join(proto_list) if proto_list else default_protos
    if not username or not re.match(r'^[a-z0-9_-]+$', username):
        return redirect(url_for('users'))
    now     = int(time.time())
    expires = now + days * 86400
    uid_vless_ws1  = str(uuid.uuid4())
    uid_vless_ws2  = str(uuid.uuid4())
    uid_vless_ws3  = str(uuid.uuid4())
    uid_vless_ws4  = str(uuid.uuid4())
    uid_vless_ws5  = str(uuid.uuid4())
    uid_reality1   = str(uuid.uuid4())
    uid_reality2   = str(uuid.uuid4())
    uid_reality3   = str(uuid.uuid4())
    uid_reality4   = str(uuid.uuid4())
    uid_reality5   = str(uuid.uuid4())
    uid_vmess1     = str(uuid.uuid4())
    uid_vmess2     = str(uuid.uuid4())
    uid_vmess3     = str(uuid.uuid4())
    ss_password    = _secrets.token_urlsafe(24)
    try:
        db = get_db()
        db.execute(
            '''INSERT INTO users
               (username, created_at, expires_at, bandwidth_limit, max_users,
                uuid_vless_ws1, uuid_vless_ws2, uuid_vless_ws3, uuid_vless_ws4, uuid_vless_ws5,
                uuid_reality1, uuid_reality2, uuid_reality3, uuid_reality4, uuid_reality5,
                uuid_vmess1, uuid_vmess2, uuid_vmess3,
                ss_password, protocols_enabled, note)
               VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
            (username, now, expires, bandwidth, max_users,
             uid_vless_ws1, uid_vless_ws2, uid_vless_ws3, uid_vless_ws4, uid_vless_ws5,
             uid_reality1, uid_reality2, uid_reality3, uid_reality4, uid_reality5,
             uid_vmess1, uid_vmess2, uid_vmess3,
             ss_password, protocols_enabled, note)
        )
        db.commit()
        db.close()
        update_xray_config()
        tg_notify(f'✅ کاربر جدید: <b>{username}</b>\nانقضا: {days} روز\nحجم: {"∞" if not bandwidth else str(bandwidth//(1024**3))+"GB"}\nکاربران همزمان: {max_users}\nپروتکل‌ها: {protocols_enabled}')
    except Exception:
        import traceback; traceback.print_exc()
    return redirect(url_for('users'))

@app.route('/user/delete/<username>')
@login_required
def user_delete(username):
    try:
        db = get_db()
        db.execute('DELETE FROM users WHERE username = ?', (username,))
        db.execute('DELETE FROM tokens WHERE username = ?', (username,))
        db.commit()
        db.close()
        update_xray_config()
        tg_notify(f'🗑 کاربر حذف شد: <b>{username}</b>')
    except Exception:
        import traceback; traceback.print_exc()
    return redirect(url_for('users'))

@app.route('/user/toggle/<username>')
@login_required
def user_toggle(username):
    db = get_db()
    u = db.execute('SELECT status FROM users WHERE username = ?', (username,)).fetchone()
    if u:
        new_status = 'active' if u['status'] == 'suspended' else 'suspended'
        db.execute('UPDATE users SET status = ? WHERE username = ?', (new_status, username))
        db.commit()
    db.close()
    update_xray_config()
    return redirect(url_for('users'))

@app.route('/user/renew/<username>')
@login_required
def user_renew(username):
    db = get_db()
    now = int(time.time())
    u = db.execute('SELECT expires_at FROM users WHERE username = ?', (username,)).fetchone()
    if u:
        base = max(u['expires_at'], now)
        db.execute('UPDATE users SET expires_at = ?, status = "active" WHERE username = ?', (base + 30*86400, username))
        db.commit()
    db.close()
    update_xray_config()
    return redirect(url_for('users'))

@app.route('/user/configs/<username>')
@login_required
def user_configs(username):
    db = get_db()
    u = db.execute('SELECT * FROM users WHERE username = ?', (username,)).fetchone()
    db.close()
    if not u:
        abort(404)

    u = dict(u)
    now = int(time.time())
    days_left = max(0, (u['expires_at'] - now) // 86400)
    bw_gb = round(u['bandwidth_used'] / 1024 / 1024 / 1024, 2)
    bw_limit_gb = round(u['bandwidth_limit'] / 1024 / 1024 / 1024, 1) if u['bandwidth_limit'] else '∞'

    flag, country, cc = get_server_flag()

    def cfg_row(label, link, protocol_badge):
        return f'''
<div style="background:var(--bg);border:1px solid var(--border);border-radius:var(--radius-sm);padding:16px;margin-bottom:10px">
  <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">
    <div style="display:flex;align-items:center;gap:8px">
      <span style="font-size:20px">{flag}</span>
      <div>
        <div style="font-weight:600;font-size:13px">{label}</div>
        <div style="font-size:11px;color:var(--text3)">{country} · {protocol_badge}</div>
      </div>
    </div>
    <button class="btn btn-sm" onclick="copyText(`{link}`)">کپی</button>
  </div>
  <div class="code-block" style="font-size:11px">{link[:80]}...</div>
</div>'''

    enabled = set((u.get('protocols_enabled') or '').split(','))
    configs_html = ''
    for i in range(1, 6):
        if f'vless-reality-{i}' in enabled or not u.get('protocols_enabled'):
            lnk = make_reality_link(u, i)
            if lnk:
                configs_html += cfg_row(f'{username} — Reality #{i}', lnk, 'vless · tcp · reality · xtls-vision')
    for i in range(1, 6):
        if f'vless-ws-{i}' in enabled or not u.get('protocols_enabled'):
            lnk = make_vless_ws_link(u, i)
            if lnk:
                configs_html += cfg_row(f'{username} — VLESS WS #{i}', lnk, 'vless · ws · tls · 443')
    for i in range(1, 4):
        if f'vmess-ws-{i}' in enabled or not u.get('protocols_enabled'):
            lnk = make_vmess_ws_link(u, i)
            if lnk:
                configs_html += cfg_row(f'{username} — VMess WS #{i}', lnk, 'vmess · ws · tls · 443')
    if 'shadowsocks' in enabled or not u.get('protocols_enabled'):
        lnk = make_ss_link(u)
        if lnk:
            configs_html += cfg_row(f'{username} — Shadowsocks', lnk, f'shadowsocks · chacha20 · {SS_PORT}')

    token = secrets.token_urlsafe(32)
    now2 = int(time.time())
    db = get_db()
    db.execute('INSERT INTO tokens (username, token, created_at, expires_at) VALUES (?,?,?,?)',
               (username, token, now2, now2 + 30*86400))
    db.commit()
    db.close()
    sub_link = f'https://{PANEL_DOMAIN}/sub/{token}'

    content = f'''
<div style="margin-bottom:22px;display:flex;align-items:center;gap:12px">
  <a href="/users" class="btn btn-ghost btn-sm">← بازگشت</a>
  <div>
    <div class="section-title">{username}</div>
    <div class="section-sub">{flag} {country} · {days_left} روز مانده · {bw_gb}/{bw_limit_gb} GB</div>
  </div>
</div>

<div style="display:grid;grid-template-columns:1fr 1fr;gap:16px;margin-bottom:24px">
  <div class="card" style="padding:18px">
    <div class="stat-label">روزهای باقی‌مانده</div>
    <div style="font-size:24px;font-weight:700;color:var(--green)">{days_left} روز</div>
  </div>
  <div class="card" style="padding:18px">
    <div class="stat-label">مصرف حجم</div>
    <div style="font-size:24px;font-weight:700">{bw_gb} <span style="font-size:14px;color:var(--text3)">/ {bw_limit_gb} GB</span></div>
  </div>
</div>

<div class="card" style="padding:20px;margin-bottom:20px">
  <div style="font-size:14px;font-weight:600;margin-bottom:6px">لینک سابسکریپشن</div>
  <div style="font-size:12px;color:var(--text3);margin-bottom:12px">این لینک را در اپ‌های V2Ray وارد کنید تا به‌صورت خودکار آپدیت شود. حجم و تاریخ انقضا نمایش داده می‌شود.</div>
  <div class="code-block" style="margin-bottom:10px">{sub_link}</div>
  <div style="display:flex;gap:8px">
    <button class="btn btn-primary btn-sm" onclick="copyText('{sub_link}')">کپی لینک ساب</button>
    <a href="/user/sub_qr/{username}?token={token}" class="btn btn-sm">QR کد ساب</a>
  </div>
</div>

<div class="card" style="padding:20px">
  <div style="font-size:14px;font-weight:600;margin-bottom:16px">کانفیگ‌های جداگانه</div>
  {configs_html}
</div>
'''
    return render_layout(content, act_users='active')

@app.route('/sub/<token>')
def subscription(token):
    """Subscription endpoint — returns base64 configs with metadata headers."""
    db = get_db()
    t = db.execute('SELECT * FROM tokens WHERE token = ? AND expires_at > ?', (token, int(time.time()))).fetchone()
    if not t:
        db.close()
        abort(404)
    username = t['username']
    u = db.execute('SELECT * FROM users WHERE username = ?', (username,)).fetchone()
    db.close()

    if not u or u['status'] in ('suspended', 'expired') or u['expires_at'] <= int(time.time()):
        abort(403)

    content_raw, exp, bw_limit, bw_used, days_left = generate_subscription(username)
    # Standard base64 without line breaks — v2rayN/Clash/Hiddify all expect this
    content_b64 = base64.b64encode(content_raw.encode('utf-8')).decode('ascii').replace('\n', '')

    total_bytes = bw_limit if bw_limit > 0 else 10995116277760  # 10TB for unlimited
    resp = Response(content_b64, status=200, mimetype='text/plain; charset=utf-8')
    resp.headers['Subscription-Userinfo'] = f'upload=0; download={bw_used}; total={total_bytes}; expire={exp}'
    resp.headers['Profile-Update-Interval'] = '12'
    resp.headers['Content-Disposition'] = f'attachment; filename="{username}.txt"'
    resp.headers['Profile-Title'] = base64.b64encode(f'RevNet | {username} | {days_left}d'.encode()).decode()
    resp.headers['Support-Url'] = f'https://{PANEL_DOMAIN}'
    return resp

@app.route('/user/sub_qr/<username>')
@login_required
def sub_qr(username):
    token = request.args.get('token', '')
    sub_link = f'https://{PANEL_DOMAIN}/sub/{token}'
    img = qrcode.make(sub_link)
    buf = io.BytesIO()
    img.save(buf, format='PNG')
    buf.seek(0)
    b64 = base64.b64encode(buf.read()).decode()
    content = f'''
<div style="margin-bottom:20px;display:flex;align-items:center;gap:12px">
  <a href="/user/configs/{username}" class="btn btn-ghost btn-sm">← بازگشت</a>
  <div class="section-title">QR سابسکریپشن — {username}</div>
</div>
<div class="card" style="padding:28px;text-align:center;max-width:340px;margin:0 auto">
  <img src="data:image/png;base64,{b64}" style="width:220px;border-radius:8px;margin-bottom:16px">
  <div style="font-size:12px;color:var(--text3);margin-bottom:16px">این QR را با اپ V2Ray اسکن کنید</div>
  <button class="btn btn-primary" style="width:100%;justify-content:center" onclick="copyText('{sub_link}')">کپی لینک</button>
</div>
'''
    return render_layout(content, act_users='active')

@app.route('/connections')
@login_required
def connections():
    db = get_db()
    logs = db.execute('SELECT * FROM connections ORDER BY connected_at DESC LIMIT 100').fetchall()
    ubw_rows = db.execute('SELECT username, bandwidth_used FROM users').fetchall()
    db.close()
    # join with users to show bandwidth_used
    user_bw = {}
    try:
        for r in ubw_rows:
            user_bw[r['username']] = r['bandwidth_used']
    except Exception:
        pass
    rows = ''
    for l in logs:
        ct = time.strftime('%Y-%m-%d %H:%M', time.localtime(l['connected_at']))
        dt = time.strftime('%H:%M', time.localtime(l['disconnected_at'])) if l['disconnected_at'] else '<span class="badge badge-green">فعال</span>'
        bw_mb = round(user_bw.get(l['username'], 0) / 1024 / 1024, 1)
        rows += f'<tr><td style="font-weight:500">{l["username"]}</td><td style="color:var(--text3)">{l["ip"]}</td><td style="color:var(--text3)">{ct}</td><td>{dt}</td><td style="color:var(--text3)">{bw_mb} MB</td></tr>'
    content = f'''
<div class="section-header">
  <div>
    <div class="section-title">اتصالات</div>
    <div class="section-sub">تاریخچه اتصالات کاربران — بروزرسانی خودکار هر ۳۰ ثانیه</div>
  </div>
  <button class="btn btn-sm" onclick="location.reload()">↻ بروزرسانی</button>
</div>
<div class="card">
  <table>
    <thead><tr><th>کاربر</th><th>IP</th><th>اتصال</th><th>قطع</th><th>مصرف کل</th></tr></thead>
    <tbody>{rows if rows else '<tr><td colspan="5" style="text-align:center;color:var(--text3);padding:32px">هنوز اتصالی ثبت نشده</td></tr>'}</tbody>
  </table>
</div>
<script>setTimeout(()=>location.reload(),30000);</script>'''
    return render_layout(content, act_conn='active')

@app.route('/settings', methods=['GET', 'POST'])
@login_required
def settings():
    db = get_db()
    admin = db.execute('SELECT * FROM admin').fetchone()
    db.close()
    totp_secret = admin['totp_secret']
    totp_enabled = bool(admin['totp_enabled'])

    msg = None
    if request.method == 'POST':
        action = request.form.get('action')
        if action == 'enable_2fa':
            code = request.form.get('totp_code', '').strip()
            if pyotp.TOTP(totp_secret).verify(code, valid_window=1):
                db = get_db()
                db.execute('UPDATE admin SET totp_enabled = 1')
                db.commit()
                db.close()
                totp_enabled = True
                msg = ('success', '2FA با موفقیت فعال شد. از این پس کد احراز هویت در ورود خواسته می‌شود.')
            else:
                msg = ('error', 'کد اشتباه است. دوباره امتحان کنید.')
        elif action == 'disable_2fa':
            db = get_db()
            db.execute('UPDATE admin SET totp_enabled = 0')
            db.commit()
            db.close()
            totp_enabled = False
            msg = ('success', '2FA غیرفعال شد.')
        elif action == 'change_pass':
            old = request.form.get('old_pass', '')
            new = request.form.get('new_pass', '')
            if len(new) < 8:
                msg = ('error', 'رمز جدید باید حداقل ۸ کاراکتر باشد.')
            elif not bcrypt.checkpw(old.encode(), admin['password_hash'].encode()):
                msg = ('error', 'رمز فعلی اشتباه است.')
            else:
                new_hash = bcrypt.hashpw(new.encode(), bcrypt.gensalt()).decode()
                db = get_db()
                db.execute('UPDATE admin SET password_hash = ?', (new_hash,))
                db.commit()
                db.close()
                msg = ('success', 'رمز عبور با موفقیت تغییر کرد.')

    totp_uri = pyotp.totp.TOTP(totp_secret).provisioning_uri(name=admin['username'], issuer_name='RevNet')
    img = qrcode.make(totp_uri)
    buf = io.BytesIO()
    img.save(buf, format='PNG')
    buf.seek(0)
    b64 = base64.b64encode(buf.read()).decode()

    msg_html = ''
    if msg:
        color = 'var(--green)' if msg[0] == 'success' else 'var(--red)'
        bg = 'var(--green-bg)' if msg[0] == 'success' else 'var(--red-bg)'
        msg_html = f'<div style="background:{bg};color:{color};border:1px solid {color};border-radius:var(--radius-sm);padding:12px 16px;font-size:13px;margin-bottom:20px">{msg[1]}</div>'

    content = f'''
<div class="section-header">
  <div>
    <div class="section-title">تنظیمات</div>
    <div class="section-sub">پیکربندی امنیتی پنل</div>
  </div>
</div>
{msg_html}

<div style="display:flex;flex-direction:column;gap:20px;max-width:720px">

  <!-- 2FA Card -->
  <div class="card" style="padding:0;overflow:hidden">
    <div style="padding:20px 24px;border-bottom:1px solid var(--border);display:flex;align-items:center;justify-content:space-between">
      <div style="display:flex;align-items:center;gap:12px">
        <div style="width:38px;height:38px;border-radius:10px;background:var(--accent-bg);border:1px solid rgba(29,110,245,.2);display:flex;align-items:center;justify-content:center;flex-shrink:0">
          <svg width="18" height="18" fill="none" stroke="var(--accent2)" stroke-width="2" viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>
        </div>
        <div>
          <div style="font-size:14px;font-weight:700">احراز هویت دو مرحله‌ای</div>
          <div style="font-size:12px;color:var(--text3);margin-top:2px">حفاظت اضافی برای ورود به پنل</div>
        </div>
      </div>
      <span class="badge {'badge-green' if totp_enabled else 'badge-gray'}">{"● فعال" if totp_enabled else "غیرفعال"}</span>
    </div>

    <div style="padding:24px;display:flex;gap:24px;flex-wrap:wrap;align-items:flex-start">
      <!-- QR -->
      <div style="flex-shrink:0;text-align:center">
        <div style="background:white;padding:10px;border-radius:10px;display:inline-block;margin-bottom:10px">
          <img src="data:image/png;base64,{b64}" style="width:150px;display:block;border-radius:4px">
        </div>
        <div style="font-size:11px;color:var(--text3)">QR را اسکن کنید</div>
      </div>
      <!-- Key + action -->
      <div style="flex:1;min-width:200px">
        <div style="font-size:12px;color:var(--text3);font-weight:500;margin-bottom:6px">کلید دستی</div>
        <div style="background:var(--bg);border:1px solid var(--border);border-radius:var(--radius-sm);padding:10px 14px;font-family:monospace;font-size:12px;color:var(--cyan);word-break:break-all;margin-bottom:6px;display:flex;align-items:center;justify-content:space-between;gap:8px">
          <span style="word-break:break-all">{totp_secret}</span>
          <button onclick="copyText('{totp_secret}')" style="background:none;border:none;cursor:pointer;color:var(--text3);flex-shrink:0" title="کپی">
            <svg width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>
          </button>
        </div>
        <div style="font-size:11px;color:var(--text3);margin-bottom:20px">در Google Authenticator یا Aegis وارد کنید</div>

        {'<div style="background:var(--surface2);border:1px solid var(--border);border-radius:var(--radius-sm);padding:16px"><div style="font-size:12px;color:var(--text3);margin-bottom:10px">کد ۶ رقمی را وارد کنید و تأیید کنید:</div><form method="post" style="display:flex;gap:10px"><input type="hidden" name="action" value="enable_2fa"><input name="totp_code" class="inp" placeholder="۰۰۰۰۰۰" maxlength="6" inputmode="numeric" style="letter-spacing:6px;text-align:center;font-size:20px;font-weight:700;max-width:160px"><button type="submit" class="btn btn-primary">فعال‌سازی</button></form></div>' if not totp_enabled else
         '<form method="post"><input type="hidden" name="action" value="disable_2fa"><button type="submit" class="btn btn-danger" onclick="return confirm(&apos;۲FA غیرفعال شود؟&apos;)"><svg width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M18 6 6 18M6 6l12 12"/></svg> غیرفعال کردن 2FA</button></form>'}
      </div>
    </div>
  </div>

  <!-- Change Password Card -->
  <div class="card" style="padding:0;overflow:hidden">
    <div style="padding:20px 24px;border-bottom:1px solid var(--border);display:flex;align-items:center;gap:12px">
      <div style="width:38px;height:38px;border-radius:10px;background:var(--yellow-bg);border:1px solid rgba(245,166,35,.2);display:flex;align-items:center;justify-content:center;flex-shrink:0">
        <svg width="18" height="18" fill="none" stroke="var(--yellow)" stroke-width="2" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M12 1v2M12 21v2M4.22 4.22l1.42 1.42M18.36 18.36l1.42 1.42M1 12h2M21 12h2M4.22 19.78l1.42-1.42M18.36 5.64l1.42-1.42"/></svg>
      </div>
      <div>
        <div style="font-size:14px;font-weight:700">تغییر رمز عبور</div>
        <div style="font-size:12px;color:var(--text3);margin-top:2px">رمز ورود به پنل مدیریت</div>
      </div>
    </div>
    <div style="padding:24px">
      <form method="post" style="display:flex;flex-direction:column;gap:16px">
        <input type="hidden" name="action" value="change_pass">
        <div>
          <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">رمز فعلی</label>
          <input name="old_pass" type="password" class="inp" placeholder="رمز فعلی را وارد کنید" autocomplete="current-password">
        </div>
        <div>
          <label style="font-size:12px;color:var(--text3);font-weight:500;display:block;margin-bottom:6px">رمز جدید</label>
          <input name="new_pass" type="password" class="inp" placeholder="حداقل ۸ کاراکتر" autocomplete="new-password">
        </div>
        <div>
          <button type="submit" class="btn btn-primary" style="padding:11px 28px">
            <svg width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.5" viewBox="0 0 24 24"><path d="M20 6 9 17l-5-5"/></svg>
            ذخیره رمز جدید
          </button>
        </div>
      </form>
    </div>
  </div>

</div>
'''
    return render_layout(content, act_sets='active')

# ── Logs page ─────────────────────────────────────────────────────────────────

LOG_FILES_MAP = {
    'xray-access': '/var/log/vpnctl/xray-access.log',
    'xray-error':  '/var/log/vpnctl/xray-error.log',
    'traffic-sync': '/var/log/vpnctl/traffic-sync.log',
    'connections-sync': '/var/log/vpnctl/connections-sync.log',
}

@app.route('/logs')
@login_required
def logs_page():
    selected = request.args.get('file', 'xray-access')
    lines_count = int(request.args.get('lines', 200))
    if selected not in LOG_FILES_MAP:
        selected = 'xray-access'
    log_path = LOG_FILES_MAP[selected]
    log_content = ''
    file_size = '—'
    file_mtime = '—'
    try:
        if os.path.exists(log_path):
            st = os.stat(log_path)
            file_size = f'{st.st_size / 1024:.1f} KB' if st.st_size < 1024*1024 else f'{st.st_size/1024/1024:.1f} MB'
            file_mtime = time.strftime('%Y-%m-%d %H:%M', time.localtime(st.st_mtime))
            with open(log_path, 'r', errors='ignore') as f:
                all_lines = f.readlines()
            log_content = ''.join(all_lines[-lines_count:])
        else:
            log_content = '(فایل لاگ هنوز ایجاد نشده)'
    except Exception as e:
        log_content = f'(خطا در خواندن لاگ: {e})'

    tabs_html = ''
    tab_labels = {
        'xray-access': 'دسترسی Xray',
        'xray-error': 'خطاهای Xray',
        'traffic-sync': 'ترافیک Sync',
        'connections-sync': 'اتصالات Sync',
    }
    for key, label in tab_labels.items():
        active_cls = 'btn-primary' if key == selected else 'btn-ghost'
        tabs_html += f'<a href="/logs?file={key}&lines={lines_count}" class="btn btn-sm {active_cls}">{label}</a>'

    lines_opts = ''
    for n in [100, 200, 500, 1000]:
        sel = 'selected' if n == lines_count else ''
        lines_opts += f'<option value="{n}" {sel}>{n} خط</option>'

    safe_content = log_content.replace('&','&amp;').replace('<','&lt;').replace('>','&gt;')

    content = f'''
<div class="section-header">
  <div>
    <div class="section-title">لاگ‌ها</div>
    <div class="section-sub">مشاهده و دانلود فایل‌های لاگ سرور</div>
  </div>
  <a href="/logs/download?file={selected}" class="btn btn-primary btn-sm">
    <svg width="13" height="13" fill="none" stroke="currentColor" stroke-width="2.5" viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>
    دانلود لاگ
  </a>
</div>

<div class="card" style="padding:16px;margin-bottom:16px">
  <div style="display:flex;flex-wrap:wrap;align-items:center;gap:10px;justify-content:space-between">
    <div style="display:flex;gap:6px;flex-wrap:wrap">{tabs_html}</div>
    <div style="display:flex;align-items:center;gap:8px">
      <span style="font-size:12px;color:var(--text3)">نمایش:</span>
      <select onchange="window.location='/logs?file={selected}&lines='+this.value" class="inp" style="width:auto;padding:4px 8px;font-size:12px">
        {lines_opts}
      </select>
      <span style="font-size:11px;color:var(--text3);padding:4px 10px;background:var(--surface2);border-radius:var(--radius-sm);border:1px solid var(--border)">{file_size}</span>
      <span style="font-size:11px;color:var(--text3);padding:4px 10px;background:var(--surface2);border-radius:var(--radius-sm);border:1px solid var(--border)">{file_mtime}</span>
    </div>
  </div>
</div>

<div class="card" style="padding:0;overflow:hidden">
  <div style="display:flex;align-items:center;justify-content:space-between;padding:12px 16px;border-bottom:1px solid var(--border);background:var(--surface2)">
    <span style="font-size:12px;font-weight:600;color:var(--text3);font-family:monospace">{LOG_FILES_MAP.get(selected,'')}</span>
    <button onclick="document.getElementById('logbox').scrollTop=document.getElementById('logbox').scrollHeight" class="btn btn-ghost btn-sm" style="font-size:11px">↓ انتها</button>
  </div>
  <div id="logbox" style="overflow-y:auto;max-height:65vh;padding:16px;background:var(--bg)">
    <pre style="font-family:monospace;font-size:11.5px;line-height:1.7;color:var(--text2);white-space:pre-wrap;word-break:break-all;margin:0">{safe_content if safe_content else '(خالی)'}</pre>
  </div>
</div>
<script>
// auto-scroll to bottom on load
window.addEventListener('load', function(){{
    var b = document.getElementById('logbox');
    if(b) b.scrollTop = b.scrollHeight;
}});
</script>
'''
    return render_layout(content, act_logs='active')

@app.route('/logs/download')
@login_required
def logs_download():
    selected = request.args.get('file', 'xray-access')
    if selected not in LOG_FILES_MAP:
        abort(404)
    log_path = LOG_FILES_MAP[selected]
    if not os.path.exists(log_path):
        abort(404)
    month = time.strftime('%Y-%m')
    filename = f'{selected}-{month}.log'
    return send_file(log_path, as_attachment=True, download_name=filename)

@app.route('/health')
def health():
    return 'ok', 200

@app.errorhandler(502)
@app.errorhandler(503)
def bad_gateway(e):
    return '<h2>سرویس موقتاً در دسترس نیست — لطفاً چند ثانیه صبر کنید</h2>', 503

if __name__ == '__main__':
    app.run(host='127.0.0.1', port=5000, debug=False)
PYEOF

ok "panel app created"

# ── Systemd service ─────────────────────────────────────────────────────────
cat > /etc/systemd/system/vpn-panel.service << SVCEOF
[Unit]
Description=RevNet Proxy Panel
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$PANEL_DIR
# Load config.env so SECRET_KEY, DB_PATH, VPN_DOMAIN etc. are available
# before gunicorn forks workers — prevents Flask from failing to open the file
EnvironmentFile=$VPNCTL_DIR/config.env
ExecStart=$VPNCTL_DIR/venv/bin/gunicorn \
    --bind 127.0.0.1:5000 \
    --workers 2 \
    --timeout 120 \
    --keep-alive 5 \
    --access-logfile /var/log/vpnctl/panel-access.log \
    --error-logfile /var/log/vpnctl/panel-error.log \
    app:app
Restart=always
RestartSec=3
Environment=PYTHONUNBUFFERED=1

[Install]
WantedBy=multi-user.target
SVCEOF

systemctl daemon-reload
systemctl enable vpn-panel -q
systemctl start vpn-panel

# Wait until gunicorn actually binds 127.0.0.1:5000 (up to 15s)
PANEL_READY=0
for i in $(seq 1 15); do
    if ss -tlnp 2>/dev/null | grep -q ':5000 ' || \
       curl -s --max-time 1 http://127.0.0.1:5000/ > /dev/null 2>&1; then
        PANEL_READY=1
        break
    fi
    sleep 1
done

if [[ $PANEL_READY -eq 1 ]]; then
    ok "panel service started (port 5000 ready)"
else
    warn "panel may need a moment — check: journalctl -u vpn-panel"
fi

echo ""
inf "6/9" "installing vpnctl cli"

cat > /usr/local/bin/vpnctl << CLIEOF
#!/usr/bin/env bash

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
GRAY='\033[0;90m'
RESET='\033[0m'

ok()  { echo -e "  \${GREEN}✓\${RESET}  \$1"; }
err() { echo -e "\n  \${RED}✗  error:\${RESET} \$1\n"; exit 1; }
inf() { echo -e "  \${CYAN}\${BOLD}[\$1]\${RESET}\${DIM}  \$2\${RESET}"; }
sep() { echo -e "  \${GRAY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\${RESET}"; }

DB="$DB"
CLIENT_DIR="$CLIENT_DIR"
PANEL_DOMAIN="$PANEL_DOMAIN"
VPN_DOMAIN="$VPN_DOMAIN"

source "$VPNCTL_DIR/config.env"

tg_notify() {
    [[ -z "\$TG_TOKEN" || -z "\$TG_CHAT" ]] && return
    curl -s -X POST "https://api.telegram.org/bot\${TG_TOKEN}/sendMessage" \
        -d "chat_id=\${TG_CHAT}&text=\$1&parse_mode=HTML" > /dev/null 2>&1 || true
}

reload_xray() {
    systemctl restart xray 2>/dev/null || true
}

update_xray_config() {
    "$VPNCTL_DIR/venv/bin/python3" -c "
import sys; sys.path.insert(0, '$PANEL_DIR')
import app as a; a.update_xray_config()
" 2>/dev/null || reload_xray
}

cmd_add() {
    local user="\$1" days="\${2:-30}" bw="\${3:-0}" max_u="\${4:-1}"
    [[ -z "\$user" ]] && err "usage: vpnctl add <username> [days] [bandwidth_gb] [max_users]"
    local now expires
    now=\$(date +%s)
    expires=\$((now + days * 86400))
    local uid_vw1 uid_vw2 uid_vw3 uid_vw4 uid_vw5
    local uid_r1 uid_r2 uid_r3 uid_r4 uid_r5
    local uid_vm1 uid_vm2 uid_vm3 ss_pass
    uid_vw1=\$(uuidgen); uid_vw2=\$(uuidgen); uid_vw3=\$(uuidgen); uid_vw4=\$(uuidgen); uid_vw5=\$(uuidgen)
    uid_r1=\$(uuidgen);  uid_r2=\$(uuidgen);  uid_r3=\$(uuidgen);  uid_r4=\$(uuidgen);  uid_r5=\$(uuidgen)
    uid_vm1=\$(uuidgen); uid_vm2=\$(uuidgen); uid_vm3=\$(uuidgen)
    ss_pass=\$(PYTHONWARNINGS=ignore python3 -c "import secrets; print(secrets.token_urlsafe(24))")
    local bw_bytes=\$((bw * 1024 * 1024 * 1024))
    local all_protos="vless-ws-1,vless-ws-2,vless-ws-3,vless-ws-4,vless-ws-5,vless-reality-1,vless-reality-2,vless-reality-3,vless-reality-4,vless-reality-5,vmess-ws-1,vmess-ws-2,vmess-ws-3,shadowsocks"
    sqlite3 "\$DB" "INSERT INTO users
        (username, created_at, expires_at, bandwidth_limit, max_users,
         uuid_vless_ws1, uuid_vless_ws2, uuid_vless_ws3, uuid_vless_ws4, uuid_vless_ws5,
         uuid_reality1, uuid_reality2, uuid_reality3, uuid_reality4, uuid_reality5,
         uuid_vmess1, uuid_vmess2, uuid_vmess3,
         ss_password, protocols_enabled)
        VALUES
        ('\$user', \$now, \$expires, \$bw_bytes, \$max_u,
         '\$uid_vw1', '\$uid_vw2', '\$uid_vw3', '\$uid_vw4', '\$uid_vw5',
         '\$uid_r1',  '\$uid_r2',  '\$uid_r3',  '\$uid_r4',  '\$uid_r5',
         '\$uid_vm1', '\$uid_vm2', '\$uid_vm3',
         '\$ss_pass', '\$all_protos');"
    update_xray_config
    tg_notify "✅ کاربر جدید: <b>\$user</b> | \$days روز | کاربران همزمان: \$max_u"
    ok "user \$user created — expires in \$days days — max \$max_u concurrent users"
    echo ""
    cmd_link "\$user" 48
}

cmd_del() {
    local user="\$1"
    [[ -z "\$user" ]] && err "usage: vpnctl del <username>"
    sqlite3 "\$DB" "DELETE FROM users WHERE username='\$user'; DELETE FROM tokens WHERE username='\$user';"
    update_xray_config
    tg_notify "🗑 کاربر حذف شد: <b>\$user</b>"
    ok "user \$user deleted"
}

cmd_list() {
    local now
    now=\$(date +%s)
    echo ""
    printf "  \${GRAY}%-20s %-12s %-10s %-10s\${RESET}\n" "USERNAME" "STATUS" "DAYS LEFT" "USAGE"
    echo -e "  \${GRAY}────────────────────────────────────────────────────\${RESET}"
    sqlite3 "\$DB" "SELECT username, status, expires_at, bandwidth_used FROM users ORDER BY created_at DESC;" | while IFS='|' read -r user status exp bw; do
        days_left=\$(( (exp - now) / 86400 ))
        mb=\$(echo "scale=1; \${bw:-0} / 1048576" | bc)
        if [[ "\$status" == "suspended" ]]; then
            st="\${YELLOW}suspended\${RESET}"
        elif [[ \$days_left -le 0 ]]; then
            st="\${RED}expired\${RESET}"
            days_left=0
        elif [[ \$days_left -le 3 ]]; then
            st="\${YELLOW}expiring\${RESET}"
        else
            st="\${GREEN}active\${RESET}"
        fi
        printf "  %-20s \${st} %-10s %s MB\n" "\$user" "\$days_left" "\$mb"
    done
    echo ""
}

cmd_renew() {
    local user="\$1" days="\${2:-30}"
    [[ -z "\$user" ]] && err "usage: vpnctl renew <username> [days]"
    local now exp newexp
    now=\$(date +%s)
    exp=\$(sqlite3 "\$DB" "SELECT expires_at FROM users WHERE username='\$user';")
    [[ -z "\$exp" ]] && err "user not found: \$user"
    newexp=\$(( (exp > now ? exp : now) + days * 86400 ))
    sqlite3 "\$DB" "UPDATE users SET expires_at=\$newexp, status='active' WHERE username='\$user';"
    update_xray_config
    tg_notify "🔄 تمدید: <b>\$user</b> | \$days روز اضافه شد"
    ok "user \$user renewed for \$days more days"
}

cmd_suspend()   { sqlite3 "\$DB" "UPDATE users SET status='suspended' WHERE username='\${1:?}';" && update_xray_config && ok "user \$1 suspended"; }
cmd_unsuspend() { sqlite3 "\$DB" "UPDATE users SET status='active'    WHERE username='\${1:?}';" && update_xray_config && ok "user \$1 unsuspended"; }

cmd_link() {
    local user="\$1" hours="\${2:-24}"
    [[ -z "\$user" ]] && err "usage: vpnctl link <username> [hours]"
    local token now exp
    token=\$(python3 -c "import secrets; print(secrets.token_urlsafe(32))")
    now=\$(date +%s)
    exp=\$((now + hours * 3600))
    sqlite3 "\$DB" "INSERT INTO tokens (username, token, created_at, expires_at) VALUES ('\$user', '\$token', \$now, \$exp);"
    local sub_link="https://\$PANEL_DOMAIN/sub/\$token"
    ok "subscription link for \$user (valid \$hours hours):"
    echo ""
    echo "  \$sub_link"
    echo ""
    tg_notify "🔗 لینک ساب برای <b>\$user</b>:\n\$sub_link"
}

cmd_info() {
    local user="\$1"
    [[ -z "\$user" ]] && err "usage: vpnctl info <username>"
    local now row
    now=\$(date +%s)
    row=\$(sqlite3 "\$DB" "SELECT username, status, expires_at, bandwidth_used, bandwidth_limit, last_seen, last_ip FROM users WHERE username='\$user';")
    [[ -z "\$row" ]] && err "user not found: \$user"
    IFS='|' read -r u status exp bw bwlim last_seen last_ip <<< "\$row"
    days_left=\$(( (exp - now) / 86400 ))
    mb=\$(echo "scale=2; \${bw:-0} / 1048576" | bc)
    ls_fmt=\$(date -d "@\${last_seen:-0}" '+%Y-%m-%d %H:%M' 2>/dev/null || echo "-")
    echo ""
    echo -e "  \${BLUE}user      :\${RESET} \$u"
    echo -e "  \${BLUE}status    :\${RESET} \$status"
    echo -e "  \${BLUE}days left :\${RESET} \$days_left"
    echo -e "  \${BLUE}usage     :\${RESET} \$mb MB"
    echo -e "  \${BLUE}last seen :\${RESET} \$ls_fmt"
    echo -e "  \${BLUE}last ip   :\${RESET} \${last_ip:--}"
    echo ""
}

cmd_report() {
    local now
    now=\$(date +%s)
    local total active expired suspended
    total=\$(sqlite3 "\$DB" "SELECT COUNT(*) FROM users;")
    active=\$(sqlite3 "\$DB" "SELECT COUNT(*) FROM users WHERE status='active' AND expires_at > \$now;")
    expired=\$(sqlite3 "\$DB" "SELECT COUNT(*) FROM users WHERE expires_at <= \$now OR status='expired';")
    suspended=\$(sqlite3 "\$DB" "SELECT COUNT(*) FROM users WHERE status='suspended';")
    echo ""
    echo -e "  \${GRAY}──────────────────────────────\${RESET}"
    echo -e "  \${BLUE}server report\${RESET}"
    echo -e "  \${GRAY}──────────────────────────────\${RESET}"
    echo -e "  total     : \$total"
    echo -e "  \${GREEN}active    : \$active\${RESET}"
    echo -e "  \${RED}expired   : \$expired\${RESET}"
    echo -e "  \${YELLOW}suspended : \$suspended\${RESET}"
    echo -e "  \${GRAY}──────────────────────────────\${RESET}"
    systemctl is-active xray > /dev/null && echo -e "  xray      : \${GREEN}running\${RESET}" || echo -e "  xray      : \${RED}stopped\${RESET}"
    systemctl is-active vpn-panel > /dev/null && echo -e "  panel     : \${GREEN}running\${RESET}" || echo -e "  panel     : \${RED}stopped\${RESET}"
    systemctl is-active nginx > /dev/null && echo -e "  nginx     : \${GREEN}running\${RESET}" || echo -e "  nginx     : \${RED}stopped\${RESET}"
    echo -e "  \${GRAY}──────────────────────────────\${RESET}"
    echo ""
}

cmd_setup_2fa() {
    local secret
    secret=\$(sqlite3 "\$DB" "SELECT totp_secret FROM admin LIMIT 1;")
    [[ -z "\$secret" ]] && err "admin not found"
    echo ""
    ok "scan this qr with google authenticator or aegis:"
    echo ""
    local uri="otpauth://totp/RevNet:admin?secret=\$secret&issuer=RevNet"
    qrencode -t ansiutf8 "\$uri"
    echo ""
    echo -e "  \${BLUE}manual key:\${RESET} \$secret"
    echo -e "  \${YELLOW}then go to panel → settings to activate 2FA\${RESET}"
    echo ""
}

case "\${1:-}" in
    add)        cmd_add "\${2:-}" "\${3:-30}" "\${4:-0}" "\${5:-1}" ;;
    del)        cmd_del "\${2:-}" ;;
    list)       cmd_list ;;
    renew)      cmd_renew "\${2:-}" "\${3:-30}" ;;
    suspend)    cmd_suspend "\${2:-}" ;;
    unsuspend)  cmd_unsuspend "\${2:-}" ;;
    link)       cmd_link "\${2:-}" "\${3:-24}" ;;
    info)       cmd_info "\${2:-}" ;;
    report)     cmd_report ;;
    2fa-setup)  cmd_setup_2fa ;;
    *)
        echo ""
        echo -e "  \${BLUE}vpnctl\${RESET} — v2ray management"
        echo ""
        echo -e "  \${GRAY}add\${RESET}        add <user> [days] [gb] [max_users]"
        echo -e "  \${GRAY}del\${RESET}        del <user>"
        echo -e "  \${GRAY}list\${RESET}       list all users"
        echo -e "  \${GRAY}renew\${RESET}      renew <user> [days]"
        echo -e "  \${GRAY}suspend\${RESET}    suspend <user>"
        echo -e "  \${GRAY}unsuspend\${RESET}  unsuspend <user>"
        echo -e "  \${GRAY}link\${RESET}       link <user> [hours]"
        echo -e "  \${GRAY}info\${RESET}       info <user>"
        echo -e "  \${GRAY}report\${RESET}     server report"
        echo -e "  \${GRAY}2fa-setup\${RESET}  show 2fa qr to activate in panel"
        echo ""
        ;;
esac
CLIEOF

chmod +x /usr/local/bin/vpnctl
ok "vpnctl installed"

echo ""
inf "7/9" "setting up cron jobs"

(crontab -l 2>/dev/null | grep -v "vpnctl-expire-check\|vpnctl-traffic-sync\|vpnctl-connections-sync\|certbot renew\|rkhunter" || true; cat << 'CRONEOF'
0 2 * * * /usr/local/bin/vpnctl-expire-check
*/5 * * * * /usr/local/bin/vpnctl-traffic-sync
* * * * * /usr/local/bin/vpnctl-connections-sync
0 3 * * * certbot renew --quiet --deploy-hook "systemctl reload nginx"
0 4 * * * rkhunter --check --skip-keyfile --nocolors >> /var/log/vpnctl/rkhunter.log 2>&1
CRONEOF
) | crontab -

cat > /usr/local/bin/vpnctl-traffic-sync << TRAFFICSYNC
#!/usr/bin/env bash
"$VPNCTL_DIR/venv/bin/python3" -c "
import sys; sys.path.insert(0,'$PANEL_DIR')
import app as a; a.sync_traffic_usage()
" 2>>"$LOG_DIR/traffic-sync.log"
TRAFFICSYNC
chmod +x /usr/local/bin/vpnctl-traffic-sync

cat > /usr/local/bin/vpnctl-connections-sync << CONNSYNC
#!/usr/bin/env bash
"$VPNCTL_DIR/venv/bin/python3" -c "
import sys; sys.path.insert(0,'$PANEL_DIR')
import app as a; a.sync_connections()
" 2>>"$LOG_DIR/connections-sync.log"
CONNSYNC
chmod +x /usr/local/bin/vpnctl-connections-sync

cat > /usr/local/bin/vpnctl-expire-check << EXPCHECK
#!/usr/bin/env bash
source "$VPNCTL_DIR/config.env"
NOW=\$(date +%s)
WARN=\$((NOW + 3 * 86400))
CHANGED=0
sqlite3 "$DB" "SELECT username, expires_at FROM users WHERE status='active';" | while IFS='|' read -r user exp; do
    if [[ \$exp -le \$NOW ]]; then
        sqlite3 "$DB" "UPDATE users SET status='expired' WHERE username='\$user';"
        CHANGED=1
        if [[ -n "\${TG_TOKEN:-}" && -n "\${TG_CHAT:-}" ]]; then
            curl -s -X POST "https://api.telegram.org/bot\${TG_TOKEN}/sendMessage" \
                -d "chat_id=\${TG_CHAT}&text=⏰ منقضی شد: <b>\$user</b>&parse_mode=HTML" > /dev/null 2>&1 || true
        fi
    elif [[ \$exp -le \$WARN ]]; then
        days_left=\$(( (exp - NOW) / 86400 ))
        if [[ -n "\${TG_TOKEN:-}" && -n "\${TG_CHAT:-}" ]]; then
            curl -s -X POST "https://api.telegram.org/bot\${TG_TOKEN}/sendMessage" \
                -d "chat_id=\${TG_CHAT}&text=⚠️ انقضای نزدیک: <b>\$user</b> — \$days_left روز&parse_mode=HTML" > /dev/null 2>&1 || true
        fi
    fi
done
if [[ \$CHANGED -eq 1 ]]; then
    "$VPNCTL_DIR/venv/bin/python3" -c "
import sys; sys.path.insert(0,'$PANEL_DIR')
import app as a; a.update_xray_config()
" 2>/dev/null || systemctl restart xray
fi
EXPCHECK
chmod +x /usr/local/bin/vpnctl-expire-check
ok "cron jobs set"

echo ""
inf "8/9" "telegram notification"

if [[ -n "$TG_TOKEN" && -n "$TG_CHAT" ]]; then
    TG_MSG="✅ سرور V2Ray نصب شد%0A🌐 پنل: https://$PANEL_DOMAIN%0A🔒 VPN: $VPN_DOMAIN"
    curl -s -X POST "https://api.telegram.org/bot${TG_TOKEN}/sendMessage" \
        -d "chat_id=${TG_CHAT}&text=${TG_MSG}&parse_mode=HTML" > /dev/null 2>&1 \
        && ok "telegram test message sent" || warn "telegram failed"
else
    warn "telegram skipped"
fi

echo ""
inf "9/9" "final system verification"

systemctl is-active xray > /dev/null && ok "xray service running" || warn "xray not running — check: journalctl -u xray"
systemctl is-active vpn-panel > /dev/null && ok "panel service running" || warn "panel not running — check: journalctl -u vpn-panel"
systemctl is-active nginx > /dev/null && ok "nginx running" || warn "nginx not running"
systemctl is-active fail2ban > /dev/null && ok "fail2ban active" || warn "fail2ban not running"
ufw status | grep -q "Status: active" && ok "firewall active" || warn "firewall not active"

# Log dir must be owned by nobody so xray can create/write log files
chown nobody:nogroup "$LOG_DIR"
chmod 755 "$LOG_DIR"

echo ""
sep
echo -e "  ${GREEN}${BOLD}✓  installation complete${RESET}"
sep
echo ""
echo -e "  ${BOLD}${BLUE}RevNet Panel${RESET}"
echo ""
echo -e "  ${DIM}url${RESET}          ${BOLD}https://$PANEL_DOMAIN${RESET}"
echo -e "  ${DIM}username${RESET}     ${BOLD}${CYAN}$ADMIN_USER${RESET}"
echo -e "  ${DIM}password${RESET}     ${BOLD}${CYAN}$ADMIN_PASS${RESET}"
echo -e "  ${DIM}ssh port${RESET}     $SSH_PORT"
echo -e "  ${DIM}vpn domain${RESET}   $VPN_DOMAIN"
echo -e "  ${DIM}reality domain${RESET} $REALITY_IP_DOMAIN"
echo -e "  ${DIM}2fa${RESET}          غیرفعال — فعال‌سازی از تنظیمات پنل"
echo ""
echo -e "  ${GRAY}── پروتکل‌ها (WS روی 443/nginx — Reality/SS مستقیم) ──${RESET}"
echo -e "  ${CYAN}R1${RESET} reality-1   :$VLESS_REALITY_PORT  XTLS-Vision  sni=$REALITY_SNI_1"
echo -e "  ${CYAN}R2${RESET} reality-2   :$VLESS_REALITY_PORT2  XTLS-Vision  sni=$REALITY_SNI_2"
echo -e "  ${CYAN}R3${RESET} reality-3   :$VLESS_REALITY_PORT3  XTLS-Vision  sni=$REALITY_SNI_3"
echo -e "  ${CYAN}R4${RESET} reality-4   :$VLESS_REALITY_PORT4  XTLS-Vision  sni=$REALITY_SNI_4"
echo -e "  ${CYAN}R5${RESET} reality-5   :$VLESS_REALITY_PORT5  XTLS-Vision  sni=$REALITY_SNI_5"
echo -e "  ${CYAN}VW1${RESET} vless-ws-1 :443  WS+TLS  path=$VLESS_WS_PATH  host=$VLESS_WS_SUBDOMAIN_1"
echo -e "  ${CYAN}VW2${RESET} vless-ws-2 :443  WS+TLS  path=$VLESS_WS_PATH2  host=$VLESS_WS_SUBDOMAIN_2"
echo -e "  ${CYAN}VW3${RESET} vless-ws-3 :443  WS+TLS  path=$VLESS_WS_PATH3  host=$VLESS_WS_SUBDOMAIN_3"
echo -e "  ${CYAN}VW4${RESET} vless-ws-4 :443  WS+TLS  path=$VLESS_WS_PATH4  host=$VLESS_WS_SUBDOMAIN_4"
echo -e "  ${CYAN}VW5${RESET} vless-ws-5 :443  WS+TLS  path=$VLESS_WS_PATH5  host=$VLESS_WS_SUBDOMAIN_5"
echo -e "  ${CYAN}VM1${RESET} vmess-ws-1 :443  WS+TLS  path=$VMESS_WS_PATH  host=$VMESS_WS_SUBDOMAIN_1"
echo -e "  ${CYAN}VM2${RESET} vmess-ws-2 :443  WS+TLS  path=$VMESS_WS_PATH2  host=$VMESS_WS_SUBDOMAIN_2"
echo -e "  ${CYAN}VM3${RESET} vmess-ws-3 :443  WS+TLS  path=$VMESS_WS_PATH3  host=$VMESS_WS_SUBDOMAIN_3"
echo -e "  ${CYAN}SS${RESET}  shadowsocks :$SS_PORT  $SS_CIPHER"
echo ""

if [[ -n "$FALLBACK_USER" ]]; then
    sep
    warn "no ssh key found — random fallback account created"
    echo -e "  ${BLUE}ssh user${RESET}     :  $FALLBACK_USER"
    echo -e "  ${BLUE}ssh pass${RESET}     :  $FALLBACK_PASS"
    echo -e "  ${BLUE}connect${RESET}      :  ssh -p $SSH_PORT $FALLBACK_USER@<server-ip>"
    echo -e "  ${RED}change this password after first login!${RESET}"
    sep
    echo ""
fi

echo -e "  quick commands:"
echo -e "  ${GRAY}vpnctl add <user> <days>${RESET}"
echo -e "  ${GRAY}vpnctl list${RESET}"
echo -e "  ${GRAY}vpnctl link <user> <hours>${RESET}"
echo -e "  ${GRAY}vpnctl report${RESET}"
echo -e "  ${GRAY}vpnctl 2fa-setup   # show QR then activate in panel settings${RESET}"
echo ""

INFO_FILE="/root/vpn-info.txt"
cat > "$INFO_FILE" << INFOEOF
RevNet Setup Info
=================
panel url    : https://$PANEL_DOMAIN
username     : $ADMIN_USER
password     : $ADMIN_PASS
ssh port     : $SSH_PORT
vpn domain   : $VPN_DOMAIN

inbounds (WS via nginx :443 — Reality/SS direct):
  reality-1  :$VLESS_REALITY_PORT  sni=$REALITY_SNI_1  sub=$REALITY_SUBDOMAIN_A
  reality-2  :$VLESS_REALITY_PORT2  sni=$REALITY_SNI_2  sub=$REALITY_SUBDOMAIN_B
  reality-3  :$VLESS_REALITY_PORT3  sni=$REALITY_SNI_3  sub=$REALITY_SUBDOMAIN_C
  reality-4  :$VLESS_REALITY_PORT4  sni=$REALITY_SNI_4  sub=$REALITY_SUBDOMAIN_D
  reality-5  :$VLESS_REALITY_PORT5  sni=$REALITY_SNI_5  sub=$REALITY_SUBDOMAIN_E
  vless-ws-1 :443  path=$VLESS_WS_PATH  host=$VLESS_WS_SUBDOMAIN_1
  vless-ws-2 :443  path=$VLESS_WS_PATH2  host=$VLESS_WS_SUBDOMAIN_2
  vless-ws-3 :443  path=$VLESS_WS_PATH3  host=$VLESS_WS_SUBDOMAIN_3
  vless-ws-4 :443  path=$VLESS_WS_PATH4  host=$VLESS_WS_SUBDOMAIN_4
  vless-ws-5 :443  path=$VLESS_WS_PATH5  host=$VLESS_WS_SUBDOMAIN_5
  vmess-ws-1 :443  path=$VMESS_WS_PATH  host=$VMESS_WS_SUBDOMAIN_1
  vmess-ws-2 :443  path=$VMESS_WS_PATH2  host=$VMESS_WS_SUBDOMAIN_2
  vmess-ws-3 :443  path=$VMESS_WS_PATH3  host=$VMESS_WS_SUBDOMAIN_3
  shadowsocks :$SS_PORT  cipher=$SS_CIPHER

reality public key 1 : $REALITY_PUBLIC_KEY
reality short id 1   : $REALITY_SHORT_ID
reality public key 2 : $REALITY_PUBLIC_KEY2
reality short id 2   : $REALITY_SHORT_ID2
reality public key 3 : $REALITY_PUBLIC_KEY3
reality short id 3   : $REALITY_SHORT_ID3
reality public key 4 : $REALITY_PUBLIC_KEY4
reality short id 4   : $REALITY_SHORT_ID4
reality public key 5 : $REALITY_PUBLIC_KEY5
reality short id 5   : $REALITY_SHORT_ID5
totp secret        : $TOTP_SECRET
2fa status         : DISABLED — activate via panel settings
installed          : $(date)
INFOEOF

if [[ -n "$FALLBACK_USER" ]]; then
    cat >> "$INFO_FILE" << FALLBACKEOF

SSH Fallback Account (random — no key found)
--------------------------------------------
ssh user   : $FALLBACK_USER
ssh pass   : $FALLBACK_PASS
ssh port   : $SSH_PORT
connect    : ssh -p $SSH_PORT $FALLBACK_USER@<server-ip>
note       : run 'passwd' after first login
FALLBACKEOF
fi
chmod 600 "$INFO_FILE"

sep
echo -e "  ${DIM}اطلاعات ذخیره شد در${RESET}  ${YELLOW}/root/vpn-info.txt${RESET}"
echo -e "  ${DIM}برای فعال‌سازی 2FA${RESET}   ${CYAN}vpnctl 2fa-setup${RESET}"
sep
echo ""
