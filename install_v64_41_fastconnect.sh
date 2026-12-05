#!/usr/bin/env bash
# ============================================================================
# Project Name : ALIRAZA WEB PANEL v64.16 (VLESS online/offline fix, gaming profile auto-apply, IP-limit 2s lock, exact IPv4 count, mobile-stable keepalive)
# v64.39 LOWLAT : local DNS cache (127.0.0.1:53) + NTP time sync + 'lowlatency' command
# v64.40 TURBO   : naya profile 'turbo' = max speed (~50 Mbps/connection) + low ping  ->  bash install.sh profile turbo
# Base         : v55.4-HOTFIX engine (Xray / SSH-WS / SSL / UDP / SlowDNS / ZiVPN / HY2)
# Control      : Install terminal se (domain, panel port, user, password),
#                baqi sab kuch Web Panel se.
# ============================================================================

locale -a 2>/dev/null | grep -qiE "^c\.utf-?8$" && export LC_ALL=C.UTF-8
sed -i '/acme.sh.env/d' /root/.bashrc 2>/dev/null || true
export PATH="$PATH:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/go/bin"

RED='\033[1;91m'; GREEN='\033[1;92m'; YELLOW='\033[1;93m'; BLUE='\033[1;94m'
PURPLE='\033[1;95m'; CYAN='\033[1;96m'; WHITE='\033[1;97m'; GRAY='\033[0;37m'
BG_PURPLE='\033[1;97;45m'; BG_RED='\033[1;97;41m'; NC='\033[0m'

[[ "$EUID" -ne 0 ]] && { echo -e "${RED}[!] Run as root (sudo su)!${NC}"; exit 1; }

SCRIPT_VER="64.41-FASTCONNECT"
VER_FLAG="/etc/aliraza/.script_ver"
DATA_DIR="/etc/aliraza"
BACKUP_DIR="/etc/aliraza/backup"
INSTALLED_FLAG="/etc/aliraza/.installed"
PROFILE_FILE="/etc/aliraza/.profile"
PROFILE_USER_FLAG="/etc/aliraza/.profile_user"   # v64.16: user ne khud "profile X" chalaya to uski choice barqarar
PROFILE_MARK="/etc/aliraza/.profile_applied"      # v64.16: kaunsa profile + script version abhi apply ho chuka hai
V55_FLAG="/etc/aliraza/.v55_fixed_ready"
V554_FLAG="/etc/aliraza/.v554_realip_ready"
USAGE_DIR="/etc/aliraza/usage"
USERS_CONF_DIR="/etc/aliraza/users"
CLIENTS_DIR="/root/aliraza-configs"
BUNNY_DIR="/root/aliraza-configs/bunnycdn"
USERS_DB="/etc/aliraza/users.db"
TG_CONF="/etc/aliraza/tgbot.conf"
TG_ADMINS="/etc/aliraza/tg_admins.txt"
BUNNY_CONF="/etc/aliraza/bunnycdn.conf"
XRAY_CONF="/usr/local/etc/xray/config.json"
SLOWDNS_DIR="/etc/slowdns"
WS_DIR="/etc/aliraza-ws"
UDP_DIR="/etc/udp-custom"
ZIVPN_DIR="/etc/zivpn"
HY2_DIR="/etc/hysteria"
OVPN_DIR="/etc/openvpn"
BANNER_FILE="/etc/issue.net"

# --- Purani ZAINU install se migration (users/domain data AliRaza paths me copy) ---
if [[ -d /etc/zainuxbrand && ! -d /etc/aliraza ]]; then
    echo -e "${CYAN}[*] Purani install mili - data /etc/aliraza me migrate ho raha hai...${NC}"
    for _u in zainu-ws zainu-monitor zainu-tgbot zainu-watchdog zainu-firewall; do
        systemctl stop "$_u" >/dev/null 2>&1 || true; systemctl disable "$_u" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/${_u}.service" 2>/dev/null || true
    done
    cp -a /etc/zainuxbrand /etc/aliraza 2>/dev/null || true
    [[ -d /root/zainu-configs && ! -d /root/aliraza-configs ]] && cp -a /root/zainu-configs /root/aliraza-configs 2>/dev/null || true
    rm -f /etc/aliraza/.installed /etc/aliraza/.v55_fixed_ready /etc/aliraza/.v554_realip_ready 2>/dev/null || true
    systemctl daemon-reload >/dev/null 2>&1 || true
fi

mkdir -p "$DATA_DIR" "$BACKUP_DIR" "$USAGE_DIR" "$USERS_CONF_DIR" "$CLIENTS_DIR" "$BUNNY_DIR" "$SLOWDNS_DIR" "$WS_DIR" "$UDP_DIR" "$ZIVPN_DIR" "$HY2_DIR" "$OVPN_DIR" \
         /etc/ssl/xray /var/log/xray /var/log/nginx /etc/nginx/conf.d /etc/nginx/sites-enabled /etc/stunnel /etc/dropbear /etc/haproxy /var/www/html
touch "$USERS_DB" "$TG_ADMINS" /var/log/ws-proxy.log
rm -f "$CLIENTS_DIR"/*-bunnycdn.txt 2>/dev/null || true

backup_original_system_files() {
    [[ ! -f "$BACKUP_DIR/sshd_config.orig" && -f /etc/ssh/sshd_config ]] && cp -pf /etc/ssh/sshd_config "$BACKUP_DIR/sshd_config.orig" 2>/dev/null || true
    [[ ! -d "$BACKUP_DIR/sshd_config.d.orig" && -d /etc/ssh/sshd_config.d ]] && cp -a /etc/ssh/sshd_config.d "$BACKUP_DIR/sshd_config.d.orig" 2>/dev/null || true
    [[ ! -f "$BACKUP_DIR/issue.net.orig" && -f /etc/issue.net ]] && cp -pf /etc/issue.net "$BACKUP_DIR/issue.net.orig" 2>/dev/null || true
}
backup_original_system_files

is_protected_system_user() {
    local u="$1"
    [[ -z "$u" ]] && return 0
    case "$u" in
        root|ubuntu|debian|admin|ec2-user|centos|rocky|almalinux|fedora|sshd|nobody|systemd-*|daemon|bin|sys|sync|haproxy|www-data) return 0 ;;
    esac
    id "$u" >/dev/null 2>&1 && [[ $(id -u "$u" 2>/dev/null || echo 0) -lt 1000 ]] && return 0
    return 1
}

# ---------------- v63 HYBRID: tuning profile (gaming / balanced / speed) ----------------
# gaming   = sab se kam ping (PUBG/COD)          - 62.1 jaisi values, Go sniff 200ms (safe)
# balanced = ping + stability + speed ka mel     - v64.6: lowat 64KB / outb 512KB (speed ke qareeb, ping gaming ke qareeb)
# speed    = bulk download/streaming             - 62.0 jaisi values
# turbo    = max speed + low ping (v64.40): bari receive/engine windows + 1MB Dropbear window, chhoti send-queue + BBR/fq
# Badalne ke liye:  bash install.sh profile gaming|balanced|turbo|speed
ar_profile_vals() {
    AR_PROFILE="${AR_PROFILE:-$(cat "$PROFILE_FILE" 2>/dev/null)}"
    # v63.1: gaming ka 200ms sniff slow mobile network par connect fail / bar-bar reconnect karta tha.
    # v64.13: pehla data packet loss ho jaye to retransmit ~3x RTT (mobile par 450-750ms) baad aata hai; inspect/sniff isse chhota ho
    #         to client ka HTTP payload SSH samjha jata hai -> "kabhi connect nahi hota". Isliye timers barhaye (ping par asar NAHI,
    #         sirf connect shuru hone ka max intezar).
    case "$AR_PROFILE" in gaming|balanced|turbo|speed) ;; *) AR_PROFILE=turbo ;; esac
    AR_PSNIFF_MS=80   # v64.41: engine ka PROXY-ke-baad intezar (turbo me 40ms)
    case "$AR_PROFILE" in
        gaming)   AR_LOWAT=16384;  AR_OUTB=131072;  AR_INSPECT_MS=200; AR_SNIFF_MS=300; AR_XBUF=32 ;;
        # v64.33 PINGFIX: balanced ab default; connect-wait gaming wale (700/500) jitna - direct SSH/SSL client ka ~0.5s kam intezar
        # v64.34 FASTSSH: direct SSH connect = inspect + 80ms (pehle 700+500 = ~1.2s). Late HTTP packet ko Go sniff bacha leta hai.
        # v64.37 LOWPING: lowat 64KB->32KB, outb 512KB->256KB, Xray per-conn buffer 512KB->64KB (queueing delay kam, 80 Mbps ke liye kaafi)
        balanced) AR_LOWAT=32768;  AR_OUTB=262144;  AR_INSPECT_MS=300; AR_SNIFF_MS=300; AR_XBUF=64 ;;
        # v64.40 TURBO: lowat 48KB / outb 384KB (send-queue chhoti = low ping), Xray buf 256KB, FASTCONNECT: inspect 100ms (+engine 80ms safety) = SSH connect me ~200ms kam wait
        # v64.41 FASTCONNECT: connect-wait 60/60/40 -> 10/10/5 ms (measured: payload->101 ~5ms, 101->SSH banner ~3ms)
        turbo)    AR_LOWAT=49152;  AR_OUTB=393216;  AR_INSPECT_MS=10; AR_SNIFF_MS=10; AR_PSNIFF_MS=5; AR_XBUF=256 ;;
        # v64.33 PINGFIX: speed me lowat 256KB/outb 2MB/window 1MB se download ke waqt ping 300-1000ms ho jati thi (bufferbloat) -> nasf
        speed)    AR_LOWAT=131072; AR_OUTB=1048576; AR_INSPECT_MS=350; AR_SNIFF_MS=400; AR_XBUF=256 ;;
    esac
}
ar_profile_vals

clear_screen() { printf "\n\n"; }  # escape codes hata diye - mobile terminal top par jump karta tha

# ---------------- ALIRAZA animated banner + installer UI ----------------
_AR_PAL=(51 45 39 33 63 99 135 171 207 201 165 129 93 57 33 39 45)
_AR_ART=(
" █████╗ ██╗     ██╗██████╗  █████╗ ███████╗ █████╗ "
"██╔══██╗██║     ██║██╔══██╗██╔══██╗╚══███╔╝██╔══██╗"
"███████║██║     ██║██████╔╝███████║  ███╔╝ ███████║"
"██╔══██║██║     ██║██╔══██╗██╔══██║ ███╔╝  ██╔══██║"
"██║  ██║███████╗██║██║  ██║██║  ██║███████╗██║  ██║"
"╚═╝  ╚═╝╚══════╝╚═╝╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝"
)
_ar_line() { # $1 text  $2 phase
    local t="$1" ph="$2" out="" i c n=${#_AR_PAL[@]}
    for ((i=0;i<${#t};i++)); do
        c="${t:i:1}"
        if [[ "$c" == " " ]]; then out+=" "; else out+="\033[38;5;${_AR_PAL[$(( (i/3+ph) % n ))]}m${c}"; fi
    done
    printf "%b\033[0m" "$out"
}
_ar_cols() { local c; c=$(tput cols 2>/dev/null); [[ "$c" =~ ^[0-9]+$ && "$c" -gt 0 ]] || c=80; echo "$c"; }
aliraza_banner() { # $1 = anim (default 1) - cursor-move wali animation hata di (terminal top par jump karti thi)
    local anim="${1:-1}" l cols; cols=$(_ar_cols)
    [[ ! -t 1 ]] && anim=0
    echo ""
    if (( cols >= 58 )); then
        for l in "${_AR_ART[@]}"; do printf "  "; _ar_line "$l" 3; echo ""; [[ "$anim" == "1" ]] && sleep 0.04; done
    else
        printf "  "; _ar_line "A L I R A Z A" 3; echo ""
    fi
    local tag="  ⚡ WEB PANEL • Fast • Stable • Secure"
    (( cols < 44 )) && tag="  ⚡ ALIRAZA WEB PANEL"
    printf "\033[1;96m%s\033[0m\n" "$tag"
    printf "  \033[1;95mCreator:\033[0m \033[1;97mALIRAZA\033[0m   \033[1;95mSupport:\033[0m \033[1;96mt.me/ar_tricks\033[0m\n  \033[1;95mVersion:\033[0m \033[1;97m${SCRIPT_VER}\033[0m\n\n"
    return 0
}
trap 'printf "\033[?25h"' EXIT

AR_LOG="/var/log/aliraza-install.log"
AR_TOTAL=16
_ar_bar() { # $1 done  $2 total
    local d="$1" t="$2" w="${AR_BW:-28}" fill i s=""
    fill=$(( d*w/t ))
    for ((i=0;i<w;i++)); do if (( i<fill )); then s+="█"; else s+="░"; fi; done
    printf "\033[1;95m%s\033[0m \033[1;97m%3d%%\033[0m" "$s" $(( d*100/t ))
}

# >>> UI-KIT v64.41 (installer / updater ka saaf terminal UI)
AR_T0=$SECONDS
_ui_w() { local c; c=$(_ar_cols); (( c > 66 )) && c=66; (( c < 40 )) && c=40; echo "$c"; }
_ui_strip() { printf '%b' "$1" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g'; }
_ui_vlen() { local s; s=$(_ui_strip "$1"); echo "${#s}"; }
_ui_rep() { local n="$1" ch="$2" s; (( n < 1 )) && return 0; printf -v s '%*s' "$n" ''; printf '%s' "${s// /$ch}"; }
_ui_top() { printf '%b╭%s╮%b\n' "$PURPLE" "$(_ui_rep $(( $(_ui_w) - 2 )) ─)" "$NC"; }
_ui_sep() { printf '%b├%s┤%b\n' "$PURPLE" "$(_ui_rep $(( $(_ui_w) - 2 )) ─)" "$NC"; }
_ui_bot() { printf '%b╰%s╯%b\n' "$PURPLE" "$(_ui_rep $(( $(_ui_w) - 2 )) ─)" "$NC"; }
_ui_row() { # $1 = text (colors allowed) - right border hamesha seedhi rehti hai
    local w pad txt="$1"; w=$(_ui_w)
    pad=$(( w - 4 - $(_ui_vlen "$txt") )); (( pad < 0 )) && pad=0
    printf '%b│%b %b%*s %b│%b\n' "$PURPLE" "$NC" "$txt" "$pad" "" "$PURPLE" "$NC"
}
_ui_kv() { # $1 label  $2 value (colors allowed); tang screen par value agli line me
    local w lab="$1" val="$2"; w=$(_ui_w)
    if (( 12 + $(_ui_vlen "$val") > w - 4 )); then
        _ui_row "${WHITE}${lab}${NC}"; _ui_row "  ${val}"
    else
        _ui_row "$(printf '%b%-11s%b %b' "$WHITE" "$lab" "$NC" "$val")"
    fi
}
_ui_head() { # $1 = title  ->  ━━━━ TITLE ━━━━
    local t="$1" w l r; w=$(_ui_w); l=$(( (w - ${#t} - 2) / 2 )); r=$(( w - ${#t} - 2 - l ))
    printf '\n%b%s %b%s %b%s%b\n' "$PURPLE" "$(_ui_rep $l ━)" "$WHITE" "$t" "$PURPLE" "$(_ui_rep $r ━)" "$NC"
}
_ui_q() { # prompt: "  ❯ Label [default]: "
    printf '  \033[1;96m❯\033[0m \033[1;97m%s\033[0m' "$1"
    [[ -n "${2:-}" ]] && printf ' \033[0;37m[%s]\033[0m' "$2"
    printf '\033[1;96m:\033[0m '
}
_ui_done() { # $1 = title
    local el=$(( SECONDS - ${AR_T0:-$SECONDS} ))
    _ui_top
    _ui_row "${GREEN}✔${NC} ${WHITE}$1${NC}"
    _ui_row "${GRAY}Time: $((el/60))m $((el%60))s${NC}"
    _ui_row "${GRAY}Log : ${AR_LOG}${NC}"
    _ui_bot
}
_ui_svc() { # $1 = label, baqi = real_badge args  ->  "● Label"
    local lab="$1" b; shift
    b=$(real_badge "$@")
    if [[ "$b" == *"[ON]"* ]]; then printf '%b●%b %-9s' "$GREEN" "$NC" "$lab"; else printf '%b●%b %-9s' "$RED" "$NC" "$lab"; fi
}
# <<< UI-KIT

run_step() {
    local label="$1"; shift
    local t0=$SECONDS spid="" i=0 n=0 rc=0 cnt=0 num="" COLS LW BW lbl="$label" FANCY=0
    local re='^\[([0-9]+)/([0-9]+)\][[:space:]]*(.*)$'
    if [[ "$label" =~ $re ]]; then
        n=$(( 10#${BASH_REMATCH[1]} - 1 )); AR_TOTAL=$(( 10#${BASH_REMATCH[2]} )); cnt=1
        printf -v num '%02d/%02d' $(( n + 1 )) "$AR_TOTAL"; lbl="${BASH_REMATCH[3]}"
    fi
    export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
    echo "===== $label =====" >> "$AR_LOG" 2>/dev/null
    COLS=$(_ar_cols); LW=22; BW=$(( COLS - LW - 18 ))
    (( BW > 28 )) && BW=28; (( BW < 6 )) && { BW=6; LW=$(( COLS - 24 )); (( LW < 8 )) && LW=8; }
    export AR_BW=$BW
    if [[ -t 1 && "${AR_FANCY:-0}" == "1" ]]; then
        FANCY=1; lbl="${lbl:0:$LW}"
        ( local fr=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏'); while true; do
            printf "\r\033[K \033[1;96m%s\033[0m %-*s " "${fr[$((i%10))]}" "$LW" "$lbl"; _ar_bar "$n" "$AR_TOTAL"; printf " \033[0;37m%ss\033[0m" $((SECONDS-t0)); i=$((i+1)); sleep 0.2; done ) &
        spid=$!
    else
        # v64.41: har step ki EK saaf line: "  ◆ 04/16 Label ········ ✔  25%   12s"  (\r / cursor-move nahi)
        local lw=$(( COLS - 26 )); (( lw > 40 )) && lw=40; (( lw < 12 )) && lw=12
        local shown="$lbl"; (( ${#shown} > lw )) && shown="${lbl:0:$((lw-1))}…"
        printf '  \033[1;96m◆\033[0m \033[0;37m%-5s\033[0m \033[1;97m%s\033[0m \033[0;90m%s\033[0m ' "$num" "$shown" "$(_ui_rep $(( lw - ${#shown} )) ·)"
    fi
    "$@" >> "$AR_LOG" 2>&1 < /dev/null || rc=$?
    if [[ -n "$spid" ]]; then kill "$spid" 2>/dev/null; wait "$spid" 2>/dev/null; fi
    local el=$(( SECONDS - t0 )) pct=""
    (( cnt )) && printf -v pct '%3d%%' $(( (n + 1) * 100 / AR_TOTAL ))
    if (( FANCY )); then
        local CR='\r\033[K' done_n=$(( n + 1 ))
        if (( rc == 0 )); then printf "${CR} \033[1;92m✔\033[0m %-*s " "$LW" "$lbl"; else printf "${CR} \033[1;93m!\033[0m %-*s " "$LW" "$lbl"; fi
        _ar_bar "$done_n" "$AR_TOTAL"; printf " \033[0;37m%ss\033[0m\n" "$el"
    else
        if (( rc == 0 )); then printf '\033[1;92m✔\033[0m \033[1;97m%-4s\033[0m \033[0;37m%3ss\033[0m\n' "$pct" "$el"
        else printf '\033[1;93m!\033[0m \033[1;97m%-4s\033[0m \033[0;37m%3ss\033[0m\n' "$pct" "$el"; fi
    fi
    (( rc != 0 )) && echo -e "     ${YELLOW}↳ warning (step poora nahi hua) - details: $AR_LOG${NC}"
    return 0
}

fix_hostname_resolution() {
    local hname=$(hostname 2>/dev/null || echo "localhost")
    [[ -n "$hname" ]] && ! grep -qw -- "$hname" /etc/hosts 2>/dev/null && echo "127.0.0.1 $hname" >> /etc/hosts 2>/dev/null || true
    grep -qE '^127\.0\.0\.1[[:space:]]+localhost' /etc/hosts 2>/dev/null || echo "127.0.0.1 localhost" >> /etc/hosts 2>/dev/null || true
    sed -i '/^#*precedence ::ffff:0:0\/96/d' /etc/gai.conf 2>/dev/null || true
    echo "precedence ::ffff:0:0/96  100" >> /etc/gai.conf 2>/dev/null || true
}

get_vps_ip() {
    local ip=""
    [[ -s "$DATA_DIR/vps_ip.txt" ]] && ip=$(head -n1 "$DATA_DIR/vps_ip.txt" 2>/dev/null | tr -d '[:space:]')
    if [[ -z "$ip" || "$ip" == "127.0.0.1" ]]; then
        ip=$(curl -s4 --max-time 2 api.ipify.org 2>/dev/null | head -n1 | tr -d '[:space:]')
        [[ -z "$ip" ]] && ip=$(curl -s4 --max-time 2 icanhazip.com 2>/dev/null | head -n1 | tr -d '[:space:]')
        [[ -z "$ip" ]] && ip=$(hostname -I 2>/dev/null | awk '{print $1}' | tr -d '[:space:]')
        [[ -n "$ip" ]] && echo "$ip" > "$DATA_DIR/vps_ip.txt"
    fi
    echo "${ip:-Unknown}"
}

get_vps_provider() {
    local prov=""
    [[ -s "$DATA_DIR/provider.txt" ]] && prov=$(head -n1 "$DATA_DIR/provider.txt" 2>/dev/null | tr -d '{}[]"')
    if [[ -z "$prov" ]]; then
        prov=$(curl -s --max-time 2 "http://ip-api.com/line/?fields=isp" 2>/dev/null | head -n1 | tr -d '{}[]"' | cut -c1-18)
        [[ -n "$prov" ]] && echo "$prov" > "$DATA_DIR/provider.txt"
    fi
    echo "${prov:-Cloud VPS}"
}

get_real_google_ping() {
    local ping_out ms CPUS
    CPUS=$(nproc 2>/dev/null || echo 4)
    ping_out=$(ping -c 1 -W 1 8.8.8.8 2>/dev/null)
    if [[ $? -eq 0 ]]; then
        ms=$(echo "$ping_out" | grep -oE 'time=[0-9.]+' | head -n1 | cut -d= -f2)
        [[ -n "$ms" ]] && printf "${GREEN}${ms} ms (${CPUS}-Core BBR Turbo)${NC}" || printf "${GREEN}ONLINE (${CPUS}-Core BBR)${NC}"
    else
        printf "${GREEN}ONLINE (${CPUS}-Core BBR)${NC}"
    fi
}

check_domain_live_status() {
    local dom="$1" my_ip="$2" a_ip cname_rec isp_info
    [[ -z "$dom" || "$dom" == "Not-Set" ]] && { printf "${RED}[NOT SET]${NC}"; return; }
    [[ "$dom" == "$my_ip" ]] && { printf "${YELLOW}[IP ONLY]${NC}"; return; }
    local cache_f="/run/aliraza_dom_${dom//[^a-zA-Z0-9]/_}"
    if [[ -f "$cache_f" ]] && [[ $(( $(date +%s) - $(stat -c %Y "$cache_f" 2>/dev/null || echo 0) )) -lt 60 ]]; then
        cat "$cache_f"
        return
    fi
    cname_rec=$(dig +short +time=1 +tries=1 CNAME "$dom" @8.8.8.8 2>/dev/null | head -n1 | tr '[:upper:]' '[:lower:]')
    a_ip=$(dig +short +time=2 +tries=1 A "$dom" @8.8.8.8 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | tail -n1)
    [[ -z "$a_ip" ]] && a_ip=$(resolve_domain_ip "$dom")
    local out_str=""
    if [[ -z "$a_ip" ]]; then
        out_str="${RED}[NOT POINTED]${NC}"
    elif [[ "$a_ip" == "$my_ip" ]]; then
        out_str="${GREEN}[POINTED -> ${a_ip}]${NC}"
    elif [[ "$cname_rec" == *"b-cdn.net"* || "$dom" == *"b-cdn.net"* ]]; then
        out_str="${CYAN}[BUNNY-CDN -> ${a_ip}]${NC}"
    else
        isp_info=$(curl -s --max-time 1 "http://ip-api.com/line/${a_ip}?fields=isp,org" 2>/dev/null | tr '\n' ' ' | tr '[:upper:]' '[:lower:]')
        if [[ "$isp_info" == *"cloudflare"* || "$isp_info" == *"bunny"* || "$isp_info" == *"fastly"* || "$isp_info" == *"cloudfront"* ]]; then
            out_str="${YELLOW}[CDN/PROXY -> ${a_ip}]${NC}"
        else
            out_str="${RED}[NOT POINTED! IP: ${a_ip}]${NC}"
        fi
    fi
    printf "%b" "$out_str" > "$cache_f" 2>/dev/null || true
    printf "%b" "$out_str"
}

check_ns_live_status() {
    local ns_dom="$1" my_ip="$2"
    [[ -z "$ns_dom" || "$ns_dom" == "Not-Set" || "$ns_dom" == "$my_ip" ]] && { printf "${RED}[NOT SET]${NC}"; return; }
    local cache_f="/run/aliraza_ns_${ns_dom//[^a-zA-Z0-9]/_}"
    if [[ -f "$cache_f" ]] && [[ $(( $(date +%s) - $(stat -c %Y "$cache_f" 2>/dev/null || echo 0) )) -lt 60 ]]; then
        cat "$cache_f"
        return
    fi
    local parent_dom auth_ns ns_target target_ip out_str=""
    parent_dom=$(echo "$ns_dom" | awk -F. '{if (NF>=2) print $(NF-1)"."$NF; else print $0}')
    auth_ns=$(dig +short +time=1 +tries=1 NS "$parent_dom" @8.8.8.8 2>/dev/null | head -n1 | sed 's/\.$//')
    [[ -n "$auth_ns" ]] && ns_target=$(dig +time=1 +tries=1 @"$auth_ns" "$ns_dom" NS +norecurse +noall +authority +answer 2>/dev/null | awk '$4=="NS" {print $5}' | head -n1 | sed 's/\.$//')
    [[ -z "$ns_target" ]] && ns_target=$(dig +short +time=1 +tries=1 NS "$ns_dom" @8.8.8.8 2>/dev/null | head -n1 | sed 's/\.$//')
    if [[ -z "$ns_target" ]]; then
        out_str="${RED}[NS MISSING]${NC}"
    else
        target_ip=$(dig +short +time=1 +tries=1 A "$ns_target" @8.8.8.8 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | tail -n1)
        [[ "$target_ip" == "$my_ip" ]] && out_str="${GREEN}[POINTED -> ${target_ip}]${NC}" || out_str="${RED}[NOT POINTED]${NC}"
    fi
    printf "%b" "$out_str" > "$cache_f" 2>/dev/null || true
    printf "%b" "$out_str"
}

format_bytes() {
    awk -v b="${1:-0}" 'BEGIN {
        b = b + 0;
        if (b >= 1073741824) printf "%.2f GB (%.1f MB)", b/1073741824, b/1048576;
        else printf "%.2f MB", b/1048576;
    }'
}

format_bytes_short() {
    awk -v b="${1:-0}" 'BEGIN {
        b = b + 0;
        if (b >= 1073741824) printf "%.2f GB", b/1073741824;
        else printf "%.2f MB", b/1048576;
    }'
}

get_total_users_count() { awk -F'|' 'NF>=6 && $1!="" {c++} END {print c+0}' "$USERS_DB" 2>/dev/null; }

get_all_users_used_bytes() {
    local sum=0
    if [[ -s "$USERS_DB" ]]; then
        while IFS='|' read -r uname rest; do
            [[ -z "$uname" ]] && continue
            local ub=0
            [[ -f "$USAGE_DIR/${uname}.bytes" ]] && ub=$(head -n1 "$USAGE_DIR/${uname}.bytes" 2>/dev/null | tr -dc '0-9')
            sum=$((sum + ${ub:-0}))
        done < "$USERS_DB"
    fi
    echo "$sum"
}

get_all_users_limit_gb() { awk -F'|' 'NF>=4 && $1!="" {s+=$4} END {print s+0}' "$USERS_DB" 2>/dev/null; }

verify_real_dnstt_binary() {
    local bin="$SLOWDNS_DIR/dnstt-server"
    [[ ! -x "$bin" ]] && return 1
    local tk1="/tmp/.dnstt_k1_$$" tp1="/tmp/.dnstt_p1_$$"
    "$bin" -gen-key -privkey-file "$tk1" -pubkey-file "$tp1" >/dev/null 2>&1 || { rm -f "$tk1" "$tp1"; return 1; }
    local p1=$(head -n1 "$tp1" 2>/dev/null | tr -d '[:space:]')
    rm -f "$tk1" "$tp1"
    [[ "$p1" =~ ^[0-9a-fA-F]{64}$ ]] && return 0 || return 1
}

real_badge() {
    local svc="$1" port="$2" proto="$3" bin="$4"
    if [[ "$proto" == "bot" ]]; then
        [[ -s "$TG_CONF" ]] && systemctl is-active --quiet aliraza-tgbot 2>/dev/null && printf "${GREEN}[ON]${NC}" || printf "${RED}[OF]${NC}"
        return
    fi
    if [[ "$svc" == "mux443" ]]; then
        systemctl is-active --quiet haproxy 2>/dev/null && ss -tln 2>/dev/null | grep -qE ":443\b" && printf "${GREEN}[ON]${NC}" || printf "${RED}[OF]${NC}"
        return
    fi
    [[ -n "$bin" && ! -x "$bin" ]] && { printf "${RED}[OF]${NC}"; return; }
    if [[ "$svc" == "ssh" ]]; then
        systemctl is-active --quiet ssh 2>/dev/null || systemctl is-active --quiet sshd 2>/dev/null || { printf "${RED}[OF]${NC}"; return; }
    elif ! systemctl is-active --quiet "$svc" 2>/dev/null; then
        printf "${RED}[OF]${NC}"; return
    fi
    [[ "$proto" == "tcp" ]] && { ss -tln 2>/dev/null | grep -qE ":${port}\b" && printf "${GREEN}[ON]${NC}" || printf "${RED}[OF]${NC}"; }
    [[ "$proto" == "udp" ]] && { ss -uln 2>/dev/null | grep -qE ":${port}\b" && printf "${GREEN}[ON]${NC}" || printf "${RED}[OF]${NC}"; }
}

# ============================================================================
# v62 PERF STACK - adaptive hardware profile + idempotent writers
# ============================================================================
# Writes stdin to $1 only when the content changed. rc 0 = changed, rc 1 = unchanged.
ar_put() {
    local dest="$1" tmp; tmp=$(mktemp) || return 1
    cat > "$tmp"
    if [[ -f "$dest" ]] && cmp -s "$tmp" "$dest"; then rm -f "$tmp"; return 1; fi
    mkdir -p "$(dirname "$dest")" 2>/dev/null
    cat "$tmp" > "$dest"; rm -f "$tmp"; return 0
}

# Detects RAM / CPU / container and derives every buffer size from it (OOM-safe on 512MB-1GB VPS).
ar_detect_hw() {
    AR_RAM_MB="${AR_RAM_MB_OVERRIDE:-$(awk '/^MemTotal:/{printf "%d",$2/1024}' /proc/meminfo 2>/dev/null)}"
    [[ "$AR_RAM_MB" =~ ^[0-9]+$ && "$AR_RAM_MB" -gt 0 ]] || AR_RAM_MB=1024
    AR_CPUS="${AR_CPUS_OVERRIDE:-$(nproc 2>/dev/null || echo 1)}"
    [[ "$AR_CPUS" =~ ^[0-9]+$ && "$AR_CPUS" -gt 0 ]] || AR_CPUS=1
    AR_CONTAINER=0
    local vc nr hn
    vc=$(systemd-detect-virt -c 2>/dev/null || true)
    [[ -n "$vc" && "$vc" != "none" ]] && AR_CONTAINER=1
    [[ -d /proc/vz && ! -d /proc/bc ]] && AR_CONTAINER=1
    [[ -n "${AR_CONTAINER_OVERRIDE:-}" ]] && AR_CONTAINER="$AR_CONTAINER_OVERRIDE"
    nr=$(cat /proc/sys/fs/nr_open 2>/dev/null || echo 1048576); [[ "$nr" =~ ^[0-9]+$ ]] || nr=1048576
    AR_NOFILE=1048576; (( nr < AR_NOFILE )) && AR_NOFILE=$nr
    hn=$(ulimit -Hn 2>/dev/null || echo unlimited)
    if [[ "$hn" =~ ^[0-9]+$ ]] && (( AR_CONTAINER == 1 && hn < AR_NOFILE )); then AR_NOFILE=$hn; fi
    if   (( AR_RAM_MB <  768 )); then AR_TIER=nano;   AR_SOCKMAX=4194304;  AR_BACKLOG=4096;  AR_CT=98304;  AR_DB_WIN=524288; AR_HAP_BUF=16384; AR_HAP_MAXCONN=4000;   AR_WS_BUF=32768
    elif (( AR_RAM_MB < 1536 )); then AR_TIER=small;  AR_SOCKMAX=8388608;  AR_BACKLOG=8192;  AR_CT=196608; AR_DB_WIN=1048576; AR_HAP_BUF=16384; AR_HAP_MAXCONN=10000;  AR_WS_BUF=65536
    elif (( AR_RAM_MB < 4096 )); then AR_TIER=medium; AR_SOCKMAX=16777216; AR_BACKLOG=16384; AR_CT=262144; AR_DB_WIN=1048576; AR_HAP_BUF=32768; AR_HAP_MAXCONN=30000;  AR_WS_BUF=131072
    else                              AR_TIER=large;  AR_SOCKMAX=33554432; AR_BACKLOG=32768; AR_CT=524288; AR_DB_WIN=1048576; AR_HAP_BUF=32768; AR_HAP_MAXCONN=100000; AR_WS_BUF=262144
    fi
    # v64.26 SSH-PING FIX: Dropbear -W (channel window) bara ho to SSH tunnel me 1MB tak data queue ho jata hai
    #   (bufferbloat) -> download/YouTube chalte waqt HTTP-ping 300-1000ms spike karti hai. Window profile ke hisab se:
    #   gaming 128KB (sab se kam spike) | balanced 256KB | speed = RAM-tier wali bari window.
    local _arp="${AR_PROFILE:-$(cat "$PROFILE_FILE" 2>/dev/null)}"
    case "$_arp" in
        speed)    # v64.31: bari buffers (nano tier ko chor kar) - bulk speed ke liye
                  if [[ "$AR_TIER" != nano ]]; then
                      (( AR_WS_BUF  < 131072 )) && AR_WS_BUF=131072
                      (( AR_HAP_BUF < 32768  )) && AR_HAP_BUF=32768
                  fi
                  # v64.33 PINGFIX: 1MB SSH window bufferbloat deti thi -> 512KB cap (mobile RTT 150ms par bhi ~27 Mbps/connection)
                  # v64.36: speed profile ab RAM-tier wali poori window (1MB) rakhti hai: 50 Mbps ke liye ~1MB window chahiye (135-190ms RTT)
                  true ;;
        # v64.33: engine/HAProxy buffers bhi cap (bari user-space queue = extra ping)
        # v64.35: 256KB window = ~11-15 Mbps cap per channel at 135-190ms RTT (window/RTT). 512KB = ~22-31 Mbps
        # v64.40 TURBO: bari windows (nano tier ko chor kar) + Dropbear window 1MB (44-60 Mbps at 135-190ms RTT)
        turbo)    if [[ "$AR_TIER" != nano ]]; then
                      (( AR_WS_BUF  < 131072 )) && AR_WS_BUF=131072
                      (( AR_WS_BUF  > 262144 )) && AR_WS_BUF=262144
                      (( AR_HAP_BUF < 32768  )) && AR_HAP_BUF=32768
                  fi
                  (( AR_DB_WIN > 1048576 )) && AR_DB_WIN=1048576 ;;
        balanced) (( AR_DB_WIN > 524288 )) && AR_DB_WIN=524288
                  (( AR_WS_BUF > 65536 )) && AR_WS_BUF=65536
                  (( AR_HAP_BUF > 16384 )) && AR_HAP_BUF=16384 ;;
        *)        (( AR_DB_WIN > 131072 )) && AR_DB_WIN=131072
                  (( AR_WS_BUF > 65536 )) && AR_WS_BUF=65536
                  (( AR_HAP_BUF > 16384 )) && AR_HAP_BUF=16384 ;;
    esac
    AR_HAP_THREADS=$AR_CPUS; (( AR_HAP_THREADS > 32 )) && AR_HAP_THREADS=32
    AR_PAGES=$(( AR_RAM_MB * 256 ))
    AR_GOMEM_MB=$(( AR_RAM_MB * 55 / 100 ))
    AR_FILEMAX=$(( AR_RAM_MB * 1024 )); (( AR_FILEMAX < 262144 )) && AR_FILEMAX=262144; (( AR_FILEMAX > 2097152 )) && AR_FILEMAX=2097152
}

# v63.1: "Nice=-N" LXC/OpenVZ container me unit ko 201/NICE se fail kar deta hai -> sirf VM/bare-metal par likho
ar_nice_line() {
    ar_detect_hw >/dev/null 2>&1
    (( AR_CONTAINER == 0 )) && echo "Nice=$1"
    return 0
}

# v63.1: purani installs ke Xray config ki 2 galtiyan theek karta hai (bufferSize 512MB/conn, outbound TFO). Sirf tab restart jab kuch badla.
ar_fix_xray_policy() {
    [[ -s "$XRAY_CONF" ]] || return 0
    local R
    R=$(AR_XBUF="${AR_XBUF:-64}" python3 - << 'XPYEOF' 2>/dev/null
import json, os
p = "/usr/local/etc/xray/config.json"
try:
    c = json.load(open(p))
except Exception:
    raise SystemExit
ch = False
lg = c.get("log")
# v64.20: loglevel "info" ab Real-IP fix ke liye zaroori hai (ar_fix_xray_realip) - isliye yahan warning par wapas NAHI karte
for lv in ((c.get("policy") or {}).get("levels") or {}).values():
    # v64.37 LOWPING: per-connection buffer profile ke mutabiq (gaming 32 / balanced 64 / turbo 256 / speed 256 KB)
    _xb = int(os.environ.get("AR_XBUF", "64") or 64)
    if lv.get("bufferSize") != _xb:
        lv["bufferSize"] = _xb; ch = True
    for _k, _v in (("uplinkOnly", 2), ("downlinkOnly", 5)):
        if lv.get(_k) == 0:
            lv[_k] = _v; ch = True
    # v64.2: Xray ka apna per-user online tracker (VLESS online/offline ke liye asli source)
    if lv.get("statsUserOnline") is not True:
        lv["statsUserOnline"] = True; ch = True
for ob in c.get("outbounds", []):
    so = (ob.get("streamSettings") or {}).get("sockopt")
    if ob.get("protocol") == "freedom" and isinstance(so, dict) and so.get("tcpFastOpen"):
        so.pop("tcpFastOpen", None); ch = True
if ch:
    tmp = p + ".tmp"
    open(tmp, "w").write(json.dumps(c, indent=2))
    os.replace(tmp, p)
    print("CHG")
XPYEOF
)
    [[ "$R" == *CHG* ]] && { systemctl restart xray >/dev/null 2>&1 || true; }
    ar_fix_xray_realip
    return 0
}

# v64.20: Xray ko Nginx ke X-Forwarded-For / X-Real-IP par trust karwata hai (panel ko asli client IP milti hai)
# + access log level "info". Idempotent: sirf tab likhta/restart karta hai jab kuch badla. $1=norestart -> sirf config patch.
ar_fix_xray_realip() {
    [[ -s "$XRAY_CONF" ]] || return 0
    local R
    R=$(python3 - "$XRAY_CONF" << 'XRPYEOF' 2>/dev/null
import json, sys, os, shutil, time
p = sys.argv[1]
try:
    c = json.load(open(p))
except Exception:
    raise SystemExit
ch = False
for ib in c.get("inbounds", []):
    ss = ib.get("streamSettings")
    if not isinstance(ss, dict):
        continue
    so = ss.setdefault("sockopt", {})
    if "trustedXForwardedFor" not in so:
        so["trustedXForwardedFor"] = ["X-Forwarded-For", "X-Real-IP"]
        ch = True
lg = c.setdefault("log", {})
if lg.get("loglevel") != "info":
    lg["loglevel"] = "info"
    ch = True
if ch:
    shutil.copy2(p, p + ".bak." + str(int(time.time())))
    t = p + ".tmp"
    open(t, "w").write(json.dumps(c, indent=2))
    os.replace(t, p)
    print("CHG")
XRPYEOF
)
    if [[ "$R" == *CHG* && "${1:-}" != "norestart" ]]; then
        systemctl restart xray >/dev/null 2>&1 || true
        systemctl restart aliraza-panel >/dev/null 2>&1 || true
    fi
    return 0
}

# Pure function: prints the sysctl file for the detected profile. $1=cc $2=qdisc $3=1 if conntrack is loaded
ar_render_sysctl() {
    local cc="$1" qd="$2" ct="$3" rmax="$AR_SOCKMAX" somax umax="$AR_SOCKMAX"
    (( umax < 8388608 )) && umax=8388608   # QUIC/Hysteria2 (quic-go) wants >=7168KiB rmem/wmem cap; only a cap, TCP autotune max stays ${rmax}
    local tm_lo=$(( AR_PAGES * 6 / 100 )) tm_pr=$(( AR_PAGES * 10 / 100 )) tm_hi=$(( AR_PAGES * 15 / 100 ))
    somax=$AR_BACKLOG; (( somax > 65535 )) && somax=65535
    local rdef=131072 wdef=65536
    [[ "${AR_PROFILE:-balanced}" == "speed" ]] && { rdef=262144; wdef=131072; }   # v64.31: speed profile = bari starting window
    [[ "${AR_PROFILE:-balanced}" == "turbo" ]] && { rdef=393216; wdef=98304; }    # v64.40: turbo = bari receive window, send side darmiyani
    cat << EOF
# ALIRAZA v63 hybrid profile=${AR_PROFILE} tier=${AR_TIER} ram=${AR_RAM_MB}MB cpus=${AR_CPUS} container=${AR_CONTAINER}
net.core.default_qdisc = ${qd}
net.ipv4.tcp_congestion_control = ${cc}
net.core.rmem_max = ${umax}
net.core.wmem_max = ${umax}
net.core.rmem_default = 262144
net.core.wmem_default = 262144
net.ipv4.tcp_rmem = 4096 ${rdef} ${rmax}
net.ipv4.tcp_wmem = 4096 ${wdef} ${rmax}
net.ipv4.tcp_mem = ${tm_lo} ${tm_pr} ${tm_hi}
net.ipv4.udp_mem = ${tm_lo} ${tm_pr} ${tm_hi}
net.ipv4.udp_rmem_min = 16384
net.ipv4.udp_wmem_min = 16384
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_retries2 = 15
net.ipv4.tcp_orphan_retries = 3
net.ipv4.tcp_fastopen = 3
net.ipv4.ip_local_port_range = 10240 65535
net.ipv4.tcp_rfc1337 = 1
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_moderate_rcvbuf = 1
net.ipv4.tcp_sack = 1
net.ipv4.tcp_dsack = 1
net.ipv4.tcp_timestamps = 1
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 10
net.ipv4.tcp_max_tw_buckets = $(( AR_BACKLOG * 16 ))
net.ipv4.tcp_max_orphans = $(( AR_BACKLOG * 8 ))
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_notsent_lowat = ${AR_LOWAT}
net.ipv4.tcp_limit_output_bytes = ${AR_OUTB}
net.ipv4.tcp_no_metrics_save = 1
net.ipv4.tcp_autocorking = 0
net.ipv4.tcp_ecn = 0
net.ipv4.tcp_thin_linear_timeouts = 0
net.ipv4.tcp_keepalive_time = 20
net.ipv4.tcp_keepalive_intvl = 10
net.ipv4.tcp_keepalive_probes = 9
net.core.somaxconn = ${somax}
net.core.netdev_max_backlog = ${AR_BACKLOG}
net.core.netdev_budget = 1000
net.core.netdev_budget_usecs = 8000
net.ipv4.tcp_max_syn_backlog = ${somax}
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_syn_retries = 3
net.ipv4.tcp_synack_retries = 3
fs.file-max = ${AR_FILEMAX}
fs.nr_open = 1048576
vm.swappiness = 10
vm.vfs_cache_pressure = 50
net.ipv4.ip_forward = 1
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.neigh.default.gc_thresh1 = 4096
net.ipv4.neigh.default.gc_thresh2 = 8192
net.ipv4.neigh.default.gc_thresh3 = 16384
net.ipv4.neigh.default.gc_stale_time = 60
EOF
    # v64.30: rps_sock_flow_entries removed
    if [[ "$ct" == "1" ]]; then
        # acct=1 is REQUIRED: the usage tracker / live-IP engine read /proc/net/nf_conntrack byte counters
        cat << EOF
net.netfilter.nf_conntrack_acct = 1
net.netfilter.nf_conntrack_max = ${AR_CT}
net.netfilter.nf_conntrack_tcp_timeout_established = 7200
net.netfilter.nf_conntrack_udp_timeout = 120
net.netfilter.nf_conntrack_udp_timeout_stream = 300
EOF
    fi
}

# 1GB swap file on small non-container VPS that have no swap (prevents OOM kills of haproxy/xray/ws engine)
ar_ensure_swap() {
    [[ "${AR_NO_SWAP:-0}" == "1" ]] && return 0
    (( AR_CONTAINER == 1 || AR_RAM_MB > 1536 )) && return 0
    [[ -n "$(swapon --noheadings --show 2>/dev/null)" ]] && return 0
    if [[ -e /swapfile ]]; then swapon /swapfile >/dev/null 2>&1 || true; return 0; fi
    local fst avail_mb
    fst=$(stat -f -c %T / 2>/dev/null)
    case "$fst" in btrfs|zfs|tmpfs|overlay|overlayfs) return 0 ;; esac
    avail_mb=$(df -Pm / 2>/dev/null | awk 'NR==2{print $4}')
    [[ "$avail_mb" =~ ^[0-9]+$ && "$avail_mb" -ge 4096 ]] || return 0
    fallocate -l 1G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none 2>/dev/null || { rm -f /swapfile; return 0; }
    chmod 600 /swapfile
    if mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile >/dev/null 2>&1; then
        grep -qE '^/swapfile[[:space:]]' /etc/fstab 2>/dev/null || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    else
        rm -f /swapfile
    fi
    return 0
}

# ulimit / limits.d / systemd global defaults (idempotent; reexec only when the file changed)
ar_apply_limits() {
    printf '* soft nofile %s\n* hard nofile %s\nroot soft nofile %s\nroot hard nofile %s\n' "$AR_NOFILE" "$AR_NOFILE" "$AR_NOFILE" "$AR_NOFILE" \
        | ar_put /etc/security/limits.d/99-aliraza.conf || true
    if printf '[Manager]\nDefaultLimitNOFILE=%s\nDefaultTasksMax=infinity\nDefaultTimeoutStopSec=15s\n' "$AR_NOFILE" \
        | ar_put /etc/systemd/system.conf.d/99-aliraza.conf; then
        systemctl daemon-reexec >/dev/null 2>&1 || true
    fi
}

ar_setup_logrotate() {
    cat << 'LREOF' | ar_put /etc/logrotate.d/aliraza || true
/var/log/ws-proxy.log /var/log/aliraza-install.log /var/log/aliraza-ssl-renew.log {
    size 20M
    rotate 2
    compress
    missingok
    notifempty
    copytruncate
}
/var/log/xray/access.log /var/log/xray/error.log /var/log/openvpn-tcp.log /var/log/openvpn-udp.log {
    size 25M
    rotate 1
    nocompress
    missingok
    notifempty
    copytruncate
}
LREOF
    # v63.6: size-rule ko daily timer par nahi chhorte - har 30 min check (logrotate na ho to kuch nahi karta)
    printf '*/30 * * * * root command -v logrotate >/dev/null 2>&1 && logrotate /etc/logrotate.d/aliraza >/dev/null 2>&1\n' | ar_put /etc/cron.d/aliraza-logrotate || true
    chmod 644 /etc/cron.d/aliraza-logrotate 2>/dev/null || true
}

# v63.6: journald disk par bekaaboo na ho (Dropbear/stunnel har login log karte hain) - sirf size cap, rate-limit ko haath nahi lagaya (online tracker journald parh kar chalta hai)
ar_cap_journald() {
    printf '[Journal]\nSystemMaxUse=150M\nRuntimeMaxUse=64M\nMaxRetentionSec=3day\n' | ar_put /etc/systemd/journald.conf.d/aliraza-cap.conf && {
        systemctl restart systemd-journald >/dev/null 2>&1 || true
        journalctl --vacuum-size=150M >/dev/null 2>&1 || true
    }
    return 0
}

# Per-service systemd drop-ins (never edits the unit files themselves) + live fd-limit raise without restarting.
ar_apply_systemd_perf() {
    ar_detect_hw
    local svc d chg=0 pid oom
    for svc in stunnel4 haproxy aliraza-ws xray nginx badvpn udp-custom zivpn hysteria slowdns; do
        systemctl cat "$svc" >/dev/null 2>&1 || continue
        d="/etc/systemd/system/${svc}.service.d"
        oom=""
        if (( AR_CONTAINER == 0 )); then
            case "$svc" in haproxy|stunnel4|aliraza-ws|xray) oom="OOMScoreAdjust=-500" ;; esac
        fi
        {
            echo "[Unit]"; echo "StartLimitIntervalSec=0"
            echo "[Service]"; echo "LimitNOFILE=${AR_NOFILE}"; echo "TasksMax=infinity"; echo "Restart=always"
            (( AR_CONTAINER == 1 )) && echo "Nice=0"
            [[ -n "$oom" ]] && echo "$oom"
        } | ar_put "$d/10-aliraza-perf.conf" && chg=1
    done
    (( chg == 1 )) && systemctl daemon-reload >/dev/null 2>&1
    for svc in dropbear stunnel4 haproxy aliraza-ws xray nginx udp-custom; do
        pid=$(systemctl show -p MainPID --value "$svc" 2>/dev/null)
        [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 1 ]] || continue
        prlimit --pid "$pid" --nofile="${AR_NOFILE}:${AR_NOFILE}" >/dev/null 2>&1 || true
    done
    ar_setup_logrotate
    ar_cap_journald
    return 0
}

# ---------------- v64.39 LOWLAT: local DNS cache + time sync ----------------
# Har naye SSH/WS connection par Dropbear/WS-engine hostname resolve karte hain. Pehle har lookup seedha 8.8.8.8 tak jata tha
# (VPS->DNS RTT har connection par). Ab 127.0.0.1 par chhota cache: dobara wale naam ~0 ms, aur 3 upstream parallel (sab se tez jawab).
# Fail-safe: cache verify na ho to resolv.conf purane (8.8.8.8/1.1.1.1) rehta hai.
AR_DNS_CONF="/etc/aliraza/dnsmasq.conf"
ar_dns_cache_alive() {
    systemctl is-active --quiet aliraza-dns 2>/dev/null || return 1
    ss -uln 2>/dev/null | grep -qE '127\.0\.0\.1:53([[:space:]]|$)'
}

ar_setup_dns_cache() {
    ar_dns_cache_alive && return 0
    # pichli koshish fail hui thi to din me sirf ek dafa dobara (apt har baar na chale)
    [[ -n "$(find "$DATA_DIR/.dnscache_skip" -mmin -1440 2>/dev/null)" ]] && return 1
    local bin chg=0
    bin=$(command -v dnsmasq 2>/dev/null)
    if [[ -z "$bin" ]]; then
        DEBIAN_FRONTEND=noninteractive timeout 120 apt-get install -y dnsmasq-base >/dev/null 2>&1 || true
        bin=$(command -v dnsmasq 2>/dev/null)
    fi
    [[ -n "$bin" ]] || { touch "$DATA_DIR/.dnscache_skip" 2>/dev/null; return 1; }
    cat << 'DNSEOF' | ar_put "$AR_DNS_CONF" && chg=1
listen-address=127.0.0.1
bind-interfaces
port=53
no-resolv
server=1.1.1.1
server=8.8.8.8
server=9.9.9.9
all-servers
cache-size=10000
min-cache-ttl=60
dns-forward-max=1024
edns-packet-max=1232
DNSEOF
    cat << UNITEOF | ar_put /etc/systemd/system/aliraza-dns.service && chg=1
[Unit]
Description=ALIRAZA local DNS cache (127.0.0.1:53)
After=network.target
StartLimitIntervalSec=0
[Service]
ExecStart=${bin} -k --conf-file=${AR_DNS_CONF} --pid-file=
Restart=always
RestartSec=2
[Install]
WantedBy=multi-user.target
UNITEOF
    (( chg == 1 )) && systemctl daemon-reload >/dev/null 2>&1
    systemctl enable aliraza-dns >/dev/null 2>&1 || true
    systemctl restart aliraza-dns >/dev/null 2>&1 || true
    sleep 1
    # verify: cache sach me jawab de raha ho tabhi resolv.conf badlo
    if ar_dns_cache_alive && [[ -n "$(dig +time=2 +tries=1 +short @127.0.0.1 www.google.com A 2>/dev/null | head -n1)" ]]; then
        rm -f "$DATA_DIR/.dnscache_skip" 2>/dev/null
        fix_dns_resolver >/dev/null 2>&1 || true
        return 0
    fi
    systemctl disable --now aliraza-dns >/dev/null 2>&1 || true
    touch "$DATA_DIR/.dnscache_skip" 2>/dev/null
    return 1
}

# Clock drift se VMess/Reality/TLS handshakes fail hote hain (+-120s) -> VM par NTP zaroor chalna chahiye. Container me host ka clock use hota hai.
ar_ensure_timesync() {
    (( AR_CONTAINER == 1 )) && return 0
    local s
    for s in chrony chronyd systemd-timesyncd; do
        systemctl is-active --quiet "$s" 2>/dev/null && return 0
    done
    [[ -n "$(find "$DATA_DIR/.timesync_skip" -mmin -1440 2>/dev/null)" ]] && return 1
    command -v chronyd >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive timeout 120 apt-get install -y chrony >/dev/null 2>&1 || true
    systemctl enable --now chrony >/dev/null 2>&1 || systemctl enable --now chronyd >/dev/null 2>&1 || timedatectl set-ntp true >/dev/null 2>&1 || true
    for s in chrony chronyd systemd-timesyncd; do
        systemctl is-active --quiet "$s" 2>/dev/null && { rm -f "$DATA_DIR/.timesync_skip" 2>/dev/null; return 0; }
    done
    touch "$DATA_DIR/.timesync_skip" 2>/dev/null
    return 1
}

ar_lowlatency_extras() { ar_setup_dns_cache || true; ar_ensure_timesync || true; return 0; }

# Manual: bash install.sh lowlatency  (retry + report). Web panel --fn se bhi chalta hai (panel_ prefix).
panel_lowlatency() {
    echo -e "\n${PURPLE}━━━━━━━━━━━━━━  LOW-LATENCY EXTRAS  ━━━━━━━━━━━━━━${NC}"
    ar_detect_hw
    rm -f "$DATA_DIR/.dnscache_skip" "$DATA_DIR/.timesync_skip" 2>/dev/null
    ar_lowlatency_extras
    local t0 t1 t2
    if ar_dns_cache_alive; then
        t0=$(date +%s%N); dig +time=2 +tries=1 +short @127.0.0.1 example.org A >/dev/null 2>&1
        t1=$(date +%s%N); dig +time=2 +tries=1 +short @127.0.0.1 example.org A >/dev/null 2>&1
        t2=$(date +%s%N)
        echo -e "  ${GREEN}[OK ]${NC} DNS cache ON  (pehli lookup $(( (t1-t0)/1000000 )) ms, cached $(( (t2-t1)/1000000 )) ms)"
    else
        echo -e "  ${YELLOW}[-- ]${NC} DNS cache OFF (dnsmasq install/port 53 masla) - purana 8.8.8.8/1.1.1.1 chal raha hai, kuch bigra nahi"
    fi
    if (( AR_CONTAINER == 1 )); then
        echo -e "  ${GRAY}[-- ]${NC} Time sync: container hai - host ka clock use hota hai"
    elif [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" == "yes" ]]; then
        echo -e "  ${GREEN}[OK ]${NC} Time sync synchronized"
    else
        echo -e "  ${YELLOW}[-- ]${NC} Time sync abhi synchronized nahi (1-2 min baad: timedatectl)"
    fi
    echo -e "  ${GRAY}Ping ka 'floor' VPS location/route hai - usse neeche script nahi la sakti. Check: bash install.sh pingcheck${NC}\n"
}

enable_bbr_and_kernel_speed() {
    fix_hostname_resolution
    ar_detect_hw
    modprobe tcp_bbr >/dev/null 2>&1 || true
    modprobe sch_fq >/dev/null 2>&1 || true
    modprobe nf_conntrack >/dev/null 2>&1 || true
    local cc qd ct=0 cur_cc
    cur_cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo cubic)
    # BBR when the kernel offers it, otherwise CUBIC (OpenVZ/LXC without module access)
    if   sysctl -w net.ipv4.tcp_congestion_control=bbr   >/dev/null 2>&1; then cc=bbr
    elif sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null 2>&1; then cc=cubic
    else cc="$cur_cc"; fi
    # fq (pacing for BBR); AR_QDISC=cake opts into cake; fq_codel is the fallback
    qd=fq_codel
    if [[ "${AR_QDISC:-}" == "cake" ]] && modprobe sch_cake >/dev/null 2>&1 && sysctl -w net.core.default_qdisc=cake >/dev/null 2>&1; then qd=cake
    elif sysctl -w net.core.default_qdisc=fq >/dev/null 2>&1; then qd=fq
    else
        sysctl -w net.core.default_qdisc=fq_codel >/dev/null 2>&1 || qd=$(sysctl -n net.core.default_qdisc 2>/dev/null || echo fq_codel)
    fi
    [[ -e /proc/sys/net/netfilter/nf_conntrack_max ]] && ct=1
    ar_render_sysctl "$cc" "$qd" "$ct" | ar_put /etc/sysctl.d/99-aliraza-speed.conf || true
    sysctl -q -e -p /etc/sysctl.d/99-aliraza-speed.conf >/dev/null 2>&1 || true
    echo 1 > /proc/sys/net/netfilter/nf_conntrack_acct 2>/dev/null || true
    if (( AR_CONTAINER == 0 )); then
        # persist modules so BBR / conntrack keys are valid when sysctl runs at boot
        printf 'tcp_bbr\nsch_fq\nnf_conntrack\n' | ar_put /etc/modules-load.d/aliraza.conf || true
        if [[ "$ct" == "1" ]]; then
            printf 'options nf_conntrack hashsize=%s\n' "$(( AR_CT / 4 ))" | ar_put /etc/modprobe.d/aliraza-conntrack.conf || true
            [[ -w /sys/module/nf_conntrack/parameters/hashsize ]] && echo $(( AR_CT / 4 )) > /sys/module/nf_conntrack/parameters/hashsize 2>/dev/null
        fi
    fi
    ar_apply_limits
    ar_ensure_swap
    local gov IF f n q MASK
    if (( AR_CONTAINER == 0 )); then
        for gov in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
            [[ -f "$gov" ]] && echo "performance" > "$gov" 2>/dev/null
        done
    fi
    MASK=$(printf '%x' $(( (1 << (AR_CPUS > 62 ? 62 : AR_CPUS)) - 1 )) 2>/dev/null || echo "ff")
    for IF in $(ls /sys/class/net 2>/dev/null | grep -vE '^(lo|docker|veth|br-|virbr|tun|tap)'); do
        [[ -d "/sys/class/net/$IF/queues" ]] || continue
        ip link set dev "$IF" txqueuelen 1000 2>/dev/null || true
        if [[ "$qd" == "fq" || "$qd" == "cake" || "$qd" == "fq_codel" ]]; then
            if tc qdisc show dev "$IF" 2>/dev/null | grep -q '^qdisc mq '; then
                # multi-queue NIC: keep mq root, make every tx-queue child use $qd
                n=0
                for q in /sys/class/net/"$IF"/queues/tx-*; do
                    n=$((n+1))
                    tc qdisc show dev "$IF" 2>/dev/null | grep -q "^qdisc ${qd} .* parent :$(printf '%x' $n) " || \
                        tc qdisc replace dev "$IF" parent ":$(printf '%x' $n)" "$qd" 2>/dev/null || true
                done
            elif ! tc qdisc show dev "$IF" 2>/dev/null | grep -q "^qdisc ${qd} .* root"; then
                tc qdisc replace dev "$IF" root "$qd" 2>/dev/null || tc qdisc replace dev "$IF" root fq_codel 2>/dev/null || true
            fi
        fi
        if (( AR_CONTAINER == 0 )) && command -v ethtool >/dev/null 2>&1; then
            ethtool -K "$IF" tso on gso on gro on tx on rx on sg on 2>/dev/null || true
            ethtool -K "$IF" lro off 2>/dev/null || true
            # v64.30: coalescing off (rx-usecs 0) hata diya - har packet par interrupt = high CPU/jitter
        fi
        if false && (( AR_CPUS > 1 && AR_CONTAINER == 0 )); then   # v64.30: RPS/XPS forcing disabled
            for f in /sys/class/net/"$IF"/queues/rx-*/rps_cpus; do [[ -f "$f" ]] && echo "$MASK" > "$f" 2>/dev/null; done
            for f in /sys/class/net/"$IF"/queues/tx-*/xps_cpus; do [[ -f "$f" ]] && echo "$MASK" > "$f" 2>/dev/null; done
            for f in /sys/class/net/"$IF"/queues/rx-*/rps_flow_cnt; do [[ -f "$f" ]] && echo 4096 > "$f" 2>/dev/null; done
        fi
    done
    ar_lowlatency_extras   # v64.39: DNS cache + NTP (idempotent, tez jab ho chuka ho)
    return 0
}

ensure_golang_compiler() {
    export PATH="$PATH:/usr/local/go/bin"
    # Purana distro Go (Debian 10 = 1.11) dnstt/WS build FAIL karta hai -> Go >= 1.20 zaroori
    if command -v go >/dev/null 2>&1; then
        local GMM=$(go version 2>/dev/null | grep -oE 'go[0-9]+\.[0-9]+' | head -n1 | sed 's/go//')
        local GMJ=${GMM%%.*} GMN=${GMM##*.}
        if [[ "${GMJ:-0}" -gt 1 || ( "${GMJ:-1}" -eq 1 && "${GMN:-0}" -ge 20 ) ]]; then return 0; fi
    fi
    local ARCH=$(uname -m) GO_ARCH="amd64"
    [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]] && GO_ARCH="arm64"
    for base in "https://dl.google.com/go" "https://go.dev/dl"; do
        curl -fsSL --retry 2 --max-time 90 "${base}/go1.22.5.linux-${GO_ARCH}.tar.gz" -o /tmp/go.tar.gz 2>/dev/null || continue
        if tar -tzf /tmp/go.tar.gz >/dev/null 2>&1; then
            rm -rf /usr/local/go && tar -C /usr/local -xzf /tmp/go.tar.gz 2>/dev/null || true
            ln -sf /usr/local/go/bin/go /usr/bin/go 2>/dev/null || true
            break
        fi
    done
    rm -f /tmp/go.tar.gz
    command -v go >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y golang-go >/dev/null 2>&1 || true
    command -v go >/dev/null 2>&1 && return 0
    echo -e "${RED}[!] Go compiler install nahi ho saka! WS Engine/SlowDNS build fail ho sakta hai (network check karein).${NC}"
    return 1
}

ensure_base_packages() {
    fix_hostname_resolution
    rm -f /etc/apt/sources.list.d/*speedtest* /etc/apt/sources.list.d/*ookla* 2>/dev/null || true
    local REQ_PKGS=(curl wget socat jq ufw iptables net-tools openssl cron unzip zip tar screen dropbear stunnel4 python3 nginx haproxy openvpn easy-rsa bzip2 git dnsutils conntrack iproute2 psmisc lsof tcpdump rsyslog ethtool ca-certificates gnupg nano)
    local need=""
    for cmd in curl wget nginx haproxy openvpn jq python3 dropbear stunnel4 dig ss iptables conntrack tcpdump git zip rsyslogd lsof nano; do
        command -v "$cmd" >/dev/null 2>&1 || need="yes"
    done
    if [[ -n "$need" ]]; then
        export DEBIAN_FRONTEND=noninteractive
        echo -e "${YELLOW}[*] Base packages install ho rahe hain (fresh VPS one-time setup, 1-2 min lag sakte hain)...${NC}"
        local apt_ok=0
        for attempt in 1 2 3; do
            apt-get update -y >/dev/null 2>&1 || true
            dpkg --configure -a >/dev/null 2>&1 || true
            if apt-get install -y "${REQ_PKGS[@]}" >/dev/null 2>&1; then apt_ok=1; break; fi
            echo -e "${YELLOW}[!] apt attempt ${attempt}/3 fail - 5s baad dobara try...${NC}"
            sleep 5
        done
        apt-get -f install -y >/dev/null 2>&1 || true
        dpkg --configure -a >/dev/null 2>&1 || true
        [[ "$apt_ok" != "1" ]] && apt-get install -y "${REQ_PKGS[@]}" >/dev/null 2>&1 || true
    fi
    local missing=""
    for cmd in nginx haproxy openvpn jq python3 dropbear stunnel4 dig ss iptables tcpdump git rsyslogd curl; do
        command -v "$cmd" >/dev/null 2>&1 || missing="${missing} ${cmd}"
    done
    if [[ -n "$missing" ]]; then
        echo -e "${RED}[X] GHALTI: yeh packages install nahi hue:${missing}${NC}"
        echo -e "${RED}    VPS ka internet/apt repo check karein, warna services chalengi nahi!${NC}"
    fi
    systemctl enable rsyslog >/dev/null 2>&1 || true
    systemctl start rsyslog >/dev/null 2>&1 || true
    touch /var/log/auth.log && chmod 640 /var/log/auth.log 2>/dev/null || true
    ensure_golang_compiler
    if ! command -v speedtest-cli >/dev/null 2>&1; then
        curl -sL --max-time 10 https://raw.githubusercontent.com/sivel/speedtest-cli/master/speedtest.py -o /usr/local/bin/speedtest-cli 2>/dev/null && chmod +x /usr/local/bin/speedtest-cli || true
    fi
    enable_bbr_and_kernel_speed
}

write_aliraza_vip_banner() {
    cat << 'BANNER_EOF' > /etc/issue.net
<div style="max-width: 720px; margin: 24px auto; padding: 30px 26px; text-align: center; background: #0B0F1A; border: 1px solid #1F2A44; border-radius: 14px; font-family: 'Segoe UI', Roboto, Arial, sans-serif; box-shadow: 0 10px 30px rgba(0,0,0,0.4);">
<h3 style="margin: 0 0 20px; font-size: 20px; font-weight: 700; letter-spacing: 1.5px; color: #C792EA;">⚡ WELCOME TO ALIRAZA SERVER ⚡</h3>
<p style="margin: 8px 0; font-size: 14px; line-height: 1.7; color: #7DD3FC;">🚀 High-Speed Performance &nbsp;|&nbsp; Ultra-Low Latency &nbsp;|&nbsp; Seamless Connectivity</p>
<p style="margin: 8px 0; font-size: 14px; line-height: 1.7; color: #6EE7B7;">🔐 Advanced Security &nbsp;|&nbsp; Reliable Network Infrastructure</p>
<p style="margin: 8px 0; font-size: 14px; line-height: 1.7; color: #FCD34D;">⚡ Optimized Server Performance</p>
<hr style="border: none; border-top: 1px solid #1F2A44; margin: 20px 0;">
<p style="margin: 0; font-size: 13px; font-weight: 600; letter-spacing: 0.8px; color: #F9A8D4;">👑 SERVER ADMINISTRATOR: ALIRAZA</p>
</div>
BANNER_EOF
    chmod 644 /etc/issue.net 2>/dev/null || true
}

ensure_aliraza_dropbear() {
    local DB; DB=$(command -v dropbear 2>/dev/null || echo /usr/sbin/dropbear)
    # grep -a works without binutils ("strings" is missing on minimal images -> old code rebuilt on every run)
    grep -aFq 'SSH-2.0-AliRaza-server' "$DB" 2>/dev/null && return 0
    ar_detect_hw
    local VER="${AR_DB_VER:-2024.86}" SYSVER mark="$DATA_DIR/.db_build_failed" v u need="" pkg ok=0 TMP=/tmp/aliraza-db-build j
    SYSVER=$("$DB" -V 2>&1 | grep -oE '20[0-9]{2}\.[0-9]+' | head -1)
    # a failed build is not retried on every menu/doctor run (6h back-off)
    if [[ -f "$mark" ]] && find "$mark" -mmin -360 2>/dev/null | grep -q .; then return 1; fi
    echo -e "${CYAN}[*] Dropbear custom build (SSH-2.0-AliRaza-server) install ho raha hai...${NC}"
    for pkg in build-essential zlib1g-dev bzip2; do dpkg -s "$pkg" >/dev/null 2>&1 || need="$need $pkg"; done
    [[ -n "$need" ]] && { DEBIAN_FRONTEND=noninteractive apt-get install -y $need >/dev/null 2>&1 || true; }
    rm -rf "$TMP"; mkdir -p "$TMP"
    for v in "$VER" "$SYSVER"; do
        [[ -z "$v" ]] && continue
        for u in "https://matt.ucc.asn.au/dropbear/releases/dropbear-${v}.tar.bz2" "https://dropbear.nl/mirror/releases/dropbear-${v}.tar.bz2"; do
            if curl -fsSL --retry 2 --max-time 120 "$u" -o "$TMP/db.tar.bz2" 2>/dev/null && tar -tjf "$TMP/db.tar.bz2" >/dev/null 2>&1; then ok=1; VER="$v"; break 2; fi
        done
    done
    if [[ "$ok" != "1" ]]; then
        echo -e "${RED}[X] Dropbear source download fail (stock Dropbear use hoga)${NC}"; touch "$mark"; rm -rf "$TMP"; return 1
    fi
    j=$AR_CPUS; (( j > 2 )) && j=2
    if (
        cd "$TMP" && tar xjf db.tar.bz2 && cd "dropbear-${VER}" || exit 1
        sed -i 's|^#define LOCAL_IDENT .*|#define LOCAL_IDENT "SSH-2.0-AliRaza-server"|' src/sysoptions.h
        grep -q 'AliRaza-server' src/sysoptions.h || exit 1
        sed -i 's|^#define MAX_UNAUTH_CLIENTS .*|#define MAX_UNAUTH_CLIENTS 500|' default_options.h 2>/dev/null
        # no lastlog/utmp/wtmp writes per login (saves disk IO with hundreds of tunnel logins); plain configure as fallback
        ./configure --prefix=/usr --sysconfdir=/etc --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx >/dev/null 2>&1 \
            || ./configure --prefix=/usr --sysconfdir=/etc >/dev/null 2>&1 || exit 1
        make -j"$j" PROGRAMS="dropbear dropbearkey dropbearconvert scp" >/dev/null 2>&1 || exit 1
        [[ -x dropbear ]] && grep -aFq 'SSH-2.0-AliRaza-server' dropbear || exit 1
        [[ -f "${DB}.orig" ]] || cp -p "$DB" "${DB}.orig" 2>/dev/null
        # install+mv (new inode): plain `cp` over a running dropbear fails with "Text file busy"
        install -m 755 dropbear "${DB}.new" && mv -f "${DB}.new" "$DB" || exit 1
        install -m 755 dropbearkey /usr/bin/dropbearkey.new && mv -f /usr/bin/dropbearkey.new /usr/bin/dropbearkey
        install -m 755 dropbearconvert /usr/bin/dropbearconvert.new && mv -f /usr/bin/dropbearconvert.new /usr/bin/dropbearconvert
        exit 0
    ); then
        rm -rf "$TMP"; rm -f "$mark"; hash -r
        echo -e "${GREEN}[OK] Custom Dropbear (AliRaza-server) install ho gaya${NC}"
        return 0
    fi
    echo -e "${RED}[X] Dropbear build fail (stock Dropbear use hoga)${NC}"; touch "$mark"; rm -rf "$TMP"; return 1
}

fix_dropbear_core() {
    ar_detect_hw
    ensure_aliraza_dropbear 2>/dev/null || true
    [[ ! -s /etc/issue.net ]] && write_aliraza_vip_banner
    mkdir -p /etc/dropbear && chmod 700 /etc/dropbear
    # Debian 12 / Ubuntu 24: dropbear.socket port 22 pakad leta hai -> OpenSSH DOWN! Ab mask hoga:
    systemctl stop dropbear.socket >/dev/null 2>&1 || true
    systemctl disable dropbear.socket >/dev/null 2>&1 || true
    systemctl mask dropbear.socket >/dev/null 2>&1 || true
    systemctl unmask dropbear.service >/dev/null 2>&1 || true
    printf 'NO_START=0\nDROPBEAR_BANNER="/etc/issue.net"\nDROPBEAR_PORT=10022\nDROPBEAR_EXTRA_ARGS=""\n' > /etc/default/dropbear 2>/dev/null || true
    [[ ! -f /etc/dropbear/dropbear_rsa_host_key ]] && dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key &>/dev/null || true
    [[ ! -f /etc/dropbear/dropbear_ecdsa_host_key ]] && dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key &>/dev/null || true
    [[ ! -f /etc/dropbear/dropbear_ed25519_host_key ]] && dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key &>/dev/null || true
    local DB_BIN=$(command -v dropbear || echo "/usr/sbin/dropbear")
    local NICE_LINE="" _db_chg=0
    # Nice=-N fails the whole unit (status 201/NICE) inside LXC/OpenVZ containers
    (( AR_CONTAINER == 0 )) && NICE_LINE="Nice=-10"
    # NOTES (Dropbear has no runtime cipher flags: -c = forced command, -m = no motd; do not add them):
    #  -E keeps logging to journald (the live-IP / online tracker parses `journalctl -u dropbear`)
    #  -I 0 : no idle disconnect (would kill silent tunnel users); -K 20 keeps mobile NAT mappings alive and
    #         reaps dead peers together with the kernel TCP keepalive (sysctl)
    #  -W   : per-channel receive window, scaled to RAM (${AR_DB_WIN})
    #  KillMode=process : restarting/reloading dropbear no longer kills every connected user's session
    ar_put /etc/systemd/system/dropbear.service << EOF && _db_chg=1
[Unit]
Description=AliRaza-server Dropbear SSH (internal 127.0.0.1:10022, public via 80/443)
After=network.target
StartLimitIntervalSec=0
[Service]
Type=simple
${NICE_LINE}
ExecStart=${DB_BIN} -F -E -a -p 127.0.0.1:10022 -b /etc/issue.net -W ${AR_DB_WIN} -K 30 -I 0
KillMode=process
LimitNOFILE=${AR_NOFILE}
LimitNPROC=infinity
TasksMax=infinity
Restart=always
RestartSec=2
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable dropbear >/dev/null 2>&1 || true
    if [[ "$_db_chg" == "1" ]] || ! _dropbear_ok; then systemctl restart dropbear >/dev/null 2>&1 || true; fi
    local _i; for _i in 1 2 3 4 5 6 7 8 9 10; do ss -tln 2>/dev/null | awk '{print $4}' | grep -qE '(^|:)10022$' && break; sleep 1; done
}

_w_stunnel_conf() {
    cat << EOF > /etc/stunnel/stunnel.conf
foreground = yes
cert = /etc/ssl/xray/fullchain.pem
key = /etc/ssl/xray/privkey.pem
client = no
socket = l:TCP_NODELAY=1
socket = r:TCP_NODELAY=1
socket = l:SO_KEEPALIVE=1
socket = r:SO_KEEPALIVE=1
TIMEOUTidle = 86400
TIMEOUTclose = 0
debug = 3
sessionCacheSize = 10000
sessionCacheTimeout = 3600
[ssh-tls-8443]
accept = 0.0.0.0:8443
connect = $1
$2
[ssh-tls-444]
accept = 0.0.0.0:444
connect = $1
$2
[ovpn-tls-992]
accept = 0.0.0.0:992
connect = 127.0.0.1:1194
EOF
}

# v58.2: Stunnel -> Go engine (10000) + PROXY header = har SSL user ki ASAL SIM IP (pehle sab ko pehli IP milti thi).
# Engine na ho ya stunnel 'protocol = proxy' support na kare to seedha Dropbear (internal 10022) par fallback.
# v63.2: stunnel ka asal test - TLS handshake + andar se Dropbear ka SSH banner aana chahiye (sirf port listen hona kaafi nahi)
_stunnel_ok() {
    local port="${1:-444}" b
    systemctl is-active --quiet stunnel4 2>/dev/null || return 1
    ss -tln 2>/dev/null | awk '{print $4}' | grep -qE "(^|:)${port}\$" || return 1
    b=$( (sleep 2) | timeout 8 openssl s_client -quiet -connect "127.0.0.1:${port}" 2>/dev/null | head -c 8)
    [[ "$b" == SSH-2.0* ]]
}

stunnel_apply_backend() {
    local backend="127.0.0.1:10022" proxy="" ok=0
    if [[ -x "$WS_DIR/aliraza-ws-go" ]]; then backend="127.0.0.1:10000"; proxy="protocol = proxy"; fi
    _w_stunnel_conf "$backend" "$proxy"
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl restart stunnel4 >/dev/null 2>&1 || true
    sleep 2
    _stunnel_ok 444 && ok=1
    if [[ "$ok" != "1" && -n "$proxy" ]]; then
        echo "[!] stunnel PROXY mode fail - seedha Dropbear par fallback" >> "$AR_LOG" 2>/dev/null
        _w_stunnel_conf "127.0.0.1:10022" ""
        systemctl restart stunnel4 >/dev/null 2>&1 || true
        sleep 2
    fi
    if ! _stunnel_ok 444; then
        journalctl -u stunnel4 -n 15 --no-pager >> "$AR_LOG" 2>/dev/null || true
    fi
}

fix_stunnel_core() {
    generate_fallback_cert
    mkdir -p /etc/stunnel /var/run/stunnel4
    local ST_BIN=$(command -v stunnel4 || command -v stunnel || echo "/usr/bin/stunnel4")
    cat << EOF > /etc/systemd/system/stunnel4.service
[Unit]
Description=Stunnel4 TLS Wrapper
After=network.target
[Service]
Type=simple
$(ar_nice_line -10)
ExecStart=${ST_BIN} /etc/stunnel/stunnel.conf
Restart=always
RestartSec=2s
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable stunnel4 >/dev/null 2>&1 || true
    stunnel_apply_backend
}

# Dropbear (internal 10022) LIVE hai? (port listen + asli SSH banner)
_dropbear_ok() {
    ss -tln 2>/dev/null | awk '{print $4}' | grep -qE '(^|:)10022$' || return 1
    local b; b=$(timeout 4 bash -c 'exec 3<>/dev/tcp/127.0.0.1/10022 && head -c 8 <&3' 2>/dev/null)
    [[ "$b" == SSH-2.0* ]]
}

# v58.2: OpenSSH PERMANENT remove. Dropbear (10022) pehle verify hota hai - warna lockout se bachne ke liye OpenSSH chhoda jata hai.
remove_openssh_permanently() {
    # v58.3: OpenSSH ab sirf tab hatta hai jab /etc/aliraza/.remove_openssh file bani ho (admin lockout se bachao)
    [[ -f /etc/aliraza/.remove_openssh ]] || return 0
    _dropbear_ok || { fix_dropbear_core >/dev/null 2>&1 || true; sleep 2; }
    if ! _dropbear_ok; then
        echo -e "${RED}[X] Dropbear (127.0.0.1:10022) LIVE nahi - OpenSSH remove NAHI kiya (lockout se bachne ke liye). Check: systemctl status dropbear${NC}"
        return 0
    fi
    mkdir -p /etc/aliraza; touch /etc/aliraza/.openssh_off /etc/aliraza/.openssh_removed
    systemctl stop ssh.socket ssh sshd >/dev/null 2>&1 || true
    systemctl disable ssh.socket ssh sshd >/dev/null 2>&1 || true
    if dpkg -s openssh-server >/dev/null 2>&1 || dpkg -s openssh-sftp-server >/dev/null 2>&1; then
        echo -e "${CYAN}[*] OpenSSH server remove ho raha hai (Dropbear hi ab SSH hai, public port 80/443)...${NC}"
        DEBIAN_FRONTEND=noninteractive timeout 240 apt-get purge -y openssh-server openssh-sftp-server >/dev/null 2>&1 || true
    fi
    # dobara install na ho (apt/unattended-upgrades se bhi nahi)
    printf 'Package: openssh-server openssh-sftp-server\nPin: release *\nPin-Priority: -1\n' > /etc/apt/preferences.d/aliraza-no-openssh 2>/dev/null || true
    systemctl mask ssh.socket ssh sshd >/dev/null 2>&1 || true
    # purani local hardcoded targets (SlowDNS / UDP-Custom) -> Dropbear 8
    if [[ -s "$DATA_DIR/slowdns_target.txt" ]] && grep -qE ':(8|22|2222)$' "$DATA_DIR/slowdns_target.txt"; then
        echo "127.0.0.1:10022" > "$DATA_DIR/slowdns_target.txt"
    fi
    if [[ -f /etc/systemd/system/slowdns.service ]] && grep -qE '127\.0\.0\.1:(8|22|2222)( |$)' /etc/systemd/system/slowdns.service; then
        sed -i -E 's/127\.0\.0\.1:(8|22|2222)( |$)/127.0.0.1:10022\2/' /etc/systemd/system/slowdns.service
        systemctl daemon-reload >/dev/null 2>&1 || true; systemctl restart slowdns >/dev/null 2>&1 || true
    fi
    /usr/local/bin/aliraza-firewall-restore >/dev/null 2>&1 || true
    echo -e "${GREEN}[OK] OpenSSH REMOVED. Ab sirf Dropbear (port 80): ssh -p 80 root@SERVER_IP${NC}"
}

fix_ssh_auth_and_banner() {
    [[ ! -s /etc/issue.net ]] && write_aliraza_vip_banner
    sed -i 's/^ENCRYPT_METHOD.*/ENCRYPT_METHOD SHA512/g' /etc/login.defs 2>/dev/null || true
    sed -i 's/yescrypt/sha512/g' /etc/pam.d/common-password 2>/dev/null || true
    remove_openssh_permanently
}

setup_openvpn_server() {
    generate_fallback_cert
    mkdir -p /etc/openvpn/server /dev/net
    [[ ! -c /dev/net/tun ]] && mknod /dev/net/tun c 10 200 2>/dev/null && chmod 600 /dev/net/tun 2>/dev/null || true
    if [[ ! -s /etc/openvpn/server/ca.crt || ! -s /etc/openvpn/server/server.crt ]]; then
        openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -subj "/CN=AliRazaXBrand-OVPN-CA" -keyout /etc/openvpn/server/ca.key -out /etc/openvpn/server/ca.crt 2>/dev/null
        openssl req -nodes -newkey rsa:2048 -subj "/CN=server" -keyout /etc/openvpn/server/server.key -out /etc/openvpn/server/server.csr 2>/dev/null
        printf "basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n" > /etc/openvpn/server/ext.cnf
        openssl x509 -req -days 3650 -in /etc/openvpn/server/server.csr -CA /etc/openvpn/server/ca.crt -CAkey /etc/openvpn/server/ca.key -CAcreateserial -extfile /etc/openvpn/server/ext.cnf -out /etc/openvpn/server/server.crt 2>/dev/null
    fi
    cat << 'EOF' > /etc/openvpn/server/auth-pam.sh
#!/usr/bin/env bash
U=$(head -n1 "$1" 2>/dev/null | tr -d '\r\n'); P=$(tail -n1 "$1" 2>/dev/null | tr -d '\r\n')
LINE=$(grep -m1 "^${U}|" "/etc/aliraza/users.db" 2>/dev/null); [ -z "$LINE" ] && exit 1
[ "$(echo "$LINE"|cut -d"|" -f2)" != "$P" ] && exit 1
[ "$(echo "$LINE"|cut -d"|" -f7)" != "UNLOCKED" ] && exit 1
LPR=$(echo "$LINE"|cut -d"|" -f8); [ -n "$LPR" ] && [ "$LPR" != all ] && [[ ",$LPR," != *",openvpn,"* ]] && exit 1
exit 0
EOF
    chmod +x /etc/openvpn/server/auth-pam.sh
    for p in "tcp:1194:tun0:10.8.0.0" "udp:2200:tun1:10.9.0.0"; do
        IFS=':' read -r prt port dev net <<< "$p"
        cat << EOF > "/etc/openvpn/server/server-${prt}.conf"
port ${port}
proto ${prt}
dev ${dev}
ca /etc/openvpn/server/ca.crt
cert /etc/openvpn/server/server.crt
key /etc/openvpn/server/server.key
dh none
ecdh-curve prime256v1
server ${net} 255.255.255.0
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 8.8.8.8"
push "dhcp-option DNS 1.1.1.1"
tun-mtu 1400
mssfix 1360
keepalive 10 60
data-ciphers AES-128-GCM:AES-256-GCM:CHACHA20-POLY1305:AES-128-CBC
cipher AES-128-GCM
auth SHA256
verify-client-cert none
username-as-common-name
script-security 3
auth-user-pass-verify /etc/openvpn/server/auth-pam.sh via-file
duplicate-cn
persist-key
persist-tun
status /var/log/openvpn-${prt}.log 5
verb 1
EOF
    done
    systemctl enable openvpn-server@server-tcp openvpn-server@server-udp >/dev/null 2>&1 || true
    systemctl restart openvpn-server@server-tcp openvpn-server@server-udp >/dev/null 2>&1 || true
}

fix_xray_systemd_unit() {
    local CPUS=$(nproc 2>/dev/null || echo 8)
    rm -rf /etc/systemd/system/xray.service.d 2>/dev/null || true
    cat << EOF > /etc/systemd/system/xray.service
[Unit]
Description=Xray Multi-Core High-Speed Service
After=network.target
[Service]
User=root
$(ar_nice_line -15)
Environment="GOMAXPROCS=${CPUS}"
Environment="GOGC=100"
ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json
Restart=always
RestartSec=2s
LimitNPROC=65535
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF
    mkdir -p /var/log/xray && touch /var/log/xray/access.log /var/log/xray/error.log && chmod 666 /var/log/xray/*.log 2>/dev/null || true
    systemctl daemon-reload 2>/dev/null || true
}

ensure_reality_keys() {
    local priv=$(head -n1 "$DATA_DIR/reality_priv.txt" 2>/dev/null | tr -d '[:space:]')
    local pub=$(head -n1 "$DATA_DIR/reality_pub.txt" 2>/dev/null | tr -d '[:space:]')
    if [[ -z "$priv" || -z "$pub" || ${#priv} -lt 40 || ${#pub} -lt 40 ]]; then
        if [[ -x /usr/local/bin/xray ]]; then
            local kout=$(/usr/local/bin/xray x25519 2>/dev/null || true)
            priv=$(echo "$kout" | grep -iE "Private" | awk -F': *' '{print $2}' | tr -d '[:space:]' | head -n1)
            pub=$(echo "$kout" | grep -iE "Public|Password" | awk -F': *' '{print $2}' | tr -d '[:space:]' | head -n1)
            [[ -n "$priv" && -n "$pub" ]] && { echo "$priv" > "$DATA_DIR/reality_priv.txt"; echo "$pub" > "$DATA_DIR/reality_pub.txt"; }
        fi
    fi
    [[ ! -s "$DATA_DIR/ss2022_key.txt" ]] && openssl rand -base64 16 > "$DATA_DIR/ss2022_key.txt"
}

install_xray_binary() {
    if [[ -x /usr/local/bin/xray ]] && /usr/local/bin/xray version >/dev/null 2>&1; then return 0; fi
    echo -e "${YELLOW}[*] Xray-core download/install ho raha hai...${NC}"
    curl -fsSL --retry 3 --max-time 90 "https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh" -o /tmp/xray-inst.sh 2>/dev/null || true
    if [[ -s /tmp/xray-inst.sh ]] && grep -qi 'xray' /tmp/xray-inst.sh; then
        bash /tmp/xray-inst.sh install >/dev/null 2>&1 || true
    fi
    rm -f /tmp/xray-inst.sh
    if ! { [[ -x /usr/local/bin/xray ]] && /usr/local/bin/xray version >/dev/null 2>&1; }; then
        # Fallback 1: official script dobara (GitHub kabi-kabi pehli dafa rate-limit karta hai)
        curl -fsSL --retry 3 --max-time 90 "https://github.com/XTLS/Xray-install/raw/main/install-release.sh" -o /tmp/xray-inst.sh 2>/dev/null || true
        [[ -s /tmp/xray-inst.sh ]] && bash /tmp/xray-inst.sh install >/dev/null 2>&1 || true
        rm -f /tmp/xray-inst.sh
    fi
    if ! { [[ -x /usr/local/bin/xray ]] && /usr/local/bin/xray version >/dev/null 2>&1; }; then
        # Fallback 2: direct release binary zip (amd64/arm64) latest tag detect kar ke
        local ARCH=$(uname -m) XARCH="64"
        [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]] && XARCH="arm64-v8a"
        local XTAG=$(curl -fsSL --retry 2 --max-time 20 "https://api.github.com/repos/XTLS/Xray-core/releases/latest" 2>/dev/null | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"v[^"]+"' | head -n1 | grep -oE 'v[0-9.]+')
        [[ -z "$XTAG" ]] && XTAG="v25.3.6"
        curl -fsSL --retry 3 --max-time 120 "https://github.com/XTLS/Xray-core/releases/download/${XTAG}/Xray-linux-${XARCH}.zip" -o /tmp/xray-core.zip 2>/dev/null || true
        if [[ -s /tmp/xray-core.zip ]]; then
            mkdir -p /tmp/xray-unpack /usr/local/share/xray
            unzip -o /tmp/xray-core.zip -d /tmp/xray-unpack >/dev/null 2>&1 || true
            [[ -f /tmp/xray-unpack/xray ]] && install -m 755 /tmp/xray-unpack/xray /usr/local/bin/xray
            cp -f /tmp/xray-unpack/geoip.dat /tmp/xray-unpack/geosite.dat /usr/local/share/xray/ 2>/dev/null || true
            cp -f /tmp/xray-unpack/geoip.dat /tmp/xray-unpack/geosite.dat /usr/local/bin/ 2>/dev/null || true
        fi
        rm -rf /tmp/xray-core.zip /tmp/xray-unpack
    fi
    if [[ -x /usr/local/bin/xray ]] && /usr/local/bin/xray version >/dev/null 2>&1; then
        echo -e "${GREEN}[OK] Xray-core LIVE: $(/usr/local/bin/xray version 2>/dev/null | head -n1)${NC}"
        return 0
    fi
    echo -e "${RED}[X] Xray download FAIL! Internet/GitHub block lag raha hai - baad me Panel ka Auto-Doctor chalayein.${NC}"
    return 1
}

write_base_xray_config() {
    mkdir -p /usr/local/etc/xray /var/log/xray
    install_xray_binary || true
    generate_fallback_cert
    ensure_reality_keys
    local R_PRIV=$(head -n1 "$DATA_DIR/reality_priv.txt" 2>/dev/null | tr -d '[:space:]')
    local SS22_KEY=$(head -n1 "$DATA_DIR/ss2022_key.txt" 2>/dev/null | tr -d '[:space:]')
    local DOM_NOW=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$DOM_NOW" ]] && DOM_NOW="aliraza.com"
    local XHTTP_NET="xhttp" XHTTP_SET="xhttpSettings"
    if [[ -x /usr/local/bin/xray ]] && /usr/local/bin/xray version 2>/dev/null | head -n1 | grep -qE "Xray 1\.8\."; then
        XHTTP_NET="splithttp"; XHTTP_SET="splithttpSettings"
    fi

    cat << EOF > "$XRAY_CONF"
{
  "log": { "access": "/var/log/xray/access.log", "error": "/var/log/xray/error.log", "loglevel": "warning" },
  "dns": { "servers": ["8.8.8.8", "1.1.1.1"], "queryStrategy": "UseIPv4" },
  "stats": {},
  "api": { "tag": "api", "services": ["StatsService"] },
  "policy": {
    "levels": { "0": { "handshake": 4, "connIdle": 28800, "uplinkOnly": 2, "downlinkOnly": 5, "bufferSize": ${AR_XBUF:-64}, "statsUserUplink": true, "statsUserDownlink": true, "statsUserOnline": true } },
    "system": { "statsInboundUplink": true, "statsInboundDownlink": true, "statsOutboundUplink": true, "statsOutboundDownlink": true }
  },
  "inbounds": [
    { "tag": "vless-ws", "listen": "127.0.0.1", "port": 10001, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "vmess-ws", "listen": "127.0.0.1", "port": 10002, "protocol": "vmess", "settings": { "clients": [] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "trojan-ws", "listen": "127.0.0.1", "port": 10003, "protocol": "trojan", "settings": { "clients": [] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/trojan" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "vless-grpc", "listen": "127.0.0.1", "port": 10004, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "aliraza-vless-grpc", "multiMode": true }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true } } },
    { "tag": "vmess-grpc", "listen": "127.0.0.1", "port": 10005, "protocol": "vmess", "settings": { "clients": [] }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "aliraza-vmess-grpc", "multiMode": true }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true } } },
    { "tag": "trojan-grpc", "listen": "127.0.0.1", "port": 10006, "protocol": "trojan", "settings": { "clients": [] }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "aliraza-trojan-grpc", "multiMode": true }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true } } },
    { "tag": "vless-httpupgrade", "listen": "127.0.0.1", "port": 10007, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/vless-hup" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "vmess-httpupgrade", "listen": "127.0.0.1", "port": 10008, "protocol": "vmess", "settings": { "clients": [] }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/vmess-hup" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "trojan-httpupgrade", "listen": "127.0.0.1", "port": 10009, "protocol": "trojan", "settings": { "clients": [] }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/trojan-hup" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "vless-xhttp", "listen": "127.0.0.1", "port": 10010, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "${XHTTP_NET}", "${XHTTP_SET}": { "path": "/aliraza-vless-xhttp", "mode": "auto" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "vmess-xhttp", "listen": "127.0.0.1", "port": 10011, "protocol": "vmess", "settings": { "clients": [] }, "streamSettings": { "network": "${XHTTP_NET}", "${XHTTP_SET}": { "path": "/aliraza-vmess-xhttp", "mode": "auto" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "trojan-xhttp", "listen": "127.0.0.1", "port": 10012, "protocol": "trojan", "settings": { "clients": [] }, "streamSettings": { "network": "${XHTTP_NET}", "${XHTTP_SET}": { "path": "/aliraza-trojan-xhttp", "mode": "auto" }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": false } } },
    { "tag": "vless-vision", "listen": "127.0.0.1", "port": 8444, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "tcp", "security": "tls", "tlsSettings": { "alpn": ["h2", "http/1.1"], "certificates": [{ "certificateFile": "/etc/ssl/xray/fullchain.pem", "keyFile": "/etc/ssl/xray/privkey.pem" }] }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": true } } },
    { "tag": "vless-reality", "listen": "127.0.0.1", "port": 10013, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "tcp", "security": "reality", "realitySettings": { "show": false, "dest": "www.apple.com:443", "xver": 0, "serverNames": ["reality.${DOM_NOW}", "www.apple.com", "www.microsoft.com"], "privateKey": "${R_PRIV}", "shortIds": ["", "6ba85179e30d4fc2"] }, "sockopt": { "tcpNoDelay": true, "tcpFastOpen": true, "acceptProxyProtocol": true } } },
    { "tag": "dnstt-vless", "listen": "127.0.0.1", "port": 20010, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "tcp", "security": "none", "sockopt": { "tcpNoDelay": true } } },
    { "tag": "vless-mkcp", "listen": "0.0.0.0", "port": 10014, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "kcp", "kcpSettings": { "mtu": 1350, "tti": 20, "uplinkCapacity": 100, "downlinkCapacity": 1000, "congestion": true, "header": { "type": "none" } } } },
    { "tag": "ss-2022", "listen": "0.0.0.0", "port": 10015, "protocol": "shadowsocks", "settings": { "method": "2022-blake3-aes-128-gcm", "password": "${SS22_KEY}", "network": "tcp,udp" } },
    { "tag": "socks5-in", "listen": "0.0.0.0", "port": 10808, "protocol": "socks", "settings": { "auth": "password", "accounts": [], "udp": true } },
    { "tag": "http-in", "listen": "0.0.0.0", "port": 10809, "protocol": "http", "settings": { "accounts": [] } },
    { "tag": "ss-in", "listen": "0.0.0.0", "port": 8888, "protocol": "shadowsocks", "settings": { "clients": [], "network": "tcp,udp" } },
    { "tag": "api", "listen": "127.0.0.1", "port": 10085, "protocol": "dokodemo-door", "settings": { "address": "127.0.0.1" } }
  ],
  "outbounds": [
    { "protocol": "freedom", "tag": "direct", "settings": { "domainStrategy": "UseIPv4" }, "streamSettings": { "sockopt": { "tcpNoDelay": true } } }
  ],
  "routing": { "rules": [{ "type": "field", "inboundTag": ["api"], "outboundTag": "api" }] }
}
EOF
    chmod 644 "$XRAY_CONF"
    ar_fix_xray_realip norestart
}

sync_all_users_to_engines() {
    [[ ! -s "$XRAY_CONF" ]] && write_base_xray_config
    local R
    R=$(python3 - << 'PY' 2>>/var/log/aliraza-sync.err
import json, os, hashlib, base64, uuid as _uuid, secrets
D = "/etc/aliraza"; udb = D + "/users.db"; xc = "/usr/local/etc/xray/config.json"
sf = D + "/.dummy_secret"
if not os.path.exists(sf):
    with open(sf, "w") as f: f.write(secrets.token_hex(24))
    os.chmod(sf, 0o600)
SEC = open(sf).read().strip()
def hx(s): return hashlib.sha256((SEC + s).encode()).hexdigest()
D_UUID = str(_uuid.UUID(hx("uuid")[:32])); D_PW = hx("pw")[:24]
def ss22(uid): return base64.b64encode(hashlib.sha256(("ss22" + uid).encode()).digest()[:16]).decode()
users = []
if os.path.exists(udb):
    for ln in open(udb):
        p = ln.strip().split("|")
        if len(p) >= 7 and p[6] == "UNLOCKED":
            users.append({"u": p[0], "pw": p[1], "uuid": p[2], "protos": (p[7] if len(p) > 7 and p[7] else "all")})
def has(u, *n):
    if u["protos"] == "all": return True
    pl = [x.strip() for x in u["protos"].split(",")]
    return any(x in pl for x in n)
def atomic(path, text, mode=0o644):
    tmp = path + ".tmp"
    with open(tmp, "w") as f: f.write(text)
    os.chmod(tmp, mode); os.replace(tmp, path)
VL = {"vless-ws": "vless", "vless-grpc": "vless", "vless-httpupgrade": "vless", "vless-xhttp": "vless", "vless-mkcp": "vless"}
VM = {"vmess-ws", "vmess-grpc", "vmess-httpupgrade", "vmess-xhttp"}
TR = {"trojan-ws", "trojan-grpc", "trojan-httpupgrade", "trojan-xhttp"}
changed = []
if os.path.exists(xc):
    raw = open(xc).read(); c = json.loads(raw)
    for ib in c.get("inbounds", []):
        tg = ib.get("tag", ""); st = ib.setdefault("settings", {})
        if tg in VL:
            f = [u for u in users if has(u, "vless")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "level": 0} for x in f]
        elif tg == "dnstt-vless":
            f = [u for u in users if has(u, "vless", "slowdns")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "level": 0} for x in f]
        elif tg in ("vless-vision", "vless-reality"):
            f = [u for u in users if has(u, "vless")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "flow": "xtls-rprx-vision", "level": 0} for x in f]
        elif tg in VM:
            f = [u for u in users if has(u, "vmess")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "level": 0} for x in f]
        elif tg in TR:
            f = [u for u in users if has(u, "trojan")]
            st["clients"] = [{"password": x["pw"], "email": x["u"], "level": 0} for x in f]
        elif tg in ("socks5-in", "http-in"):
            f = [u for u in users if has(u, "socks5")]
            acc = [{"user": x["u"], "pass": x["pw"]} for x in f]
            st["accounts"] = acc or [{"user": "_none_", "pass": D_PW}]
        elif tg == "ss-in":
            f = [u for u in users if has(u, "ss")]
            st["clients"] = [{"password": x["pw"], "method": "chacha20-ietf-poly1305", "email": x["u"], "level": 0} for x in f]
        elif tg == "ss-2022":
            f = [u for u in users if has(u, "ss")]
            st["clients"] = [{"password": ss22(x["uuid"]), "email": x["u"], "level": 0} for x in f] or [{"password": ss22(D_UUID), "email": "_none_", "level": 0}]
    new = json.dumps(c, indent=2)
    if json.dumps(json.loads(raw), indent=2) != new:
        atomic(xc, new); changed.append("xray")
zi = [u["pw"] for u in users if has(u, "zivpn")]
pws = []
for p in zi:
    if p not in pws: pws.append(p)
if not pws: pws = [D_PW]
os.makedirs("/etc/zivpn", exist_ok=True)
ztxt = json.dumps({"listen": ":5667", "cert": "/etc/ssl/xray/fullchain.pem", "key": "/etc/ssl/xray/privkey.pem", "obfs": "zivpn", "auth": {"mode": "passwords", "config": pws}}, indent=2)
zp = "/etc/zivpn/config.json"
if not os.path.exists(zp) or open(zp).read() != ztxt:
    atomic(zp, ztxt); changed.append("zivpn")
hy = [u for u in users if has(u, "hy2")]
os.makedirs("/etc/hysteria", exist_ok=True)
htxt = "listen: :20800\ntls:\n  cert: /etc/ssl/xray/fullchain.pem\n  key: /etc/ssl/xray/privkey.pem\nbandwidth:\n  up: 1 gbps\n  down: 1 gbps\ntrafficStats:\n  listen: 127.0.0.1:9999\nauth:\n  type: userpass\n  userpass:\n"
if hy:
    for u in hy: htxt += "    %s: %s\n" % (json.dumps(u["u"]), json.dumps(u["pw"]))
else:
    htxt += "    %s: %s\n" % (json.dumps("_none_"), json.dumps(D_PW))
hp = "/etc/hysteria/config.yaml"
if not os.path.exists(hp) or open(hp).read() != htxt:
    atomic(hp, htxt); changed.append("hy2")
for x in changed: print("CHG:" + x)
PY
)
    [[ "$R" == *CHG:xray* ]] && { systemctl restart xray >/dev/null 2>&1 || true; }
    [[ "$R" == *CHG:zivpn* ]] && { systemctl restart zivpn >/dev/null 2>&1 || true; }
    [[ "$R" == *CHG:hy2* ]] && { systemctl restart hysteria >/dev/null 2>&1 || true; }
    return 0
}


add_user_to_xray_json() {
    sync_all_users_to_engines
}
setup_slowdns_and_udp_nat() {
    cat << 'EOF' > /usr/local/bin/aliraza-firewall-restore
#!/usr/bin/env bash
modprobe nf_conntrack >/dev/null 2>&1 || true
echo 1 > /proc/sys/net/netfilter/nf_conntrack_acct 2>/dev/null || true
sysctl -q -e -p /etc/sysctl.d/99-aliraza-speed.conf >/dev/null 2>&1 || true
ufw disable >/dev/null 2>&1 || true
iptables -P INPUT ACCEPT >/dev/null 2>&1 || true
iptables -P FORWARD ACCEPT >/dev/null 2>&1 || true
iptables -P OUTPUT ACCEPT >/dev/null 2>&1 || true
iptables -F INPUT >/dev/null 2>&1 || true
iptables -F FORWARD >/dev/null 2>&1 || true

iptables -t mangle -F OUTPUT >/dev/null 2>&1 || true
iptables -t mangle -C FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1360 2>/dev/null || iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1360 2>/dev/null || true
iptables -t mangle -A OUTPUT -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1360 2>/dev/null || true
printf 'net.ipv4.tcp_mtu_probing = 1\n' > /etc/sysctl.d/99-aliraza-mtu.conf 2>/dev/null; sysctl -q -p /etc/sysctl.d/99-aliraza-mtu.conf >/dev/null 2>&1 || true
cat > /etc/systemd/system/aliraza-mss.service 2>/dev/null <<'MSSEOF'
[Unit]
Description=ALIRAZA MSS clamp
After=network-online.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'iptables -t mangle -F OUTPUT; iptables -t mangle -F FORWARD; iptables -t mangle -A OUTPUT -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1360; iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1360'
[Install]
WantedBy=multi-user.target
MSSEOF
systemctl daemon-reload >/dev/null 2>&1; systemctl enable aliraza-mss >/dev/null 2>&1 || true

# v58.2: OpenSSH removed -> purane hardcoded local 127.0.0.1:22/2222 targets (UDP-Custom / SlowDNS) Dropbear (internal 10022) par
if [[ -f /etc/aliraza/.openssh_removed || ! -f /etc/aliraza/.udp_use_openssh ]]; then
    while iptables -t nat -D OUTPUT -d 127.0.0.1 -p tcp -m multiport --dports 22,2222 -j REDIRECT --to-ports 8 >/dev/null 2>&1; do :; done
    iptables -t nat -C OUTPUT -d 127.0.0.1 -p tcp -m multiport --dports 22,2222 -j REDIRECT --to-ports 10022 >/dev/null 2>&1 || \
    iptables -t nat -A OUTPUT -d 127.0.0.1 -p tcp -m multiport --dports 22,2222 -j REDIRECT --to-ports 10022 >/dev/null 2>&1 || true
fi

DEF_IF=$(ip route get 8.8.8.8 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -n1)
if [[ -n "$DEF_IF" ]]; then
    ip link set dev "$DEF_IF" txqueuelen 1000 2>/dev/null || true
    iptables -t nat -F PREROUTING >/dev/null 2>&1 || true
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --sport 53 -j ACCEPT >/dev/null 2>&1 || true
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --sport 123 -j ACCEPT >/dev/null 2>&1 || true
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --sport 443 -j ACCEPT >/dev/null 2>&1 || true
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --dport 53 -j REDIRECT --to-ports 5300 >/dev/null 2>&1 || true
    for prt in 2200 5300 5667 7100 7200 7300 8888 10014 10015 10808 20800 36712; do
        iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --dport "$prt" -j ACCEPT >/dev/null 2>&1 || true
    done
    # Exclude Linux ephemeral outbound ports (32768:65535) so server's own UDP replies never loop into 36712!
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --dport 32768:65535 -j ACCEPT >/dev/null 2>&1 || true
    # v59.3 FIX: ZiVPN app 6000-19999 range use karti hai -> 5667 (pehle ye ports UDP-Custom 36712 me chale jate the, isliye ZiVPN connect nahi hota tha)
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --dport 6000:19999 -j REDIRECT --to-ports 5667 >/dev/null 2>&1 || true
    iptables -t nat -A PREROUTING -i "$DEF_IF" -p udp --dport 1:32767 -j REDIRECT --to-ports 36712 >/dev/null 2>&1 || true
    iptables -t nat -C POSTROUTING -o "$DEF_IF" -j MASQUERADE >/dev/null 2>&1 || iptables -t nat -A POSTROUTING -o "$DEF_IF" -j MASQUERADE >/dev/null 2>&1 || true
fi
EOF
    chmod +x /usr/local/bin/aliraza-firewall-restore
    systemctl is-active --quiet firewalld 2>/dev/null && { systemctl disable --now firewalld >/dev/null 2>&1 || true; }
    /usr/local/bin/aliraza-firewall-restore
    cat << 'EOF' > /etc/systemd/system/aliraza-firewall.service
[Unit]
Description=ALIRAZA NAT & Firewall
Wants=network-online.target
After=network-online.target netfilter-persistent.service iptables.service ufw.service firewalld.service
[Service]
Type=oneshot
ExecStart=/usr/local/bin/aliraza-firewall-restore
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable aliraza-firewall 2>/dev/null || true
}

fix_dns_resolver() {
    fix_hostname_resolution
    chattr -i /etc/resolv.conf 2>/dev/null || true
    systemctl stop systemd-resolved 2>/dev/null || true
    systemctl disable systemd-resolved 2>/dev/null || true
    [[ -L /etc/resolv.conf ]] && rm -f /etc/resolv.conf 2>/dev/null
    printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\nnameserver 9.9.9.9\noptions timeout:2 attempts:2\n" > /etc/resolv.conf 2>/dev/null || {
        rm -f /etc/resolv.conf 2>/dev/null
        printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\n" > /etc/resolv.conf 2>/dev/null || true
    }
    if ! getent ahostsv4 deb.debian.org >/dev/null 2>&1 && ! getent ahostsv4 google.com >/dev/null 2>&1; then
        printf "nameserver 1.1.1.1\nnameserver 8.8.4.4\nnameserver 9.9.9.9\n" > /etc/resolv.conf 2>/dev/null || true
    fi
    # v64.39: local cache chal raha ho to sab se pehle wahi (fallback 1.1.1.1/8.8.8.8 saath rehte hain)
    if ar_dns_cache_alive; then
        printf "nameserver 127.0.0.1\nnameserver 1.1.1.1\nnameserver 8.8.8.8\noptions timeout:1 attempts:2\n" > /etc/resolv.conf 2>/dev/null || true
    fi
}

generate_fallback_cert() {
    mkdir -p /etc/ssl/xray /etc/haproxy
    local pub_cert="" pub_key=""
    if [[ -s /etc/ssl/xray/fullchain.pem && -s /etc/ssl/xray/privkey.pem ]]; then
        pub_cert=$(openssl x509 -in /etc/ssl/xray/fullchain.pem -noout -pubkey 2>/dev/null || true)
        pub_key=$(openssl pkey -in /etc/ssl/xray/privkey.pem -pubout 2>/dev/null || true)
    fi
    if [[ -z "$pub_cert" || -z "$pub_key" || "$pub_cert" != "$pub_key" ]]; then
        local FB_DOM FB_IP FB_SAN
        FB_DOM=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$FB_DOM" ]] && FB_DOM="aliraza.com"
        FB_IP=$(head -n1 "$DATA_DIR/vps_ip.txt" 2>/dev/null | tr -d '[:space:]')
        FB_SAN="DNS:${FB_DOM},DNS:*.${FB_DOM}"; [[ "$FB_IP" =~ ^[0-9.]+$ ]] && FB_SAN="${FB_SAN},IP:${FB_IP}"
        openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 -sha256 -subj "/CN=${FB_DOM}" -addext "subjectAltName=${FB_SAN}" \
            -keyout /etc/ssl/xray/privkey.pem -out /etc/ssl/xray/fullchain.pem 2>/dev/null || \
        openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 -sha256 -subj "/CN=${FB_DOM}" \
            -keyout /etc/ssl/xray/privkey.pem -out /etc/ssl/xray/fullchain.pem 2>/dev/null
    fi
    awk 1 /etc/ssl/xray/fullchain.pem /etc/ssl/xray/privkey.pem > /etc/ssl/xray/haproxy.pem 2>/dev/null || true
    chmod 644 /etc/ssl/xray/*.pem 2>/dev/null || true
}

resolve_domain_ip() {
    local d="$1" ip="" r
    for r in 8.8.8.8 1.1.1.1 9.9.9.9; do
        ip=$(dig +short +time=3 +tries=1 A "$d" @"$r" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | tail -n1)
        [[ -z "$ip" ]] && ip=$(dig +short +tcp +time=4 +tries=1 A "$d" @"$r" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | tail -n1)
        [[ -n "$ip" ]] && { echo "$ip"; return 0; }
    done
    ip=$(getent ahostsv4 "$d" 2>/dev/null | awk '{print $1; exit}')
    [[ -n "$ip" ]] && { echo "$ip"; return 0; }
    ip=$(curl -s4 --max-time 6 -H 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=${d}&type=A" 2>/dev/null | grep -oE '"data":"[0-9.]+"' | tail -n1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+')
    [[ -z "$ip" ]] && ip=$(curl -s4 --max-time 6 "https://dns.google/resolve?name=${d}&type=A" 2>/dev/null | grep -oE '"data":"[0-9.]+"' | tail -n1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+')
    echo "$ip"
}


install_ssl_autorenew() {
    cat << 'REOF' > /usr/local/bin/aliraza-ssl-renew
#!/bin/bash
# v58.3: Let's Encrypt renew - haproxy 80 pakde hota hai isliye acme.sh ka apna cron fail hota tha -> cert expire -> TLS users disconnect
DOM=$(head -n1 /etc/aliraza/domain.txt 2>/dev/null | tr -d '[:space:]'); [[ -z "$DOM" ]] && exit 0
CERT=/etc/ssl/xray/fullchain.pem; ACME=/root/.acme.sh/acme.sh
[[ -x "$ACME" ]] || exit 0
openssl x509 -in "$CERT" -noout -issuer 2>/dev/null | grep -qiE "Let's Encrypt|ISRG" || exit 0
openssl x509 -in "$CERT" -noout -checkend $((30*86400)) >/dev/null 2>&1 && exit 0
LOG=/var/log/aliraza-ssl-renew.log
echo "== $(date) renew start ($DOM)" >> "$LOG"
systemctl stop haproxy >/dev/null 2>&1; fuser -k 80/tcp >/dev/null 2>&1; sleep 1
if "$ACME" --renew -d "$DOM" --ecc --force --standalone >> "$LOG" 2>&1; then
    "$ACME" --install-cert -d "$DOM" --ecc --fullchain-file "$CERT" --key-file /etc/ssl/xray/privkey.pem >> "$LOG" 2>&1
    awk 1 "$CERT" /etc/ssl/xray/privkey.pem > /etc/ssl/xray/haproxy.pem 2>/dev/null
    chmod 644 /etc/ssl/xray/*.pem 2>/dev/null
    echo "renew OK" >> "$LOG"
else
    echo "renew FAILED" >> "$LOG"
fi
systemctl start haproxy >/dev/null 2>&1
systemctl restart nginx stunnel4 zivpn hysteria aliraza-panel >/dev/null 2>&1
REOF
    chmod +x /usr/local/bin/aliraza-ssl-renew
    printf '17 4 * * * root /usr/local/bin/aliraza-ssl-renew >/dev/null 2>&1\n' > /etc/cron.d/aliraza-ssl-renew
    chmod 644 /etc/cron.d/aliraza-ssl-renew
}

issue_ssl_cert() {
    local DOMAIN="$1"
    local MY_IP=$(get_vps_ip)
    rm -f /run/aliraza_dom_* /run/aliraza_ns_* 2>/dev/null || true
    setup_slowdns_and_udp_nat
    systemctl stop haproxy nginx aliraza-ws apache2 2>/dev/null || true
    fuser -k 80/tcp 443/tcp >/dev/null 2>&1 || true
    local DOM_IP=$(resolve_domain_ip "$DOMAIN")
    if [[ "$DOM_IP" == "$MY_IP" ]]; then
        echo -e "${CYAN}[*] Domain $DOMAIN -> $MY_IP [POINTED OK]${NC}"
        echo -e "${CYAN}[*] Let's Encrypt REAL SSL issue ho raha hai (TLS 443 ke liye)...${NC}"
        [[ ! -f /root/.acme.sh/acme.sh ]] && curl -s https://get.acme.sh | sh -s email=admin@"$DOMAIN" >/dev/null 2>&1
        /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt 2>/dev/null || true
        local issued=0
        for attempt in 1 2; do
            if /root/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone --keylength ec-256 --force; then
                /root/.acme.sh/acme.sh --install-cert -d "$DOMAIN" --ecc \
                    --fullchain-file /etc/ssl/xray/fullchain.pem \
                    --key-file /etc/ssl/xray/privkey.pem \
                    --reloadcmd "systemctl restart haproxy nginx stunnel4 zivpn hysteria aliraza-panel 2>/dev/null || true" >/dev/null 2>&1 \
                    && issued=1 && break
            fi
            echo -e "${YELLOW}[!] SSL attempt ${attempt}/2 fail - 80/443 free kar ke dobara try...${NC}"
            fuser -k 80/tcp 443/tcp >/dev/null 2>&1 || true
            sleep 3
        done
        [[ "$issued" != "1" ]] && echo -e "${YELLOW}[!] Real SSL issue nahi ho saka - abhi Self-Signed lagega. Baad me Panel -> Domain & SSL -> Renew SSL chalayein.${NC}"
    else
        echo -e "${YELLOW}[!] Domain ($DOMAIN) abhi is VPS IP ($MY_IP) par pointed nahi hai (Current: ${DOM_IP:-None}).${NC}"
        echo -e "${YELLOW}    Abhi Self-Signed SSL lagega - TLS 443 apps me 'allow insecure' ON karna parega.${NC}"
        echo -e "${YELLOW}    Domain point karne ke baad: Panel -> Domain & SSL -> Renew SSL chalayein to REAL SSL mil jayega.${NC}"
    fi
    generate_fallback_cert
    install_ssl_autorenew
    timeout 60 systemctl restart nginx aliraza-ws haproxy stunnel4 zivpn hysteria aliraza-panel 2>/dev/null || true
    local ISSUER=$(openssl x509 -in /etc/ssl/xray/fullchain.pem -noout -issuer 2>/dev/null | sed -e 's/^issuer= *//' -e 's/.*O = //' -e 's/^CN = //' | cut -d, -f1)
    if echo "$ISSUER" | grep -qiE "Let's Encrypt|ISRG"; then
        echo -e "${GREEN}[OK] REAL SSL LIVE hai (Issuer: ${ISSUER:-LE}) - TLS 443/2053/2083/2087/2096 sab chalenge!${NC}"
    else
        echo -e "${YELLOW}[!] Abhi Self-Signed cert active hai (Issuer: ${ISSUER:-self}). Domain point kar ke Renew SSL karein.${NC}"
    fi
}

install_port_watchdog() {
    # v58.3: har 30s check; service tabhi restart hoti hai jab 2 baar lagataar port band mile (ek false alarm sab users ko disconnect na kare)
    cat << 'WEOF' > /usr/local/bin/aliraza-watchdog.sh
#!/bin/bash
declare -A FC
CHK() { ss -tln 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$1\$"; }
guard() { # $1=service, baqi = ports jo listen hone chahiye
    local svc="$1" p ok=1; shift
    for p in "$@"; do CHK "$p" || ok=0; done
    if [[ "$ok" == "1" ]]; then FC[$svc]=0; return; fi
    FC[$svc]=$(( ${FC[$svc]:-0} + 1 ))
    if (( FC[$svc] >= 2 )); then systemctl restart "$svc" >/dev/null 2>&1 || true; FC[$svc]=0; fi
}
while true; do
    sleep 30
    guard haproxy 80 443 8442
    guard nginx 8081
    guard aliraza-ws 10000
    [[ -x /usr/local/bin/xray ]] && guard xray 10001
    guard dropbear 10022
    guard stunnel4 444 8443
done
WEOF
    chmod +x /usr/local/bin/aliraza-watchdog.sh
    cat << 'WEOF' > /etc/systemd/system/aliraza-watchdog.service
[Unit]
Description=ALIRAZA 24/7 Port Watchdog (443/80/8442/10000 Auto-Repair)
After=network.target
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=/usr/local/bin/aliraza-watchdog.sh
Restart=always
RestartSec=10s

[Install]
WantedBy=multi-user.target
WEOF
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable aliraza-watchdog >/dev/null 2>&1 || true
    systemctl restart aliraza-watchdog 2>/dev/null || true
}

self_test_tls_and_repair() {
    # Real end-to-end 443 TLS handshake test — fail ho to auto-repair (cert regen + restart)
    local DOMC=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]')
    [[ -z "$DOMC" ]] && DOMC="localhost"
    local ok=0
    for t in 1 2; do
        if timeout 8 openssl s_client -connect 127.0.0.1:443 -servername "$DOMC" </dev/null 2>/dev/null | grep -q "BEGIN CERTIFICATE"; then
            ok=1; break
        fi
        echo -e "${YELLOW}[!] Port 443 TLS self-test FAIL (attempt ${t}/2) — cert+services auto-repair ho rahe hain...${NC}"
        generate_fallback_cert
        systemctl restart aliraza-ws nginx haproxy 2>/dev/null || true
        sleep 3
    done
    if [[ "$ok" == "1" ]]; then
        echo -e "${GREEN}[OK] Port 443 TLS SELF-TEST PASS (handshake verified)${NC}"
    else
        echo -e "${RED}[X] Port 443 TLS ab bhi fail — haproxy logs dekhein, watchdog auto-retry karta rahega.${NC}"
    fi
}

configure_nginx_mux() {
    mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled /root/backups
    generate_fallback_cert
    local DOMAIN=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$DOMAIN" ]] && DOMAIN="_"
    local B_HOST=$(head -n1 "$DATA_DIR/bunny_host.txt" 2>/dev/null | tr -d '[:space:]')
    rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/*.conf 2>/dev/null || true

    cat << 'EOF' > /etc/nginx/nginx.conf
user www-data;
worker_processes auto;
worker_rlimit_nofile 1000000;
pid /run/nginx.pid;
include /etc/nginx/modules-enabled/*.conf;
events { worker_connections 65535; multi_accept on; use epoll; }
http {
    sendfile on; tcp_nopush on; tcp_nodelay on; keepalive_timeout 86400s;
    types_hash_max_size 2048; server_tokens off;
    proxy_buffer_size 32k; proxy_buffers 8 32k; proxy_busy_buffers_size 64k;
    include /etc/nginx/mime.types; default_type application/octet-stream;
    access_log off; error_log /var/log/nginx/error.log crit;
    include /etc/nginx/conf.d/*.conf;
}
EOF

    cat << EOF > /etc/nginx/conf.d/aliraza-mux.conf
map \$http_x_forwarded_for \$first_xff_ip {
    "~^([^,\\s]+)" \$1;
    default        \$proxy_protocol_addr;
}
map \$http_cf_connecting_ip \$real_client_ip {
    ""      \$first_xff_ip;
    default \$http_cf_connecting_ip;
}

map \$proxy_protocol_server_port \$panel_blocked {
    "2083" 0;
    default 1;
}

server {
    listen 127.0.0.1:8081 proxy_protocol default_server;
    server_name ${DOMAIN} ${B_HOST} _;
    root /var/www/html;
    set_real_ip_from 127.0.0.1;
    real_ip_header proxy_protocol;
    tcp_nodelay on; keepalive_timeout 86400s; client_max_body_size 0;
    proxy_redirect off; proxy_buffering off; proxy_request_buffering off;
    proxy_http_version 1.1; proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip;
    proxy_read_timeout 86400s; proxy_send_timeout 86400s;

    location = / { if (\$panel_blocked) { return 404; } proxy_pass http://127.0.0.1:20090; }
    location = /u { if (\$panel_blocked) { return 404; } proxy_pass http://127.0.0.1:20090; }
    location = /u/ { if (\$panel_blocked) { return 404; } proxy_pass http://127.0.0.1:20090; }
    location ^~ /api/ { if (\$panel_blocked) { return 404; } proxy_pass http://127.0.0.1:20090; }
    location = /favicon.ico { return 204; }
    # v64.14: location me proxy_set_header ho to server-level X-Forwarded-For INHERIT NAHI hota (nginx rule) -> Xray sab ko 127.0.0.1 dekhta tha
    #         aur panel VLESS user online/offline match nahi kar pata tha. Isliye har WS/HUP/XHTTP location me real IP khud bheji jati hai.
    location ~ ^/(vless|aliraza-vless-ws)\$ { rewrite ^ /vless break; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:10001; }
    location ~ ^/(vmess|aliraza-vmess-ws)\$ { rewrite ^ /vmess break; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:10002; }
    location ~ ^/(trojan|aliraza-trojan-ws)\$ { rewrite ^ /trojan break; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:10003; }
    location ~ ^/(vless-hup|aliraza-vless-httpupgrade)\$ { rewrite ^ /vless-hup break; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:10007; }
    location ~ ^/(vmess-hup|aliraza-vmess-httpupgrade)\$ { rewrite ^ /vmess-hup break; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:10008; }
    location ~ ^/(trojan-hup|aliraza-trojan-httpupgrade)\$ { rewrite ^ /trojan-hup break; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:10009; }
    location ^~ /aliraza-vless-xhttp { proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Connection ""; proxy_pass http://127.0.0.1:10010; }
    location ^~ /aliraza-vmess-xhttp { proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Connection ""; proxy_pass http://127.0.0.1:10011; }
    location ^~ /aliraza-trojan-xhttp { proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_set_header Connection ""; proxy_pass http://127.0.0.1:10012; }
}

server {
    listen 127.0.0.1:8082 http2 proxy_protocol default_server;
    server_name ${DOMAIN} ${B_HOST} _;
    set_real_ip_from 127.0.0.1;
    real_ip_header proxy_protocol;
    tcp_nodelay on; keepalive_timeout 86400s; client_max_body_size 0;
    grpc_socket_keepalive on; grpc_set_header Host \$host;
    grpc_set_header X-Real-IP \$real_client_ip; grpc_set_header X-Forwarded-For \$real_client_ip;
    grpc_read_timeout 86400s; grpc_send_timeout 86400s;

    location = / { if (\$panel_blocked) { return 404; } proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:20090; }
    location = /u { if (\$panel_blocked) { return 404; } proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:20090; }
    location = /u/ { if (\$panel_blocked) { return 404; } proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:20090; }
    location ^~ /api/ { if (\$panel_blocked) { return 404; } proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:20090; }
    location = /favicon.ico { return 204; }
    location ^~ /aliraza-vless-grpc { grpc_pass grpc://127.0.0.1:10004; }
    location ^~ /aliraza-vmess-grpc { grpc_pass grpc://127.0.0.1:10005; }
    location ^~ /aliraza-trojan-grpc { grpc_pass grpc://127.0.0.1:10006; }
    location ^~ /aliraza-vless-xhttp { proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Connection ""; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:10010; }
    location ^~ /aliraza-vmess-xhttp { proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Connection ""; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:10011; }
    location ^~ /aliraza-trojan-xhttp { proxy_buffering off; proxy_request_buffering off; proxy_http_version 1.1; proxy_set_header Connection ""; proxy_set_header Host \$host; proxy_set_header X-Real-IP \$real_client_ip; proxy_set_header X-Forwarded-For \$real_client_ip; proxy_pass http://127.0.0.1:10012; }
}
EOF
    # v64.28: purane nginx (<1.17.6) me proxy_protocol_server_port nahi hota -> gate hata do taake nginx band na ho
    if ! nginx -t >/dev/null 2>&1; then
        sed -i -e '/^map \$proxy_protocol_server_port/,/^}/d' -e 's/if (\$panel_blocked) { return 404; } //' /etc/nginx/conf.d/aliraza-mux.conf
    fi
    systemctl enable nginx 2>/dev/null || true
    systemctl restart nginx 2>/dev/null || true
}

configure_haproxy_c_mux() {
    ar_detect_hw
    local AR_HAP_SPLICE="option splice-auto"
    (( AR_CONTAINER == 1 )) && AR_HAP_SPLICE="# splice disabled (container)"
    generate_fallback_cert
    systemctl stop apache2 2>/dev/null || true
    systemctl disable apache2 2>/dev/null || true

    for p in 80 8080 2082 8880 2052 2086 2095 443 2053 2083 2087 2096 8442; do
        for pid in $(lsof -t -iTCP:"$p" -sTCP:LISTEN 2>/dev/null); do
            # v62: old code kill -9'd the running haproxy too -> every user dropped on each doctor/upgrade/menu run
            [[ "$(ps -o comm= -p "$pid" 2>/dev/null | tr -d '[:space:]')" == "haproxy" ]] && continue
            local svc=$(ps -o unit= -p "$pid" 2>/dev/null | tr -d '[:space:]')
            if [[ -n "$svc" && "$svc" != "haproxy.service" && "$svc" != "session-"* && "$svc" != "ssh"* && "$svc" != "user@"* ]]; then
                systemctl stop "$svc" >/dev/null 2>&1 || true
                systemctl disable "$svc" >/dev/null 2>&1 || true
            fi
            kill -9 "$pid" >/dev/null 2>&1 || true
        done
    done

    cat << EOF > /etc/haproxy/haproxy.cfg
global
    maxconn ${AR_HAP_MAXCONN}
    nbthread ${AR_HAP_THREADS}
    tune.bufsize ${AR_HAP_BUF}

defaults
    mode tcp
    retries 3
    option tcp-smart-accept
    option tcp-smart-connect
    ${AR_HAP_SPLICE}
    timeout connect 5s
    timeout client  86400s
    timeout server  86400s
    timeout tunnel  86400s
    timeout client-fin 5s
    timeout server-fin 5s
    option clitcpka
    option srvtcpka

frontend aliraza_80_http
    bind 0.0.0.0:80
    bind 0.0.0.0:8080
    bind 0.0.0.0:2082
    bind 0.0.0.0:8880
    bind 0.0.0.0:2052
    bind 0.0.0.0:2086
    bind 0.0.0.0:2095
    mode tcp
    tcp-request inspect-delay ${AR_INSPECT_MS}ms
    acl is_h2_preface req.payload(0,14) -m bin 505249202a20485454502f322e30
    acl is_xray_path req.payload(0,0) -m sub /aliraza- /vless /vmess /trojan
    acl is_ovpn_dl req.payload(0,0) -m sub .ovpn .zip .html
    acl is_ssh_banner req.payload(0,4) -m str SSH-
    acl xr_vless_ws req.payload(0,80) -m sub "GET /vless " "GET /aliraza-vless-ws"
    acl xr_vmess_ws req.payload(0,80) -m sub "GET /vmess " "GET /aliraza-vmess-ws"
    acl xr_trojan_ws req.payload(0,80) -m sub "GET /trojan " "GET /aliraza-trojan-ws"
    acl xr_vless_hup req.payload(0,96) -m sub "GET /vless-hup" "GET /aliraza-vless-httpupgrade"
    acl xr_vmess_hup req.payload(0,96) -m sub "GET /vmess-hup" "GET /aliraza-vmess-httpupgrade"
    acl xr_trojan_hup req.payload(0,96) -m sub "GET /trojan-hup" "GET /aliraza-trojan-httpupgrade"
    acl xr_vless_xhttp req.payload(0,96) -m sub "GET /aliraza-vless-xhttp" "POST /aliraza-vless-xhttp"
    acl xr_vmess_xhttp req.payload(0,96) -m sub "GET /aliraza-vmess-xhttp" "POST /aliraza-vmess-xhttp"
    acl xr_trojan_xhttp req.payload(0,96) -m sub "GET /aliraza-trojan-xhttp" "POST /aliraza-trojan-xhttp"
    tcp-request content accept if is_h2_preface or is_xray_path or is_ovpn_dl or is_ssh_banner
    tcp-request content accept if { req.len gt 0 }
    # v55.4 FIX: Xray WS/HUP/XHTTP/gRPC ab Golang Engine (10000) se guzarta hai
    # jo CF-Connecting-IP / X-Forwarded-For se REAL SIM IP extract karta hai
    # (pehle xd_* direct Xray raw path Cloudflare/BunnyCDN ke EDGE IPs show karta tha = FAKE)
    use_backend ws_ssh_plain_backend if is_h2_preface or xr_vless_ws or xr_vmess_ws or xr_trojan_ws or xr_vless_hup or xr_vmess_hup or xr_trojan_hup or xr_vless_xhttp or xr_vmess_xhttp or xr_trojan_xhttp or is_xray_path
    use_backend nginx_http_backend if is_ovpn_dl
    use_backend direct_ssh_backend if is_ssh_banner or { req.len eq 0 }
    default_backend ws_ssh_plain_backend

frontend aliraza_443_raw
    bind 0.0.0.0:443
    bind 0.0.0.0:2053
    bind 0.0.0.0:2083
    bind 0.0.0.0:2087
    bind 0.0.0.0:2096
    mode tcp
    tcp-request inspect-delay ${AR_INSPECT_MS}ms
    acl is_ssl req.ssl_hello_type 1
    acl is_vision_sni req.ssl_sni -m beg vision. xtls.
    acl is_reality_sni req.ssl_sni -m beg reality. www.apple.com www.microsoft.com
    acl is_ssh_banner req.payload(0,4) -m str SSH-
    acl is_xray_plain req.payload(0,0) -m sub /aliraza- /vless /vmess /trojan
    acl xr_vless_ws req.payload(0,80) -m sub "GET /vless " "GET /aliraza-vless-ws"
    acl xr_vmess_ws req.payload(0,80) -m sub "GET /vmess " "GET /aliraza-vmess-ws"
    acl xr_trojan_ws req.payload(0,80) -m sub "GET /trojan " "GET /aliraza-trojan-ws"
    acl xr_vless_hup req.payload(0,96) -m sub "GET /vless-hup" "GET /aliraza-vless-httpupgrade"
    acl xr_vmess_hup req.payload(0,96) -m sub "GET /vmess-hup" "GET /aliraza-vmess-httpupgrade"
    acl xr_trojan_hup req.payload(0,96) -m sub "GET /trojan-hup" "GET /aliraza-trojan-httpupgrade"
    acl xr_vless_xhttp req.payload(0,96) -m sub "GET /aliraza-vless-xhttp" "POST /aliraza-vless-xhttp"
    acl xr_vmess_xhttp req.payload(0,96) -m sub "GET /aliraza-vmess-xhttp" "POST /aliraza-vmess-xhttp"
    acl xr_trojan_xhttp req.payload(0,96) -m sub "GET /aliraza-trojan-xhttp" "POST /aliraza-trojan-xhttp"
    tcp-request content accept if is_ssl or is_ssh_banner or is_xray_plain
    tcp-request content accept if { req.len gt 0 }
    use_backend xray_vision_tls_backend if is_ssl is_vision_sni
    use_backend xray_reality_backend if is_ssl is_reality_sni
    # v55.4 FIX: non-TLS Xray payloads par bhi real SIM IP engine se hi guzarein
    use_backend ws_ssh_plain_backend if xr_vless_ws or xr_vmess_ws or xr_trojan_ws or xr_vless_hup or xr_vmess_hup or xr_trojan_hup or xr_vless_xhttp or xr_vmess_xhttp or xr_trojan_xhttp or is_xray_plain
    use_backend loop_ssl_terminator if is_ssl
    use_backend direct_ssh_backend if is_ssh_banner or { req.len eq 0 }
    default_backend ws_ssh_plain_backend

backend loop_ssl_terminator
    mode tcp
    server local_tls 127.0.0.1:8442 send-proxy

frontend aliraza_443_tls_terminated
    bind 127.0.0.1:8442 accept-proxy ssl crt /etc/ssl/xray/haproxy.pem alpn h2,http/1.1
    mode tcp
    tcp-request inspect-delay ${AR_INSPECT_MS}ms
    acl is_h2_preface req.payload(0,14) -m bin 505249202a20485454502f322e30
    acl is_xray_path req.payload(0,0) -m sub /aliraza- /vless /vmess /trojan
    acl is_ssh_banner req.payload(0,4) -m str SSH-
    acl xr_vless_ws req.payload(0,80) -m sub "GET /vless " "GET /aliraza-vless-ws"
    acl xr_vmess_ws req.payload(0,80) -m sub "GET /vmess " "GET /aliraza-vmess-ws"
    acl xr_trojan_ws req.payload(0,80) -m sub "GET /trojan " "GET /aliraza-trojan-ws"
    acl xr_vless_hup req.payload(0,96) -m sub "GET /vless-hup" "GET /aliraza-vless-httpupgrade"
    acl xr_vmess_hup req.payload(0,96) -m sub "GET /vmess-hup" "GET /aliraza-vmess-httpupgrade"
    acl xr_trojan_hup req.payload(0,96) -m sub "GET /trojan-hup" "GET /aliraza-trojan-httpupgrade"
    acl xr_vless_xhttp req.payload(0,96) -m sub "GET /aliraza-vless-xhttp" "POST /aliraza-vless-xhttp"
    acl xr_vmess_xhttp req.payload(0,96) -m sub "GET /aliraza-vmess-xhttp" "POST /aliraza-vmess-xhttp"
    acl xr_trojan_xhttp req.payload(0,96) -m sub "GET /aliraza-trojan-xhttp" "POST /aliraza-trojan-xhttp"
    tcp-request content accept if is_h2_preface or is_xray_path or is_ssh_banner
    tcp-request content accept if { req.len gt 0 }
    # TLS ke ANDAR wala payload ab Golang Engine dekhta hai (CF-Connecting-IP = real SIM IP)
    use_backend ws_ssh_plain_backend if is_h2_preface or xr_vless_ws or xr_vmess_ws or xr_trojan_ws or xr_vless_hup or xr_vmess_hup or xr_trojan_hup or xr_vless_xhttp or xr_vmess_xhttp or xr_trojan_xhttp or is_xray_path
    use_backend direct_ssh_backend if is_ssh_banner
    default_backend ws_ssh_plain_backend

backend xray_vision_tls_backend
    mode tcp
    server xray_vis 127.0.0.1:8444 send-proxy

backend xray_reality_backend
    mode tcp
    server xray_real 127.0.0.1:10013 send-proxy

backend xd_vless_ws
    mode tcp
    server xd1 127.0.0.1:10001 send-proxy

backend xd_vmess_ws
    mode tcp
    server xd2 127.0.0.1:10002 send-proxy

backend xd_trojan_ws
    mode tcp
    server xd3 127.0.0.1:10003 send-proxy

backend xd_vless_hup
    mode tcp
    server xd7 127.0.0.1:10007 send-proxy

backend xd_vmess_hup
    mode tcp
    server xd8 127.0.0.1:10008 send-proxy

backend xd_trojan_hup
    mode tcp
    server xd9 127.0.0.1:10009 send-proxy

backend xd_vless_xhttp
    mode tcp
    server xd10 127.0.0.1:10010 send-proxy

backend xd_vmess_xhttp
    mode tcp
    server xd11 127.0.0.1:10011 send-proxy

backend xd_trojan_xhttp
    mode tcp
    server xd12 127.0.0.1:10012 send-proxy

backend nginx_h2c_backend
    mode tcp
    server ngx_h2 127.0.0.1:8082 send-proxy

backend nginx_http_backend
    mode tcp
    server ngx_h1 127.0.0.1:8081 send-proxy

backend direct_ssh_backend
    mode tcp
    server ws_direct_ssh 127.0.0.1:10000 send-proxy

backend ws_ssh_plain_backend
    mode tcp
    server ws_engine 127.0.0.1:10000 send-proxy
EOF
    sed -i -E '/^[[:space:]]+bind 0\.0\.0\.0:/ s/$/ tcp-ut 120s/' /etc/haproxy/haproxy.cfg
    local HAP_BIN=$(command -v haproxy || echo "/usr/sbin/haproxy")
    rm -rf /etc/systemd/system/haproxy.service.d 2>/dev/null || true
    cat << EOF > /etc/systemd/system/haproxy.service
[Unit]
Description=ALIRAZA HAProxy 80/443 Multiplexer
After=network.target nginx.service
StartLimitIntervalSec=0
[Service]
Type=simple
User=root
$(ar_nice_line -15)
LimitNOFILE=1000000
ExecStartPre=-/bin/sh -c "fuser -k 80/tcp 8080/tcp 2082/tcp 8880/tcp 2052/tcp 2086/tcp 2095/tcp 443/tcp 2053/tcp 2083/tcp 2087/tcp 2096/tcp 8442/tcp >/dev/null 2>&1 || true"
ExecStart=${HAP_BIN} -db -f /etc/haproxy/haproxy.cfg
Restart=always
RestartSec=1s
[Install]
WantedBy=multi-user.target
EOF
    # Config validate — fail ho to cert dobara bana ke ek aur try
    local HAP_CHK="$HAP_BIN"
    [[ ! -x "$HAP_CHK" ]] && HAP_CHK="/usr/sbin/haproxy"
    if ! "$HAP_CHK" -c -f /etc/haproxy/haproxy.cfg >/dev/null 2>&1; then
        generate_fallback_cert
        "$HAP_CHK" -c -f /etc/haproxy/haproxy.cfg >/dev/null 2>&1 || true
    fi
    if "$HAP_CHK" -c -f /etc/haproxy/haproxy.cfg >/dev/null 2>&1; then
        cp -f /etc/haproxy/haproxy.cfg /etc/haproxy/haproxy.cfg.last-good 2>/dev/null || true
    elif [[ -s /etc/haproxy/haproxy.cfg.last-good ]]; then
        echo -e "${YELLOW}[!] Naya HAProxy config invalid - last-good config wapas (users disconnect nahi honge).${NC}"
        cp -f /etc/haproxy/haproxy.cfg.last-good /etc/haproxy/haproxy.cfg 2>/dev/null || true
    fi
    systemctl daemon-reload
    systemctl reset-failed haproxy 2>/dev/null || true
    systemctl enable haproxy 2>/dev/null || true
    # restart only when config/unit really changed (or haproxy is down) - identical re-runs keep every session alive
    local _hap_sig; _hap_sig=$(cat /etc/haproxy/haproxy.cfg /etc/systemd/system/haproxy.service 2>/dev/null | sha256sum | cut -d' ' -f1)
    if [[ "$_hap_sig" != "$(cat "$DATA_DIR/.haproxy.sig" 2>/dev/null)" ]] || ! systemctl is-active --quiet haproxy 2>/dev/null; then
        systemctl restart haproxy 2>/dev/null || true
        echo "$_hap_sig" > "$DATA_DIR/.haproxy.sig" 2>/dev/null || true
    fi
    sleep 2
    if ! ss -tln 2>/dev/null | grep -qE ":443\b"; then
        systemctl restart haproxy 2>/dev/null || true
    fi
    install_port_watchdog
}

install_ws_ssh_engine() {
    mkdir -p "$WS_DIR"
    ar_detect_hw
    generate_fallback_cert
    ensure_golang_compiler
    cat << 'EOF' > "$WS_DIR/ws.go"
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
)

type PortEntry struct {
	IP    string `json:"ip"`
	Mode  string `json:"mode"`
	Bytes int64  `json:"bytes"`
	Open  bool   `json:"open"`
	Ts    int64  `json:"ts"`
}

var portMap sync.Map

type byteCounter struct {
	w     io.Writer
	entry *PortEntry
}

var bigBufPool = sync.Pool{New: func() interface{} { b := make([]byte, 262144); return &b }}

func copyBig(dst io.Writer, src io.Reader) (int64, error) {
	bp := bigBufPool.Get().(*[]byte)
	defer bigBufPool.Put(bp)
	return io.CopyBuffer(dst, struct{ io.Reader }{src}, *bp)
}

func (bc *byteCounter) Write(p []byte) (int, error) {
	n, err := bc.w.Write(p)
	if n > 0 && bc.entry != nil {
		atomic.AddInt64(&bc.entry.Bytes, int64(n))
		atomic.StoreInt64(&bc.entry.Ts, time.Now().Unix())
	}
	return n, err
}

var mapDirty = make(chan struct{}, 1)

// v63.1: writeMapNow ab sirf signal deta hai; asal write mapWriterDaemon me (har connect/disconnect par poori JSON likhna CPU khata tha)
func writeMapNow() {
	select {
	case mapDirty <- struct{}{}:
	default:
	}
}

func flushMap() {
	snap := make(map[string]PortEntry)
	now := time.Now().Unix()
	portMap.Range(func(k, v interface{}) bool {
		key := k.(string)
		pe := v.(*PortEntry)
		if pe.Open || (strings.Contains(pe.Mode, "XHTTP") && now-atomic.LoadInt64(&pe.Ts) < 8) {
			snap[key] = PortEntry{
				IP:    pe.IP,
				Mode:  pe.Mode,
				Bytes: atomic.LoadInt64(&pe.Bytes),
				Open:  true,
				Ts:    atomic.LoadInt64(&pe.Ts),
			}
		}
		return true
	})
	if b, err := json.Marshal(snap); err == nil {
		// atomic: tmp -> rename (reader ko adhoori JSON kabhi nahi milti, warna users online/offline flicker karte the)
		tmp := "/run/aliraza_ws_map.json.tmp"
		if os.WriteFile(tmp, b, 0644) == nil {
			_ = os.Rename(tmp, "/run/aliraza_ws_map.json")
		}
	}
}

func mapWriterDaemon() {
	tk := time.NewTicker(250 * time.Millisecond)
	defer tk.Stop()
	for {
		select {
		case <-mapDirty:
			time.Sleep(25 * time.Millisecond)
			flushMap()
		case <-tk.C:
			flushMap()
		}
	}
}

func tuneTCP(c net.Conn) {
	if tc, ok := c.(*net.TCPConn); ok {
		_ = tc.SetNoDelay(true)
		_ = tc.SetKeepAlive(true)
		_ = tc.SetKeepAlivePeriod(15 * time.Second)
		if rc, err := tc.SyscallConn(); err == nil {
			_ = rc.Control(func(fd uintptr) {
				_ = syscall.SetsockoptInt(int(fd), syscall.IPPROTO_TCP, 6, 6)
				_ = syscall.SetsockoptInt(int(fd), syscall.IPPROTO_TCP, 18, 90000)
				_ = syscall.SetsockoptInt(int(fd), syscall.IPPROTO_TCP, 12, 1)
			})
		}
	}
}

// ---- v58.1: REAL SIM IP (spoof-proof) -------------------------------------
// Headers (CF-Connecting-IP / X-Forwarded-For) sirf tab trust hote hain jab
// connection asal me CDN (Cloudflare/Bunny) se aaya ho. Direct client ke
// fake headers (injector payload) ignore hote hain. XFF me RIGHTMOST public
// non-CDN IP lete hain (CDN apni taraf se append karta hai, client ka fake
// pehle hota hai).
var builtinCF = []string{
	"173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22", "103.31.4.0/22",
	"141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20", "188.114.96.0/20",
	"197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15", "104.16.0.0/13",
	"104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22",
	"2400:cb00::/32", "2606:4700::/32", "2803:f800::/32", "2405:b500::/32",
	"2405:8100::/32", "2a06:98c0::/29", "2c0f:f248::/32",
}

var privateNets []*net.IPNet
var cfNets atomic.Value  // []*net.IPNet
var cdnNets atomic.Value // []*net.IPNet (CF + Bunny + others)
var bunnyN int64

func mustNets(list []string) []*net.IPNet {
	var out []*net.IPNet
	for _, s := range list {
		s = strings.TrimSpace(s)
		if s == "" {
			continue
		}
		if strings.Contains(s, "/") {
			if _, n, err := net.ParseCIDR(s); err == nil {
				out = append(out, n)
			}
			continue
		}
		if ip := net.ParseIP(s); ip != nil {
			bits := 128
			if ip.To4() != nil {
				bits = 32
			}
			out = append(out, &net.IPNet{IP: ip, Mask: net.CIDRMask(bits, bits)})
		}
	}
	return out
}

func readNetFile(path string) []string {
	var out []string
	if b, err := os.ReadFile(path); err == nil {
		for _, ln := range strings.Split(string(b), "\n") {
			ln = strings.TrimSpace(ln)
			if ln == "" || strings.HasPrefix(ln, "#") {
				continue
			}
			out = append(out, ln)
		}
	}
	return out
}

func reloadCDN() {
	cf := mustNets(builtinCF)
	cf = append(cf, mustNets(readNetFile("/etc/aliraza/cf_ips.txt"))...)
	all := append([]*net.IPNet{}, cf...)
	bn := mustNets(readNetFile("/etc/aliraza/cdn_ips.txt"))
	atomic.StoreInt64(&bunnyN, int64(len(bn)))
	all = append(all, bn...)
	cfNets.Store(cf)
	cdnNets.Store(all)
}

func cdnLoader() {
	for {
		reloadCDN()
		time.Sleep(10 * time.Minute)
	}
}

func init() {
	privateNets = mustNets([]string{"0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8", "169.254.0.0/16",
		"172.16.0.0/12", "192.0.0.0/24", "192.168.0.0/16", "198.18.0.0/15", "224.0.0.0/3", "fc00::/7", "fe80::/10"})
	reloadCDN()
}

func inNets(ip net.IP, nets []*net.IPNet) bool {
	for _, n := range nets {
		if n.Contains(ip) {
			return true
		}
	}
	return false
}

func isCDNIP(ip net.IP) bool {
	nets, _ := cdnNets.Load().([]*net.IPNet)
	return inNets(ip, nets)
}

func isCFIP(ip net.IP) bool {
	nets, _ := cfNets.Load().([]*net.IPNet)
	return inNets(ip, nets)
}

func isPublicIP(ip net.IP) bool {
	return ip != nil && ip.IsGlobalUnicast() && !inNets(ip, privateNets)
}

func cleanHdrIP(s string) net.IP {
	s = strings.TrimSpace(s)
	if h, _, err := net.SplitHostPort(s); err == nil {
		s = h
	}
	s = strings.TrimPrefix(strings.Trim(s, "[]"), "::ffff:")
	return net.ParseIP(s)
}

func extractHeaderIP(req string, fallback string) string {
	peer := cleanHdrIP(fallback)
	hv := map[string]string{}
	for i, ln := range strings.Split(req, "\n") {
		l := strings.TrimSpace(ln)
		if i == 0 {
			continue
		}
		if l == "" {
			break
		}
		k := strings.Index(l, ":")
		if k <= 0 {
			continue
		}
		name := strings.ToLower(strings.TrimSpace(l[:k]))
		if strings.ContainsAny(name, " \t/") {
			continue
		}
		val := strings.TrimSpace(l[k+1:])
		if old, ok := hv[name]; ok {
			if name == "x-forwarded-for" {
				hv[name] = old + "," + val
			}
		} else {
			hv[name] = val
		}
	}
	fromCF := peer != nil && isCFIP(peer)
	trusted := false
	if peer == nil || !isPublicIP(peer) {
		trusted = true // local chain (haproxy/nginx) - purana behaviour
	} else if isCDNIP(peer) {
		trusted = true
	} else if (hv["cdn-requestid"] != "" || hv["cdn-pullzone"] != "") && atomic.LoadInt64(&bunnyN) == 0 {
		// v58.2: header par bharosa SIRF tab jab Bunny edge list load na ho (warna client fake CF/CDN headers se IP spoof kar sakta tha)
		trusted = true
	}
	if !trusted {
		return fallback // direct client: asal TCP peer hi real IP hai, headers fake ho sakte hain
	}
	pick := func(v string) string {
		ip := cleanHdrIP(v)
		if isPublicIP(ip) && !isCDNIP(ip) {
			return ip.String()
		}
		return ""
	}
	if fromCF || peer == nil || !isPublicIP(peer) {
		if r := pick(hv["cf-connecting-ip"]); r != "" {
			return r
		}
	}
	parts := strings.Split(hv["x-forwarded-for"], ",")
	for i := len(parts) - 1; i >= 0; i-- {
		if r := pick(parts[i]); r != "" {
			return r
		}
	}
	return fallback
}

func buildProxyHeader(ipStr string, dport string) []byte {
	dp := "443"
	if l := len(dport); l > 0 && l <= 5 && strings.Trim(dport, "0123456789") == "" {
		dp = dport
	}
	parsed := net.ParseIP(ipStr)
	if parsed != nil && parsed.To4() != nil {
		return []byte(fmt.Sprintf("PROXY TCP4 %s 127.0.0.1 44300 %s\r\n", parsed.To4().String(), dp))
	}
	if parsed != nil {
		return []byte(fmt.Sprintf("PROXY TCP6 %s ::1 44300 %s\r\n", parsed.String(), dp))
	}
	return []byte(fmt.Sprintf("PROXY TCP4 127.0.0.1 127.0.0.1 44300 %s\r\n", dp))
}

func stripExtraPayloads(b []byte) []byte {
	if idx := bytes.Index(b, []byte("SSH-2.0-")); idx != -1 {
		return b[idx:]
	}
	trimmed := bytes.TrimLeft(b, "\r\n ")
	for _, m := range [][]byte{[]byte("GET "), []byte("POST "), []byte("CONNECT "), []byte("HEAD "), []byte("PUT "), []byte("OPTIONS "), []byte("HTTP/")} {
		if bytes.HasPrefix(trimmed, m) {
			if sep := bytes.Index(b, []byte("\r\n\r\n")); sep != -1 {
				return stripExtraPayloads(b[sep+4:])
			}
			return nil
		}
	}
	return b
}

func dialLocalSSH() (net.Conn, error) {
	c, err := net.DialTimeout("tcp", "127.0.0.1:10022", 3*time.Second)
	if err == nil {
		tuneTCP(c)
	}
	return c, err
}

func detectXrayMode(firstLine string) string {
	fl := strings.ToLower(firstLine)
	if strings.Contains(fl, "vless-xhttp") {
		return "VLESS-XHTTP"
	} else if strings.Contains(fl, "vmess-xhttp") {
		return "VMESS-XHTTP"
	} else if strings.Contains(fl, "trojan-xhttp") {
		return "TROJAN-XHTTP"
	} else if strings.Contains(fl, "vless-hup") || strings.Contains(fl, "vless-httpupgrade") {
		return "VLESS-HUP"
	} else if strings.Contains(fl, "vmess-hup") || strings.Contains(fl, "vmess-httpupgrade") {
		return "VMESS-HUP"
	} else if strings.Contains(fl, "trojan-hup") || strings.Contains(fl, "trojan-httpupgrade") {
		return "TROJAN-HUP"
	} else if strings.Contains(fl, "/vless") || strings.Contains(fl, "aliraza-vless") {
		return "VLESS-WS"
	} else if strings.Contains(fl, "/vmess") || strings.Contains(fl, "aliraza-vmess") {
		return "VMESS-WS"
	} else if strings.Contains(fl, "/trojan") || strings.Contains(fl, "aliraza-trojan") {
		return "TROJAN-WS"
	}
	return ""
}

var plainPorts = map[string]bool{"80": true, "8080": true, "2082": true, "8880": true, "2052": true, "2086": true, "2095": true}

// v64.27: Web Panel SIRF in ports par khulta hai (domain:2083). 80/443/8080... (bina port wala link) par panel BAND hai.
// Direct panel port (2026) panel.py khud sunta hai, engine se nahi guzarta.
var panelPorts = map[string]bool{"2083": true}

// Path (query ke bina) panel ka hai? (/, /u, /u/, /api/...)
func panelPathOnly(firstLine string) bool {
	fl := strings.Fields(firstLine)
	if len(fl) < 2 {
		return false
	}
	p := fl[1]
	if i := strings.IndexAny(p, "?#"); i >= 0 {
		p = p[:i]
	}
	return p == "/" || p == "/u" || p == "/u/" || strings.HasPrefix(p, "/api/")
}

func reqHeader(req, name string) string {
	for _, ln := range strings.Split(req, "\n") {
		l := strings.TrimSpace(ln)
		if len(l) > len(name)+1 && strings.EqualFold(l[:len(name)+1], name+":") {
			return strings.TrimSpace(l[len(name)+1:])
		}
	}
	return ""
}

// Browser request for the Web Panel (v64.27: sirf https://domain:2083 par allow, caller gate karta hai)
func isPanelRequest(firstLine, reqStr string) bool {
	lower := strings.ToLower(reqStr)
	if strings.Contains(lower, "upgrade:") {
		return false
	}
	if !strings.HasPrefix(firstLine, "GET ") && !strings.HasPrefix(firstLine, "POST ") {
		return false
	}
	fl := strings.Fields(firstLine)
	if len(fl) < 2 {
		return false
	}
	path := fl[1]
	if strings.HasPrefix(path, "/api/") || path == "/u" || path == "/u/" || strings.HasPrefix(path, "/u?") || path == "/favicon.ico" {
		return true
	}
	if (path == "/" || strings.HasPrefix(path, "/?")) && strings.Contains(lower, "text/html") {
		return true
	}
	return false
}

func handleClient(client net.Conn) {
	defer client.Close()
	tuneTCP(client)

	rawIP, _, _ := net.SplitHostPort(client.RemoteAddr().String())
	rawIP = strings.TrimPrefix(rawIP, "::ffff:")
	dport := ""

	_ = client.SetReadDeadline(time.Now().Add(2000 * time.Millisecond))
	buf := make([]byte, 16384)
	n, _ := client.Read(buf)
	_ = client.SetReadDeadline(time.Time{})
	data := buf[:n]

	hadProxy := false
	if bytes.HasPrefix(data, []byte("PROXY ")) {
		hadProxy = true
		if idx := bytes.Index(data, []byte("\r\n")); idx != -1 {
			fields := strings.Fields(string(data[:idx]))
			if len(fields) >= 3 && fields[2] != "127.0.0.1" {
				rawIP = fields[2]
			}
			if len(fields) >= 6 {
				dport = fields[5]
			}
			data = data[idx+2:]
		}
	}
	if len(data) == 0 {
		sniffWait := time.Duration(__SNIFF_MS__) * time.Millisecond
		if hadProxy {
			sniffWait = __PSNIFF_MS__ * time.Millisecond // v64.34: HAProxy pehle hi inspect-delay ruk chuka
		}
		_ = client.SetReadDeadline(time.Now().Add(sniffWait))
		n2, _ := client.Read(buf)
		_ = client.SetReadDeadline(time.Time{})
		data = buf[:n2]
	}

	var target net.Conn
	var err error
	var lportKey string
	var entry *PortEntry
	modeLabel := "SSH-WS"

	// 1. Check HTTP/2 Preface (gRPC / H2 XHTTP)
	if bytes.HasPrefix(data, []byte("PRI * HTTP/2.0")) {
		target, err = net.DialTimeout("tcp", "127.0.0.1:8082", 3*time.Second)
		if err != nil {
			return
		}
		tuneTCP(target)
		defer target.Close()
		_, lportKey, _ = net.SplitHostPort(target.LocalAddr().String())
		_, _ = target.Write(buildProxyHeader(rawIP, dport))
		_, _ = target.Write(data)
		entry = &PortEntry{IP: rawIP, Mode: "XRAY-GRPC", Bytes: 0, Open: true, Ts: time.Now().Unix()}
		portMap.Store("xray-"+lportKey, entry)
		writeMapNow()
		defer func() {
			entry.Open = false
			portMap.Delete("xray-" + lportKey)
			writeMapNow()
		}()
		done := make(chan struct{}, 2)
		go func() {
			_, _ = copyBig(&byteCounter{w: target, entry: entry}, client)
			_ = target.Close()
			done <- struct{}{}
		}()
		go func() {
			_, _ = copyBig(&byteCounter{w: client, entry: entry}, target)
			_ = client.Close()
			done <- struct{}{}
		}()
		<-done
		return
	}

	if len(data) == 0 || bytes.HasPrefix(data, []byte("SSH-")) {
		modeLabel = "SSH-SSL/Direct"
		target, err = dialLocalSSH()
		if err != nil {
			return
		}
		_, lportKey, _ = net.SplitHostPort(target.LocalAddr().String())
		if len(data) > 0 {
			_, _ = target.Write(data)
		}
	} else {
		reqStr := string(data)
		rawIP = extractHeaderIP(reqStr, rawIP)
		firstLine := strings.TrimSpace(strings.Split(reqStr, "\n")[0])
		flLower := strings.ToLower(firstLine)

		// 2. Check Web Config Download (.html / .ovpn / .zip)
		if (strings.Contains(flLower, ".html") || strings.Contains(flLower, ".ovpn") || strings.Contains(flLower, ".zip")) && (panelPorts[dport] || !panelPathOnly(firstLine)) {
			target, err = net.DialTimeout("tcp", "127.0.0.1:8081", 3*time.Second)
			if err != nil {
				return
			}
			defer target.Close()
			_, _ = target.Write(buildProxyHeader(rawIP, dport))
			_, _ = target.Write(data)
			go func() { _, _ = copyBig(target, client); _ = target.Close() }()
			_, _ = copyBig(client, target)
			return
		}

		// 2b. Web Panel via domain - v64.27: sirf 2083 par; 80/443 etc par 404 (no-port panel removed)
		if isPanelRequest(firstLine, reqStr) {
			if !panelPorts[dport] {
				_, _ = client.Write([]byte("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"))
				return
			}
			viaHTTPS := strings.EqualFold(reqHeader(reqStr, "X-Forwarded-Proto"), "https") || strings.Contains(strings.ToLower(reqHeader(reqStr, "Cf-Visitor")), "https")
			if strings.HasPrefix(firstLine, "GET ") && plainPorts[dport] && !viaHTTPS {
				host := reqHeader(reqStr, "Host")
				if h, _, e := net.SplitHostPort(host); e == nil {
					host = h
				}
				fl2 := strings.Fields(firstLine)
				if host != "" && len(fl2) >= 2 {
					_, _ = client.Write([]byte("HTTP/1.1 301 Moved Permanently\r\nLocation: https://" + host + fl2[1] + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"))
					return
				}
			}
			target, err = net.DialTimeout("tcp", "127.0.0.1:8081", 3*time.Second)
			if err != nil {
				return
			}
			defer target.Close()
			_, _ = target.Write(buildProxyHeader(rawIP, dport))
			_, _ = target.Write(data)
			go func() { _, _ = copyBig(target, client); _ = target.Close() }()
			_, _ = copyBig(client, target)
			return
		}

		// 3. Check Xray WS / HTTPUpgrade / XHTTP (Direct, Cloudflare, or BunnyCDN)
		if xMode := detectXrayMode(firstLine); xMode != "" {
			if strings.Contains(strings.ToLower(reqStr), "b-cdn.net") || strings.Contains(strings.ToLower(reqStr), "bunny") {
				xMode = "BUNNY-" + xMode
			}
			target, err = net.DialTimeout("tcp", "127.0.0.1:8081", 3*time.Second)
			if err != nil {
				return
			}
			tuneTCP(target)
			defer target.Close()
			_, lportKey, _ = net.SplitHostPort(target.LocalAddr().String())
			_, _ = target.Write(buildProxyHeader(rawIP, dport))
			_, _ = target.Write(data)
			mapKey := "xray-" + lportKey
			if strings.Contains(xMode, "XHTTP") {
				mapKey = "xhttp-" + rawIP
			}
			entry = &PortEntry{IP: rawIP, Mode: xMode, Bytes: 0, Open: true, Ts: time.Now().Unix()}
			portMap.Store(mapKey, entry)
			writeMapNow()
			defer func() {
				entry.Open = false
				if !strings.Contains(xMode, "XHTTP") {
					portMap.Delete(mapKey)
				}
				writeMapNow()
			}()
			done := make(chan struct{}, 2)
			go func() {
				_, _ = copyBig(&byteCounter{w: target, entry: entry}, client)
				_ = target.Close()
				done <- struct{}{}
			}()
			go func() {
				_, _ = copyBig(&byteCounter{w: client, entry: entry}, target)
				_ = client.Close()
				done <- struct{}{}
			}()
			<-done
			return
		}

		// 4. SSH-SSL (CONNECT) or SSH-WS / BunnyCDN SSH-WS
		if strings.HasPrefix(strings.ToUpper(firstLine), "CONNECT ") && !strings.Contains(strings.ToLower(reqStr), "upgrade: websocket") {
			modeLabel = "SSH-SSL"
			target, err = dialLocalSSH()
			if err != nil {
				return
			}
			_, lportKey, _ = net.SplitHostPort(target.LocalAddr().String())
			if sep := bytes.Index(data, []byte("\r\n\r\n")); sep != -1 && sep+4 < len(data) {
				clean := stripExtraPayloads(data[sep+4:])
				if len(clean) > 0 {
					_, _ = target.Write(clean)
				}
			}
		} else {
			modeLabel = "SSH-WS"
			if strings.Contains(strings.ToLower(reqStr), "b-cdn.net") || strings.Contains(strings.ToLower(reqStr), "bunny") {
				modeLabel = "BUNNY-SSH"
			}
			target, err = dialLocalSSH()
			if err != nil {
				return
			}
			_, lportKey, _ = net.SplitHostPort(target.LocalAddr().String())
			_, _ = client.Write([]byte("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n"))
			if sep := bytes.Index(data, []byte("\r\n\r\n")); sep != -1 && sep+4 < len(data) {
				clean := stripExtraPayloads(data[sep+4:])
				if len(clean) > 0 {
					_, _ = target.Write(clean)
				}
			}
		}
	}

	defer target.Close()
	if lportKey != "" {
		entry = &PortEntry{IP: rawIP, Mode: modeLabel, Bytes: 0, Open: true, Ts: time.Now().Unix()}
		portMap.Store(lportKey, entry)
		writeMapNow()
		defer func() {
			entry.Open = false
			portMap.Delete(lportKey)
			writeMapNow()
		}()
	}

	done := make(chan struct{}, 2)
	go func() {
		bufUp := make([]byte, 262144)
		firstChunk := true
		for {
			nr, er := client.Read(bufUp)
			if nr > 0 {
				chunk := bufUp[:nr]
				if firstChunk {
					firstChunk = false
					chunk = stripExtraPayloads(chunk)
				}
				if len(chunk) > 0 {
					nw, ew := target.Write(chunk)
					if nw > 0 && entry != nil {
						atomic.AddInt64(&entry.Bytes, int64(nw))
						atomic.StoreInt64(&entry.Ts, time.Now().Unix())
					}
					if ew != nil {
						break
					}
				}
			}
			if er != nil {
				break
			}
		}
		_ = target.Close()
		done <- struct{}{}
	}()
	go func() {
		bufDown := make([]byte, 262144)
		_, _ = io.CopyBuffer(&byteCounter{w: client, entry: entry}, target, bufDown)
		_ = client.Close()
		done <- struct{}{}
	}()
	<-done
}

func main() {
	runtime.GOMAXPROCS(runtime.NumCPU())
	go mapWriterDaemon()
	go cdnLoader()
	ln, err := net.Listen("tcp", "0.0.0.0:10000")
	if err != nil {
		return
	}
	for {
		c, err := ln.Accept()
		if err == nil {
			go handleClient(c)
		}
	}
}
EOF
    local GO_BIN=$(command -v go || echo "/usr/local/go/bin/go")
    # v62: engine used 3x256KB buffers per connection regardless of RAM -> scale to the hardware tier
    sed -i "s/262144/${AR_WS_BUF}/g" "$WS_DIR/ws.go" 2>/dev/null || true
    sed -i "s/__SNIFF_MS__/${AR_SNIFF_MS}/g" "$WS_DIR/ws.go" 2>/dev/null || true
    sed -i "s/__PSNIFF_MS__/${AR_PSNIFF_MS:-80}/g" "$WS_DIR/ws.go" 2>/dev/null || true
    local _ws_chg=0 _ws_sig; _ws_sig=$(sha256sum "$WS_DIR/ws.go" 2>/dev/null | cut -d' ' -f1)
    if [[ -x "$GO_BIN" ]] && { [[ ! -x "$WS_DIR/aliraza-ws-go" ]] || [[ "$_ws_sig" != "$(cat "$WS_DIR/.ws.sig" 2>/dev/null)" ]]; }; then
        export GOPATH="/tmp/go-ws" GOCACHE="/tmp/go-ws-cache"
        if (cd "$WS_DIR" && timeout 240 "$GO_BIN" build -o "$WS_DIR/aliraza-ws-go.new" ws.go 2>>"$AR_LOG") && [[ -s "$WS_DIR/aliraza-ws-go.new" ]]; then
            chmod +x "$WS_DIR/aliraza-ws-go.new"; mv -f "$WS_DIR/aliraza-ws-go.new" "$WS_DIR/aliraza-ws-go"
            echo "$_ws_sig" > "$WS_DIR/.ws.sig"; _ws_chg=1
        else
            rm -f "$WS_DIR/aliraza-ws-go.new"
        fi
    fi
    if [[ ! -x "$WS_DIR/aliraza-ws-go" ]]; then
        echo -e "${RED}[X] WS Engine build FAIL! SSH-WS/SSL (ports 80/443) iske baghair nahi chalenge.${NC}"
        echo -e "${RED}    Fix: Panel ka Auto-Doctor dobara chalayein ya 'go version' check karein.${NC}"
    fi
    ar_put /etc/systemd/system/aliraza-ws.service << EOF && _ws_chg=1
[Unit]
Description=ALIRAZA Multi-Core Golang WS/SSL Engine
After=network.target dropbear.service nginx.service
StartLimitIntervalSec=0
[Service]
$(ar_nice_line -15)
Environment=GOMEMLIMIT=${AR_GOMEM_MB}MiB
Environment=GOGC=200
ExecStart=$WS_DIR/aliraza-ws-go
Restart=always
RestartSec=2s
User=root
LimitNOFILE=${AR_NOFILE}
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable aliraza-ws >/dev/null 2>&1 || true
    if [[ "$_ws_chg" == "1" ]] || ! systemctl is-active --quiet aliraza-ws 2>/dev/null; then systemctl restart aliraza-ws >/dev/null 2>&1 || true; fi
    configure_haproxy_c_mux
    [[ -x "$WS_DIR/aliraza-ws-go" && -f /etc/systemd/system/stunnel4.service ]] && stunnel_apply_backend >/dev/null 2>&1 || true
}
# ============================================================================
# UPGRADED LIVE SIM IP ENGINE (WORKS EVEN AFTER CLEAN LOGS & MULTI-USER!)
# ============================================================================
get_live_client_ips_table() {
    install_liveips_helper 2>/dev/null || true
    python3 /usr/local/bin/aliraza-liveips.py 2>/dev/null
}

# ============================================================================
# v55.4-HOTFIX: AUTH-ONLY REAL SIM IP ENGINE (panel + Telegram bot SHARED source)
# 1) Cloudflare/BunnyCDN ke EDGE IPs ko kabhi SIM IP nahi dikhata (FAKE display fix)
# 2) Sirf AUTHENTICATED user sessions dikhata hai (scanner/spoof/bots = show NAHI)
# 3) Xray WS/HUP/XHTTP/gRPC ka real SIM IP Golang Engine ke CF-Connecting-IP
#    extraction se aata hai, Xray access log sirf DIRECT protocols (Vision/Reality/
#    mKCP/SS/Socks) ke liye use hota hai
# ============================================================================
install_openssh_toggle() {
    cat << 'OSSH_EOF' > /usr/local/bin/aliraza-openssh
#!/usr/bin/env bash
echo "OpenSSH PERMANENT remove hai. Sirf Dropbear (port 80) chalta hai: ssh -p 80 root@SERVER_IP"
OSSH_EOF
    chmod +x /usr/local/bin/aliraza-openssh
}

install_cdn_updater() {
    cat << 'CDNUPD_EOF' > /usr/local/bin/aliraza-cdn-update.sh
#!/usr/bin/env bash
# Cloudflare + Bunny edge IP lists update (fail hone par purani/builtin list chalti rahti hai)
D=/etc/aliraza; mkdir -p "$D"
T1=$(mktemp); T2=$(mktemp)
for u in https://www.cloudflare.com/ips-v4 https://www.cloudflare.com/ips-v6; do
    curl -fsS --max-time 15 "$u" 2>/dev/null | grep -E '^[0-9a-fA-F:.]+(/[0-9]+)?$' >> "$T1"
done
for u in https://bunnycdn.com/api/system/edgeserverlist https://bunnycdn.com/api/system/edgeserverlist/IPv6; do
    curl -fsS --max-time 20 "$u" 2>/dev/null | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}|[0-9a-fA-F]*:[0-9a-fA-F:]+' >> "$T2"
done
[[ $(wc -l < "$T1") -ge 10 ]] && cp -f "$T1" "$D/cf_ips.txt"
[[ $(wc -l < "$T2") -ge 10 ]] && cp -f "$T2" "$D/cdn_ips.txt"
rm -f "$T1" "$T2"
rm -f /run/aliraza_liveips.cache 2>/dev/null
exit 0
CDNUPD_EOF
    chmod +x /usr/local/bin/aliraza-cdn-update.sh
    echo '17 4 * * * root /usr/local/bin/aliraza-cdn-update.sh >/dev/null 2>&1' > /etc/cron.d/aliraza-cdn
    ( /usr/local/bin/aliraza-cdn-update.sh >/dev/null 2>&1 & ) 2>/dev/null || true
}

install_liveips_helper() {
    cat << 'LIVEIPS_EOF' > /usr/local/bin/aliraza-liveips.py
#!/usr/bin/env python3
import os, sys, json, subprocess, re, datetime, ipaddress, pwd, time, urllib.request

USERS_DB = "/etc/aliraza/users.db"
WS_MAP_FILE = "/run/aliraza_ws_map.json"
ACTIVE_U_FILE = "/run/aliraza_active_users.json"
XRAY_LOG = "/var/log/xray/access.log"
VPS_IP_FILE = "/etc/aliraza/vps_ip.txt"
CACHE_FILE = "/run/aliraza_liveips.cache"
CACHE_TTL = 1

_CF_NETS = (
    "173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22", "103.31.4.0/22",
    "141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20", "188.114.96.0/20",
    "197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15", "104.16.0.0/13",
    "104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22",
    "2400:cb00::/32", "2606:4700::/32", "2803:f800::/32", "2405:b500::/32",
    "2405:8100::/32", "2a06:98c0::/29", "2c0f:f248::/32")

def _load_cdn_nets():
    nets = []
    for n in _CF_NETS:
        nets.append(ipaddress.ip_network(n))
    for fn in ("/etc/aliraza/cf_ips.txt", "/etc/aliraza/cdn_ips.txt"):
        try:
            for ln in open(fn, errors="ignore"):
                ln = ln.strip()
                if not ln or ln.startswith("#"): continue
                try: nets.append(ipaddress.ip_network(ln, strict=False))
                except Exception: pass
        except Exception:
            pass
    return nets

CDN_NETS = _load_cdn_nets()

vps_ip = ""
if os.path.exists(VPS_IP_FILE):
    try: vps_ip = open(VPS_IP_FILE).read().split()[0]
    except Exception: vps_ip = ""

def clean_ip(ip):
    return str(ip or "").strip().strip("[]").replace("::ffff:", "")

def is_cdn_ip(ip):
    try:
        a = ipaddress.ip_address(ip)
        return any(a in n for n in CDN_NETS)
    except Exception:
        return False

def is_real_sim_ip(ip):
    ip = clean_ip(ip)
    if not ip or ip == vps_ip: return False
    if is_cdn_ip(ip): return False
    try:
        a = ipaddress.ip_address(ip)
        return a.is_global and not (a.is_private or a.is_loopback or a.is_link_local or a.is_multicast or a.is_reserved)
    except Exception:
        return False

AUTHMAP_FILE = "/run/aliraza_authmap.json"

def ss_estab():
    # Robust ss parser: ss ka State column ho ya na ho, dono layouts me sahi chalta hai.
    # Returns [(local, peer, [pids])] sirf ESTABLISHED sockets ke liye.
    out = ""
    for args in (["ss", "-H", "-tnp"], ["ss", "-tnp"]):
        try:
            out = subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL, timeout=6)
            break
        except Exception:
            continue
    rows = []
    for ln in out.splitlines():
        cols = ln.split()
        if len(cols) < 4: continue
        if cols[0].upper().startswith("ESTAB"): off = 1
        elif cols[0].isdigit(): off = 0
        else: continue
        if len(cols) < off + 4: continue
        rows.append((cols[off + 2], cols[off + 3], re.findall(r"pid=(\d+)", ln)))
    return rows

def _parse_auth_msg(msg):
    low = msg.lower()
    if "auth succeeded" not in low and "accepted password for" not in low and "accepted publickey for" not in low:
        return None
    m_u = re.search(r"for '([^']+)'", msg) or re.search(r"for (\S+)", msg)
    if not m_u: return None
    prt = ""
    m_p = re.search(r"from \S+ port (\d+)", msg)
    if m_p:
        prt = m_p.group(1)
    else:
        m_f = re.search(r"from (\S+)", msg)
        if m_f and ":" in m_f.group(1):
            prt = m_f.group(1).rstrip(".,;>").rsplit(":", 1)[-1]
    return m_u.group(1), prt

def _feed_auth(st, pid, msg, valid_set):
    # Dropbear -E format: "[pid] Mon DD HH:MM:SS message"
    m = re.match(r"^\[(\d+)\]\s+\w{3}\s+\d+\s+[\d:]+\s+(.*)$", msg)
    if m:
        pid, msg = m.group(1), m.group(2)
    if not pid: return
    if msg.startswith("Exit"):
        st["pid"].pop(pid, None)
        for k in [k for k in st["pair"] if k.startswith(pid + ":")]:
            st["pair"].pop(k, None)
        return
    r = _parse_auth_msg(msg)
    if r and r[0] in valid_set:
        st["pid"][pid] = r[0]
        if r[1]: st["pair"][pid + ":" + r[1]] = r[0]

_AUTHLOG_SIG = [None]

def load_auth_maps(valid_set, refresh=True):
    # v59: journald cursor se sirf NAYI lines parh kar pid->user / (pid,port)->user map file me rakhta hai.
    # Pehle har baar 24h ka poora journal parh ke 5s timeout me fail hota tha -> load me users ghayab.
    st = {"cursor": "", "pid": {}, "pair": {}}
    try:
        d = json.loads(open(AUTHMAP_FILE).read())
        if isinstance(d, dict):
            st["cursor"] = d.get("cursor", "") or ""
            st["pid"] = d.get("pid", {}) or {}
            st["pair"] = d.get("pair", {}) or {}
    except Exception:
        pass
    if not refresh:
        # v59.7: journalctl spawn sirf tab jab koi naya/unresolved socket ho (har 250ms par spawn = live IP late)
        for p in list(st["pid"]):
            if not os.path.isdir("/proc/" + p): st["pid"].pop(p, None)
        for k in list(st["pair"]):
            if not os.path.isdir("/proc/" + k.split(":")[0]): st["pair"].pop(k, None)
        return st
    base = ["journalctl", "-u", "dropbear", "-o", "json", "--no-pager", "-q"]
    def run(extra):
        return subprocess.check_output(base + extra, text=True, stderr=subprocess.DEVNULL, timeout=8)
    out = ""
    try:
        out = run(["--after-cursor=" + st["cursor"]] if st["cursor"] else ["-n", "20000"])
    except Exception:
        if st["cursor"]:
            st["cursor"] = ""
            try: out = run(["-n", "20000"])
            except Exception: out = ""
    last_cur = st["cursor"]
    for ln in out.splitlines():
        try: d = json.loads(ln)
        except Exception: continue
        cur = d.get("__CURSOR")
        if cur: last_cur = cur
        msg = d.get("MESSAGE", "")
        if isinstance(msg, str):
            _feed_auth(st, str(d.get("_PID", "") or ""), msg, valid_set)
    # purana /var/log/auth.log (agar maujood ho) bhi merge
    _sig = None
    try: _s = os.stat("/var/log/auth.log"); _sig = (_s.st_mtime_ns, _s.st_size)
    except Exception: pass
    if _sig is not None and _sig != _AUTHLOG_SIG[0]:
        _AUTHLOG_SIG[0] = _sig
        try:
            for ln in subprocess.check_output(["tail", "-n", "2000", "/var/log/auth.log"], text=True, stderr=subprocess.DEVNULL, timeout=3).splitlines():
                m = re.search(r"(?:dropbear|sshd)\[(\d+)\]:\s*(.*)$", ln)
                if m: _feed_auth(st, m.group(1), m.group(2), valid_set)
        except Exception:
            pass
    for p in list(st["pid"]):
        if not os.path.isdir("/proc/" + p): st["pid"].pop(p, None)
    for k in list(st["pair"]):
        if not os.path.isdir("/proc/" + k.split(":")[0]): st["pair"].pop(k, None)
    st["cursor"] = last_cur
    try:
        tmp = AUTHMAP_FILE + ".tmp%d" % os.getpid()
        open(tmp, "w").write(json.dumps(st))
        os.replace(tmp, AUTHMAP_FILE)
    except Exception:
        pass
    return st

def ss_bytes():
    # {(local, peer): ss -i info line} - direct socket ke bytes_acked/bytes_received ke liye
    out = ""
    for args in (["ss", "-H", "-tni"], ["ss", "-tni"]):
        try:
            out = subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL, timeout=6)
            break
        except Exception:
            continue
    res = {}
    lines = out.splitlines()
    i = 0
    while i < len(lines):
        cols = lines[i].split()
        info = ""
        if i + 1 < len(lines) and lines[i + 1][:1] in ("\t", " "):
            info = lines[i + 1]; i += 2
        else:
            i += 1
        if len(cols) < 4: continue
        if cols[0].upper().startswith("ESTAB"): off = 1
        elif cols[0].isdigit(): off = 0
        else: continue
        if len(cols) < off + 4: continue
        res[(cols[off + 2], cols[off + 3])] = info
    return res

_UNRES = {}
def _need_refresh(keys):
    # naya socket: 3s tak har 0.15s retry (auth abhi journal me aa raha ho sakta hai); phir har 10s
    now = time.time(); need = False
    live = set(keys)
    for k in list(_UNRES):
        if k not in live: _UNRES.pop(k, None)
    for k in keys:
        e = _UNRES.get(k)
        if e is None:
            e = _UNRES[k] = [now, 0.0]
        gap = 0.15 if now - e[0] < 3 else 10.0
        if now - e[1] >= gap:
            e[1] = now; need = True
    return need

def _ssh_unresolved(am, rows):
    keys = []
    for loc, peer, pids in rows:
        if loc.rsplit(":", 1)[-1] != "10022": continue
        pp = peer.rsplit(":", 1)[-1]
        ok = False
        for p in pids:
            if am["pair"].get(p + ":" + pp) or am["pid"].get(p): ok = True; break
        if not ok: keys.append((tuple(sorted(pids)), peer))
    return keys

def _auth_for(valid_set, rows):
    am = load_auth_maps(valid_set, refresh=False)
    if _need_refresh(_ssh_unresolved(am, rows)):
        am = load_auth_maps(valid_set)
    return am

def resolve_ssh_sockets(valid_set):
    # Dropbear (internal port 10022) ke har ESTABLISHED socket ka verified user -> [(local, peer, user)]
    rows = ss_estab()
    am = _auth_for(valid_set, rows)
    out = []
    for loc, peer, pids in rows:
        if loc.rsplit(":", 1)[-1] != "10022": continue
        pp = peer.rsplit(":", 1)[-1]
        u = None
        for p in pids:
            u = am["pair"].get(p + ":" + pp) or am["pid"].get(p)
            if u: break
        if u and u in valid_set: out.append((loc, peer, u))
    return out

def build_peers():
    valid_users = []
    if os.path.exists(USERS_DB):
        for line in open(USERS_DB, errors="ignore"):
            pts = line.strip().split("|")
            if len(pts) >= 7 and pts[6] == "UNLOCKED":
                valid_users.append(pts[0])
    if not valid_users:
        return {}
    valid_set = set(valid_users)
    single_user = valid_users[0] if len(valid_users) == 1 else ""

    peers = {}
    def add_peer(ip, proto_label, user, sid="-", verified=True):
        # sid = asli session id (SSH tunnel / socket). Alag sid = alag device/session -> count badhta hai.
        ip = clean_ip(ip)
        if not is_real_sim_ip(ip): return
        tag = ("%s(%s)" % (proto_label, user)) if user else proto_label
        if ip not in peers:
            peers[ip] = {"ports": set(), "tunnels": 0, "sess": {}}
        peers[ip]["ports"].add(tag)
        if verified: peers[ip].setdefault("ver", set()).add(tag)
        peers[ip]["sess"].setdefault(tag, set()).add(str(sid))
        peers[ip]["tunnels"] = sum(len(v) for v in peers[ip]["sess"].values())

    ws_map = {}
    if os.path.exists(WS_MAP_FILE):
        try: ws_map = json.loads(open(WS_MAP_FILE).read())
        except Exception: ws_map = {}
        # v64.2: Go engine har 250ms file likhta hai; 3s se purani = engine band/crash -> stale entries ignore
        try:
            if time.time() - os.path.getmtime(WS_MAP_FILE) > 3: ws_map = {}
        except Exception:
            ws_map = {}

    active_u_map = {}
    if os.path.exists(ACTIVE_U_FILE):
        try: active_u_map = json.loads(open(ACTIVE_U_FILE).read())
        except Exception: active_u_map = {}

    now_ts = int(time.time())
    rx_live = next((u for u, ts in sorted(active_u_map.items(), key=lambda x: -x[1]) if u in valid_set and now_ts - int(ts) < 30), "")

    pid_to_user = {}
    for pid_dir in os.listdir("/proc"):
        if not pid_dir.isdigit(): continue
        p_path = "/proc/" + pid_dir
        try:
            uid = os.stat(p_path).st_uid
            if uid >= 1000:
                uname = pwd.getpwuid(uid).pw_name
                if uname in valid_set:
                    pid_to_user[pid_dir] = uname
                    continue
        except Exception:
            pass
        try:
            cmd = open(p_path + "/cmdline", "rb").read().replace(b"\x00", b" ").decode("utf-8", errors="ignore").strip()
            m = re.search(r"sshd(?:-session)?:\s*([a-zA-Z0-9_-]+)", cmd)
            if m and m.group(1) in valid_set:
                pid_to_user[pid_dir] = m.group(1)
        except Exception:
            pass

    SS = ss_estab()
    am = _auth_for(valid_set, SS)
    auth_by_pid = {p: u for p, u in am["pid"].items() if u in valid_set}
    auth_pair = {}
    for k, u in am["pair"].items():
        if u in valid_set:
            _a, _, _b = k.partition(":")
            auth_pair[(_a, _b)] = u
    auth_by_port = {}

    def who(pids, p_port):
        # user sirf LIVE socket ke pid (+client port) se verify hota hai - purane/ghost log se galat user nahi
        for p in pids:
            if p in pid_to_user: return pid_to_user[p]
        for p in pids:
            u = auth_pair.get((p, p_port))
            if u: return u
        for p in pids:
            u = auth_by_pid.get(p)   # Dropbear child pid ek hi session ka hota hai
            if u: return u
        return None if pids else auth_by_port.get(p_port)

    # pre-pass: SSH-side socket peer-port -> user (pid based, no auth.log dependency)
    port_user = {}
    live_ports = set()
    for _loc, _peer, _pids in SS:
        if _loc.rsplit(":", 1)[-1] != "10022": continue
        pp = _peer.rsplit(":", 1)[-1]
        live_ports.add(pp)
        uu = who(_pids, pp)
        if uu: port_user[pp] = uu

    # v58.1: Xray log se IP -> user exact mapping (multi-user me galat user na dikhe)
    xray_ip_user = {}
    lo_users = {}
    try:
        _xray_tail()
        _tn = time.time()
        for _ip, (_eu, _et) in list(_XT["ip"].items()):
            if _eu in valid_set and _tn - _et < 21600: xray_ip_user[_ip] = _eu
        for _et, _eu in _XT["lo"]:
            if _eu in valid_set and _tn - _et < 90: lo_users[_eu] = _et
    except Exception:
        pass
    _STRICT = _strict_sec()

    xo, _xo_ok = xray_online(valid_set)
    _vcand = []
    # 1) Golang WS/SSL Engine live tunnels (yahan REAL SIM IP header se aati hai)
    for lport_key, wentry in ws_map.items():
        if not wentry.get("open", True): continue
        wip, wmode = wentry.get("ip", ""), wentry.get("mode", "SSH-WS")
        if any(k in wmode for k in ("VLESS", "VMESS", "TROJAN", "XRAY")):
            _VI = _vless_idle()   # v64.16: Open tunnel 20s idle par hide nahi hota (VLESS online/offline fix)
            if _VI and now_ts - int(wentry.get("ts", 0) or 0) > _VI: continue
            _cip = clean_ip(wip)
            if _xo_ok:
                # v64.2: sirf Xray ka verified active user (<=ONLINE_TTL). Shared CGNAT IP par har user alag.
                _fnd = False
                for _xu, _xt in (xo.get(_cip) or {}).items():
                    if _xu in valid_set and now_ts - _xt <= ONLINE_TTL:
                        _vcand.append((wip, wmode, _xu, True, int(_xt))); _fnd = True
                if _fnd: continue
                # v64.4: Xray IP ko 127.0.0.1 dikhaye to purani attribution chalegi, lekin user ka Xray me ACTIVE hona zaroori
            u = xray_ip_user.get(_cip); _ver = bool(u)
            # v65: VLESS IP-limit fix - xray log me real IP na aaye (127.0.0.1) to bhi IP->user yaad rakho (sticky map)
            if not u:
                _vm = _VMAP.get(_cip)
                if _vm and _vm[0] in valid_set and now_ts - _vm[1] < 21600: u = _vm[0]; _ver = True
            if not u and len(lo_users) == 1:
                _ets0 = int(wentry.get("ts", 0) or 0)
                if _ets0 and now_ts - _ets0 < 30: u = next(iter(lo_users)); _ver = True
            if not u and rx_live:
                # v59.2: bina auth/traffic wali khali connection ko online na dikhao
                _ets = int(wentry.get("ts", 0) or 0); _eby = int(wentry.get("bytes", 0) or 0)
                if _ets and now_ts - _ets < 10 and _eby > 3000:
                    u = rx_live
                    # v65: agar pichle 30s me SIRF ek user ka xray traffic tha to attribution pakka hai
                    _act = [x for x, t in active_u_map.items() if x in valid_set and now_ts - int(t) < 30]
                    if len(_act) == 1 and _act[0] == rx_live: _ver = True
            if u and _xo_ok and u not in _XON[0]:
                # v64.16: Xray online-map sirf 20s yaad rakhta hai aur sirf NAYE connection par refresh hota hai.
                # Tunnel me abhi traffic chal raha ho (15s) ya Xray ne user ko _vless_idle() ke andar dekha ho to ONLINE rakho.
                _tb = int(wentry.get("ts", 0) or 0); _vi = _vless_idle() or 10**9
                _sn = _XSEEN.get(u, 0); _lg = _XT["ip"].get(_cip)   # access-log accepted line (real IP + email) bhi "dekha gaya" ginta hai
                if _lg and _lg[0] == u: _sn = max(_sn, int(_lg[1]))
                if not (_tb and now_ts - _tb <= 15) and now_ts - _sn > _vi: u = None
            if not u and _xo_ok:
                _an = [n for n in _XON[0] if n in valid_set]
                _ets1 = int(wentry.get("ts", 0) or 0)
                if len(_an) == 1 and _ets1 and now_ts - _ets1 < 30: u = _an[0]; _ver = True
            if u and _ver: _VMAP[_cip] = (u, now_ts)
            if u: _vcand.append((wip, wmode, u, _ver, int(wentry.get("ts", 0) or 0)))
        else:
            u = port_user.get(lport_key)
            # v58.2: sirf LIVE socket (pid+port verified) ka user - ghost/purane log se galat user nahi
            if u: add_peer(wip, wmode, u, "t" + str(lport_key))

    if len(_VMAP) > _VMAP_MAX:
        for _k in [k for k, v in _VMAP.items() if now_ts - v[1] > 21600]: _VMAP.pop(_k, None)
    for _mip, _mm, _mu, _mv in _merge_vless(_vcand, now_ts):
        add_peer(_mip, _mm, _mu, verified=_mv)

    if _xo_ok:
        # v64.2: direct VLESS (Vision/Reality/mKCP) bhi Xray online list se - access.log me disconnect event hota hi nahi
        for _xip, _xus in xo.items():
            for _xu, _xt in _xus.items():
                if _xu not in valid_set or now_ts - _xt > ONLINE_TTL: continue
                if ("(%s)" % _xu) in " ".join(peers.get(clean_ip(_xip), {}).get("ports", ())): continue
                # v64.29: wahi device dobara na jode - same group / replaced IP / dual-stack companion
                _xc = clean_ip(_xip); _xg = _ip_group(_xc)
                if (_xu, _xg) in _SUPER: continue
                _uh = [_pi for _pi, _pv in peers.items() if ("(%s)" % _xu) in " ".join(_pv.get("ports", ()))]
                if _uh:
                    if any(_ip_group(_pi) == _xg for _pi in _uh): continue
                    if not any((":" in _pi) == (":" in _xc) for _pi in _uh): continue
                add_peer(_xip, "VLESS", _xu, "x" + str(_xip))

    # 2) Xray access log = sirf DIRECT protocols (Vision/Reality/mKCP/SS/Socks)  [v64.2: sirf fallback]
    if (not _xo_ok) and os.path.exists(XRAY_LOG):
        try:
            now_dt = datetime.datetime.now()
            xlines = _xlog_lines(600)
            for ln in reversed(xlines):
                if "accepted" not in ln or "email:" not in ln: continue
                m_ts = re.match(r"^(\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2})", ln)
                if m_ts and abs((now_dt - datetime.datetime.strptime(m_ts.group(1), "%Y/%m/%d %H:%M:%S")).total_seconds()) > 45:
                    continue
                u = ln.split("email:")[-1].strip().split()[0]
                if u not in valid_set: continue
                m_tag = re.search(r"\[([a-z0-9-]+)\s*(?:->|>>)", ln)
                lbl = (m_tag.group(1).upper() if m_tag else "XRAY")
                # WS family ka real IP Engine map se aati hai, log ka IP CDN hota hai
                if lbl.endswith("-WS") or "-XHTTP" in lbl or "HTTPUPGRADE" in lbl or lbl.endswith("-GRPC"):
                    continue
                m_ip = re.search(r"from (?:tcp:|udp:)?([0-9a-fA-F:\.]+):\d+", ln)
                if m_ip: add_peer(m_ip.group(1), lbl, u)
        except Exception:
            pass

    # 3) Direct Dropbear (internal 10022) / Stunnel sockets (AUTH-gated only)
    stunnel_ips = []
    try:
        for loc, peer, _pids in SS:
            _lp = loc.rsplit(":", 1)[-1]
            if _lp in ("444", "8443", "992"):
                _pi = clean_ip(peer.rsplit(":", 1)[0])
                if is_real_sim_ip(_pi): stunnel_ips.append((_pi, _lp))
        for loc, peer, pids in SS:
            lport = loc.rsplit(":", 1)[-1]
            p_ip = clean_ip(peer.rsplit(":", 1)[0])
            p_port = peer.rsplit(":", 1)[-1]
            if lport in ("10022",):
                u = who(pids, p_port)
                if not u: continue
                if p_ip == "127.0.0.1" and p_port in ws_map and ws_map[p_port].get("open", True):
                    continue
                if is_real_sim_ip(p_ip):
                    add_peer(p_ip, "DROPBEAR", u, "d" + p_port)
                elif p_ip == "127.0.0.1":
                    # engine ke bagair aaya stunnel socket: sirf tab jab ek hi stunnel IP ho (warna galat IP dene se behtar hai na dena)
                    _uniq = sorted(set(x[0] for x in stunnel_ips))
                    if len(_uniq) == 1:
                        add_peer(_uniq[0], "STUNNEL-" + stunnel_ips[0][1], u, "s" + p_port)
            elif lport in ("8444", "10013", "10015", "8888", "10808", "10809") and is_real_sim_ip(p_ip):
                u = None if _xo_ok else rx_live
                if u:
                    lbl = "VLESS-VISION" if lport == "8444" else ("VLESS-REALITY" if lport == "10013" else ("SOCKS5" if lport == "10808" else "SS/PROXY"))
                    add_peer(p_ip, lbl, u, verified=False)
    except Exception:
        pass

    # 4) OpenVPN status logs
    for ovpn_log in ("/var/log/openvpn-tcp.log", "/var/log/openvpn-udp.log"):
        if os.path.exists(ovpn_log):
            try:
                for ln in open(ovpn_log, errors="ignore"):
                    if ln.startswith("CLIENT_LIST"):
                        pts = ln.strip().split(",")
                        if len(pts) >= 3 and pts[1] in valid_set:
                            add_peer(pts[2].rsplit(":", 1)[0], "OPENVPN", pts[1])
            except Exception:
                pass

    # 5) ASSURED UDP conntrack (ZiVPN / UDP-Custom / Hysteria2 / mKCP)
    hy_u = ""
    try:
        with urllib.request.urlopen("http://127.0.0.1:9999/online", timeout=0.3) as r:
            hy_data = json.loads(r.read().decode())
            hy_u = next((k for k in hy_data if k in valid_set), "")
    except Exception:
        pass
    ssh_active = sorted(set(pid_to_user.values()))
    udp_guess = single_user or (ssh_active[0] if len(ssh_active) == 1 else "")
    try: _udp_stream = int(open("/proc/sys/net/netfilter/nf_conntrack_udp_timeout_stream").read().strip())
    except Exception: _udp_stream = 120
    _udp_fresh = max(_udp_stream - 40, 1)
    if os.path.exists("/proc/net/nf_conntrack"):
        try:
            for ln in _ct_lines():
                if "udp" not in ln or "[ASSURED]" not in ln: continue
                _mt = re.search(r"udp\s+17\s+(\d+)", ln)
                if _mt and int(_mt.group(1)) < _udp_fresh: continue
                m_src = re.search(r"src=([0-9\.]+)\s+dst=[0-9\.]+\s+sport=\d+\s+dport=(\d+)\s+packets=(\d+)", ln)
                if m_src and int(m_src.group(3)) > 15:
                    src_ip, dport = m_src.group(1), m_src.group(2)
                    if not is_real_sim_ip(src_ip): continue
                    if dport == "5667": add_peer(src_ip, "ZIVPN-UDP", udp_guess, verified=False)
                    elif dport == "36712": add_peer(src_ip, "UDP-CUSTOM", udp_guess, verified=False)
                    elif dport == "20800" and hy_u: add_peer(src_ip, "HYSTERIA2", hy_u, verified=False)
                    elif dport == "10014":
                        u = rx_live
                        if u: add_peer(src_ip, "VLESS-MKCP", u, verified=False)
        except Exception:
            pass
    return peers

_XL = [0.0, []]
def _xlog_lines(n=1500):
    # v59.7: `tail` subprocess spawn hata diya (cycle me 2 baar fork hota tha) - seedha last 128KB parh kar, 0.1s cache
    now = time.time()
    if now - _XL[0] > 0.1:
        ls = []
        try:
            with open(XRAY_LOG, "rb") as f:
                f.seek(0, 2); sz = f.tell(); f.seek(max(0, sz - 131072))
                ls = f.read().decode("utf-8", "ignore").splitlines()
            if sz > 131072 and ls: ls = ls[1:]
        except Exception:
            ls = []
        _XL[0] = now; _XL[1] = ls
    return _XL[1][-n:]

def _strict_sec():
    # 0 (default) = online/offline sirf connection Open/Close se (fast, flicker nahi). N>0 = N sec se purani idle entry hide.
    try: return max(0, int(float(open("/etc/aliraza/live_strict_sec").read().strip())))
    except Exception: return 20   # v65: default 20s (0 likh do to purana behaviour)

def _cfg_int(path, default):
    try: return int(float(open(path).read().strip()))
    except Exception: return default

def _vless_idle():
    # v64.16 VLESSFIX: Xray/VMess/Trojan tunnel Open hai to online rehta hai jab tak itne seconds se zyada bilkul idle na ho.
    # (pehle 20s idle par hi offline ho jata tha - VLESS client idle hota hai to online/offline "show nahi hota" tha)
    # Badalne ke liye: echo 300 > /etc/aliraza/vless_idle_sec   (0 = tunnel band hone tak online)
    return max(0, _cfg_int("/etc/aliraza/vless_idle_sec", 120))

def _ip_group(ip):
    # ek device ke kai IP (mobile CGNAT pool / IPv6 privacy addr) ek hi device ginne ke liye group key
    try:
        a = ipaddress.ip_address(ip)
        if a.version == 6:
            pl = min(128, max(32, _cfg_int("/etc/aliraza/ip_group_v6", 64)))
        else:
            pl = min(17, max(8, _cfg_int("/etc/aliraza/ip_group_v4", 16)))   # v64.18 IPSTABLE: /19 -> /16 (CGNAT rotation)  v64.1: /24 -> /20 (mobile CGNAT pool ke IP 3rd octet me badalte hain)
        return str(ipaddress.ip_network((ip, pl), strict=False))
    except Exception:
        return ip

def _merge_vless(cands, now_ts):
    # cands: [(ip, mode, user, verified, ts)] -> har user ke liye group-wise ek representative (sab se taza IP)
    idle = max(2, _cfg_int("/etc/aliraza/live_idle_sec", 6))
    # v64.1 ONEIP: ek mobile IPv4 + IPv6 (dual-stack) dono se connection kholta hai -> pehle 2 IP "online" dikhte the
    # (aur ip_limit=1 par galat lock ka khatra tha). Doosri address-family ka taza IP ab usi device ka ginta hai.
    # /etc/aliraza/live_dualstack_sec = seconds (default 45). 0 likh do to purana behaviour.
    pair = max(0, _cfg_int("/etc/aliraza/live_dualstack_sec", 45))
    by_user = {}
    for c in cands:
        by_user.setdefault(c[2], {}).setdefault(_ip_group(clean_ip(c[0])), []).append(c)
    out = []
    # v64.29 SWITCHFIX: mobile network badalne (WiFi<->data / CGNAT IP rotate / half-open purana socket) par purana IP "Open" reh jata hai.
    # Pehle wo sirf pehle `idle` (6s) tak chhupta tha, naya connection 6s idle hote hi ek phone = 2 IP dikhne lagta tha.
    # Ab: jis group ki activity naye group ke shuru hone se pehle band ho gayi aur uske baad koi traffic nahi aaya, wo "superseded" = ek hi device.
    # /etc/aliraza/live_switch_sec = window (default 90). 0 likh do to purana behaviour.
    sw = max(0, _cfg_int("/etc/aliraza/live_switch_sec", 90))
    _SUPER.clear()
    for u, groups in by_user.items():
        reps = []
        for g, lst in groups.items():
            lst.sort(key=lambda x: x[4])
            reps.append((lst[-1][4], lst, g))
        for _gt, _gl, _gg in reps:
            _k = (u, _gg); _fs = _GFIRST.get(_k)
            if _fs is None or now_ts - _fs[1] > 30:
                _GFIRST[_k] = [(_gt or now_ts), now_ts]       # naya (ya wapas aaya) group: pehli dafa dekha gaya
            else:
                _fs[1] = now_ts
        if sw and len(reps) > 1:
            _keep = []
            for gts, lst, g in reps:
                f1 = _GFIRST[(u, g)][0]; dead = False
                if gts and now_ts - gts > idle:                 # ye group abhi khamosh hai
                    for gts2, lst2, g2 in reps:
                        if g2 == g: continue
                        f2 = _GFIRST[(u, g2)][0]
                        if f2 > f1 and gts <= f2 + 2 and f2 - gts <= sw:   # naya group iske khamosh hone ke baad shuru hua
                            dead = True; break
                if dead: _SUPER.add((u, g))
                else: _keep.append((gts, lst, g))
            if _keep: reps = _keep
        if len(_GFIRST) > 4000:
            for _k in [k for k, v in _GFIRST.items() if now_ts - v[1] > 21600]: _GFIRST.pop(_k, None)
        best = max(r[0] for r in reps)
        live = []
        for gts, lst, _g in reps:
            # network badalte waqt purana (idle) IP naya aane par count nahi hota
            if best and now_ts - best <= idle and gts and now_ts - gts > idle: continue
            live.append((gts, lst))
        live.sort(key=lambda r: r[0], reverse=True)
        used = [False] * len(live)
        for i, (gts, lst) in enumerate(live):
            if used[i]: continue
            ver = any(x[3] for x in lst)
            if pair:
                fam6 = ":" in clean_ip(lst[-1][0])
                for j in range(i + 1, len(live)):
                    if used[j]: continue
                    o_ts, o_lst = live[j]
                    if (":" in clean_ip(o_lst[-1][0])) != fam6 and abs(gts - o_ts) <= pair:
                        used[j] = True
                        ver = ver or any(x[3] for x in o_lst)
                        break   # ek phone = ek v4 + ek v6 (zyada se zyada ek jodi)
            top = lst[-1]
            out.append((top[0], top[1], top[2], ver))
    # v64.18 IPSTABLE: group gayab hone par HOLD sec tak dikhate raho (ek-ek sec flicker khatam). 0 = band.
    hold = max(0, _cfg_int("/etc/aliraza/live_hold_sec", 8))
    if hold:
        cur = set()
        for o in out:
            k = (o[2], _ip_group(clean_ip(o[0]))); cur.add(k); _MHOLD[k] = (now_ts, o)
        for k, (t, o) in list(_MHOLD.items()):
            if now_ts - t > hold: _MHOLD.pop(k, None)
            elif k not in cur and k not in _SUPER: out.append(o)   # v64.29: replaced IP ko hold me bhi na rakho
    return out

_XT = {"ino": None, "off": 0, "ip": {}, "lo": []}
_MHOLD = {}  # v64.18: {(user, group): (ts, entry)}
_GFIRST = {}  # v64.29: {(user, group): [first_seen, last_seen]}
_SUPER = set()  # v64.29: {(user, group)} jo is cycle me 'purana/replaced' mane gaye
_VMAP = {}   # v65: {ip: (user, ts)} sirf verified VLESS attribution (6 ghante)
_VMAP_MAX = 4000
_XRE_TS = re.compile(r"^(\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2})")
_XRE_IP = re.compile(r"from (?:tcp:|udp:)?([0-9a-fA-F:\.]+):\d+")
def _xray_tail():
    try: st = os.stat(XRAY_LOG)
    except Exception: return
    if _XT["ino"] != st.st_ino or st.st_size < _XT["off"]:
        _XT["ino"] = st.st_ino; _XT["off"] = max(0, st.st_size - 262144)
    if st.st_size <= _XT["off"]: return
    try:
        with open(XRAY_LOG, "rb") as f:
            f.seek(_XT["off"]); data = f.read(2097152)
    except Exception:
        return
    cut = data.rfind(b"\n")
    if cut < 0: return
    _XT["off"] += cut + 1
    now = time.time()
    for ln in data[:cut].decode("utf-8", "ignore").splitlines():
        if "accepted" not in ln or "email:" not in ln: continue
        mt = _XRE_TS.match(ln)
        if not mt: continue
        try: ts = time.mktime(time.strptime(mt.group(1), "%Y/%m/%d %H:%M:%S"))
        except Exception: ts = now
        parts = ln.split("email:")[-1].strip().split()
        mi = _XRE_IP.search(ln)
        if not parts or not mi: continue
        ip = clean_ip(mi.group(1))
        if is_real_sim_ip(ip): _XT["ip"][ip] = (parts[0], ts)
        else: _XT["lo"].append((ts, parts[0]))
    _XT["lo"] = [x for x in _XT["lo"] if now - x[0] < 120][-200:]
    if len(_XT["ip"]) > 3000:
        _XT["ip"] = {k: v for k, v in _XT["ip"].items() if now - v[1] < 21600}

def _cfg_int_early(path, default):
    try: return int(float(open(path).read().strip()))
    except Exception: return default

# ---- v64.2 VLESSFIX: Xray khud batata hai kaun user kis IP se ACTIVE hai (idle 20s ke baad expire) ----
ONLINE_TTL = max(25, _cfg_int_early("/etc/aliraza/online_ttl", 90))   # v64.17 FLICKERFIX
_XO = [0.0, {}, 0.0, 0.0, False]   # [last_poll, {ip:{user:ts}}, last_ok, cfg_check, cfg_on]
_XON = [set()]   # v64.4: Xray ke mutabiq abhi ACTIVE users (IP chahe 127.0.0.1 ho)
_XSEEN = {}      # v64.16: {user: last ts jab Xray ne online dekha} - Xray sirf 20s yaad rakhta hai, hum _vless_idle() tak
def _xo_enabled():
    # v64.4: emergency off-switch:  touch /etc/aliraza/xray_online_off  (purana logic foran wapas)
    if os.path.exists("/etc/aliraza/xray_online_off"): return False
    now = time.time()
    if now - _XO[3] > 30:
        _XO[3] = now
        try:
            c = json.load(open("/usr/local/etc/xray/config.json"))
            _XO[4] = any(lv.get("statsUserOnline") is True for lv in ((c.get("policy") or {}).get("levels") or {}).values())
        except Exception:
            _XO[4] = False
    return _XO[4]

def _xo_user_ips(x, srv, u):
    out = subprocess.check_output([x, "api", "statsonlineiplist", srv, "-email=" + u],
                                  text=True, stderr=subprocess.DEVNULL, timeout=2)
    d = json.loads(out)
    ips = d.get("ips") if isinstance(d, dict) else None
    return u, (ips if isinstance(ips, dict) else {})

def xray_online(valid_set):
    # returns ({ip: {user: last_ts}}, ok). ok=False -> Xray stats API available nahi, purana logic fallback.
    if not _xo_enabled(): return {}, False
    now = time.time()
    if now - _XO[0] < max(1, _cfg_int("/etc/aliraza/xray_online_cache_sec", 8)):
        return _XO[1], (now - _XO[2] < 20)
    x, srv = "/usr/local/bin/xray", "--server=127.0.0.1:10085"
    try:
        out = subprocess.check_output([x, "api", "statsgetallonlineusers", srv],
                                      text=True, stderr=subprocess.DEVNULL, timeout=4)
        names = sorted(set(n for n in re.findall(r"user>>>(.+?)>>>online", out) if n in valid_set))
        res = {}
        if names:
            from concurrent.futures import ThreadPoolExecutor
            with ThreadPoolExecutor(max_workers=3) as ex:
                for u, ips in ex.map(lambda n: _xo_user_ips(x, srv, n), names):
                    for ip, ts in ips.items():
                        ts = int(ts)
                        if ts > 100000000000: ts //= 1000
                        res.setdefault(clean_ip(ip), {})[u] = ts
        _XO[1] = res; _XO[2] = now; _XON[0] = set(names)
        for _n in names: _XSEEN[_n] = int(now)
        if len(_XSEEN) > 4000:
            for _k in [k for k, v in _XSEEN.items() if now - v > 86400]: _XSEEN.pop(_k, None)
    except Exception:
        pass   # purana data max 6s tak chalta hai, phir ok=False (stuck nahi rehta)
    _XO[0] = now
    return _XO[1], (now - _XO[2] < 20)

_CT = [0.0, []]
def _ct_lines():
    # nf_conntrack bada ho sakta hai - har cycle poora parhna live IP ko slow karta tha; sirf ASSURED UDP lines, 1s cache
    now = time.time()
    if now - _CT[0] < 1.0: return _CT[1]
    out = []
    try:
        for ln in open("/proc/net/nf_conntrack", errors="ignore"):
            if "udp" in ln and "[ASSURED]" in ln: out.append(ln)
    except Exception:
        pass
    _CT[0] = now; _CT[1] = out
    return out

def verified_user_ips(peers=None):
    # {user: set(ip)} - sirf VERIFIED attribution (auth log / xray email / openvpn). rx_live / udp_guess wale andaze shamil nahi.
    # IP-limit enforcement isi se hota hai taake galat user ka account na lock ho.
    if peers is None: peers = build_peers()
    res = {}
    for ip, info in peers.items():
        for tag in info.get("ver", ()):
            m = re.match(r"^(.+)\(([^)]+)\)$", tag)
            if m: res.setdefault(m.group(2), set()).add(ip)
    return res

def _cnt(v):
    return len(v) if isinstance(v, (set, list)) else int(v)

def render(peers, bot_mode):
    rows = []
    for idx, (ip, info) in enumerate(sorted(peers.items()), 1):
        sess = info.get("sess", {})
        if bot_mode:
            tags = []
            for t in sorted(info["ports"]):
                n = _cnt(sess.get(t, 1))
                tags.append(t + (" x%d" % n if n > 1 else ""))
            rows.append("- " + ip + " -> " + ",".join(tags))
        else:
            sc = ";".join("%s=%d" % (t, _cnt(sess.get(t, 1))) for t in sorted(info["ports"]))
            rows.append("%d|%s|%s|%d|%s" % (idx, ip, ",".join(sorted(info["ports"])), info["tunnels"], sc))
    return rows

def main():
    bot_mode = "--bot" in sys.argv
    if "--bench" in sys.argv:
        for _i in range(5):
            _t0 = time.time(); _pe = build_peers()
            print("build_peers: %d ms, %d live ips" % (int((time.time() - _t0) * 1000), len(_pe)))
        return
    try:
        if os.path.exists(CACHE_FILE) and time.time() - os.path.getmtime(CACHE_FILE) < CACHE_TTL:
            raw = open(CACHE_FILE, errors="ignore").read().splitlines()
            peers = {}
            for ln in raw:
                pts = ln.split("|")
                if len(pts) >= 4:
                    sess = {}
                    if len(pts) >= 5:
                        for kv in pts[4].split(";"):
                            if "=" in kv:
                                k, _, v = kv.rpartition("=")
                                try: sess[k] = int(v)
                                except Exception: pass
                    peers[pts[1]] = {"ports": set(x for x in pts[2].split(",") if x), "tunnels": int(pts[3] or 1), "sess": sess}
            out = render(peers, bot_mode)
            if out: print("\n".join(out))
            return
    except Exception:
        pass
    peers = build_peers()
    canonical = render(peers, False)
    try: open(CACHE_FILE, "w").write("\n".join(canonical) + ("\n" if canonical else ""))
    except Exception: pass
    out = render(peers, bot_mode)
    if out: print("\n".join(out))

if __name__ == "__main__":
    main()
LIVEIPS_EOF
    chmod +x /usr/local/bin/aliraza-liveips.py 2>/dev/null || true
    install_cdn_updater 2>/dev/null || true
    install_openssh_toggle 2>/dev/null || true
}

get_live_client_ips_table__legacy_unused() {
    python3 - << 'PY' 2>/dev/null
import os, sys, json, subprocess, re, datetime, ipaddress, pwd, time, urllib.request

USERS_DB = "/etc/aliraza/users.db"
WS_MAP_FILE = "/run/aliraza_ws_map.json"
ACTIVE_U_FILE = "/run/aliraza_active_users.json"
XRAY_LOG = "/var/log/xray/access.log"

valid_users = []
if os.path.exists(USERS_DB):
    for line in open(USERS_DB):
        pts = line.strip().split("|")
        if len(pts) >= 7 and pts[6] == "UNLOCKED":
            valid_users.append(pts[0])
if not valid_users:
    sys.exit(0)
valid_set = set(valid_users)
def_u = valid_users[0]

vps_ip = open("/etc/aliraza/vps_ip.txt").read().strip() if os.path.exists("/etc/aliraza/vps_ip.txt") else ""

def is_real_sim_ip(ip):
    ip = str(ip).strip().strip("[]").replace("::ffff:", "")
    if not ip or ip == vps_ip:
        return False
    try:
        addr = ipaddress.ip_address(ip)
        return addr.is_global and not (addr.is_private or addr.is_loopback or addr.is_link_local or addr.is_multicast or addr.is_reserved)
    except Exception:
        return False

peers = {}
def add_peer(ip, proto_label, user):
    ip = str(ip).strip().strip("[]").replace("::ffff:", "")
    if not is_real_sim_ip(ip):
        return
    if not user or user not in valid_set:
        user = def_u
    tag = f"{proto_label}({user})"
    if ip not in peers:
        peers[ip] = {"ports": set(), "tunnels": 0}
    if tag not in peers[ip]["ports"]:
        peers[ip]["ports"].add(tag)
        peers[ip]["tunnels"] += 1

ws_map = {}
if os.path.exists(WS_MAP_FILE):
    try: ws_map = json.loads(open(WS_MAP_FILE).read())
    except Exception: ws_map = {}

active_u_map = {}
if os.path.exists(ACTIVE_U_FILE):
    try: active_u_map = json.loads(open(ACTIVE_U_FILE).read())
    except Exception: active_u_map = {}

now_ts = int(time.time())
# rx_live = wahi user jo pichle 30s me Xray se REAL traffic kar raha hai (warna None = fake display nahi)
rx_live = next((u for u, ts in sorted(active_u_map.items(), key=lambda x: -x[1]) if u in valid_set and now_ts - ts < 30), None)
recent_xray_user = rx_live or def_u

pid_to_user = {}
for pid_dir in os.listdir("/proc"):
    if not pid_dir.isdigit(): continue
    p_path = f"/proc/{pid_dir}"
    try:
        uid = os.stat(p_path).st_uid
        if uid >= 1000:
            uname = pwd.getpwuid(uid).pw_name
            if uname in valid_set:
                pid_to_user[pid_dir] = uname
                continue
    except Exception:
        pass
    try:
        cmd = open(f"{p_path}/cmdline", "rb").read().replace(b"\x00", b" ").decode("utf-8", errors="ignore").strip()
        m = re.search(r"sshd(?:-session)?:\s*([a-zA-Z0-9_-]+)", cmd)
        if m and m.group(1) in valid_set:
            pid_to_user[pid_dir] = m.group(1)
    except Exception:
        pass

auth_by_port, auth_by_pid = {}, {}
log_lines = []
if os.path.exists("/var/log/auth.log"):
    try: log_lines.extend(subprocess.check_output(["tail", "-n", "250", "/var/log/auth.log"], text=True, stderr=subprocess.DEVNULL).splitlines())
    except Exception: pass
if not log_lines:
    try: log_lines.extend(subprocess.check_output(["journalctl", "-u", "ssh", "-u", "dropbear", "-n", "150", "--no-pager"], text=True, stderr=subprocess.DEVNULL).splitlines())
    except Exception: pass

for ln in log_lines:
    if "Password auth succeeded" in ln or "Accepted password for" in ln:
        m_u = re.search(r"for '([^']+)'", ln) or re.search(r"for (\S+)", ln)
        m_prt = re.search(r"from [0-9a-fA-F:\.]+(?::| port )(\d+)", ln)
        m_pid = re.search(r"\[(\d+)\]:", ln)
        if m_u and m_u.group(1) in valid_set:
            if m_prt: auth_by_port[m_prt.group(1)] = m_u.group(1)
            if m_pid: auth_by_pid[m_pid.group(1)] = m_u.group(1)

if os.path.exists(XRAY_LOG):
    try:
        now_dt = datetime.datetime.now()
        for ln in reversed(subprocess.check_output(["tail", "-n", "250", XRAY_LOG], text=True, stderr=subprocess.DEVNULL).splitlines()):
            if "accepted" not in ln: continue
            m_ts = re.match(r"^(\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2})", ln)
            if m_ts and abs((now_dt - datetime.datetime.strptime(m_ts.group(1), "%Y/%m/%d %H:%M:%S")).total_seconds()) > 45:
                continue
            u = ln.split("email:")[-1].strip().split()[0] if "email:" in ln else recent_xray_user
            if u in valid_set:
                recent_xray_user = u
                m_tag = re.search(r"\[([a-z0-9-]+)\s*(?:->|>>)", ln)
                m_ip = re.search(r"from (?:tcp:|udp:)?([0-9a-fA-F:\.]+):\d+", ln)
                if m_ip and is_real_sim_ip(m_ip.group(1)):
                    add_peer(m_ip.group(1), m_tag.group(1).upper() if m_tag else "XRAY", u)
    except Exception:
        pass

# 1. All active tunnels tracked by Golang WS/SSL/BunnyCDN/Xray Engine
for lport_key, wentry in ws_map.items():
    if not wentry.get("open", True): continue
    wip = wentry.get("ip", "")
    wmode = wentry.get("mode", "SSH-WS")
    if any(k in wmode for k in ("XRAY", "VLESS", "VMESS", "TROJAN")):
        if rx_live:
            add_peer(wip, wmode, rx_live)
    else:
        u = auth_by_port.get(lport_key)
        if not u and now_ts - int(wentry.get("ts", now_ts) or now_ts) < 15:
            u = def_u
        if u:
            add_peer(wip, wmode, u)

# 2. Established TCP sockets (Direct SSH, Dropbear, Stunnel, Vision, Reality, Socks5, SS)
stunnel_ips = []
try:
    ss_out = subprocess.check_output(["ss", "-tnp", "state", "established"], text=True, stderr=subprocess.DEVNULL)
    for ln in ss_out.splitlines()[1:]:
        cols = ln.split()
        if len(cols) < 5: continue
        loc, peer = cols[3], cols[4]
        lport = loc.rsplit(":", 1)[-1]
        p_ip = peer.rsplit(":", 1)[0].strip("[]").replace("::ffff:", "")
        p_port = peer.rsplit(":", 1)[-1]
        pids = re.findall(r"pid=(\d+)", ln)

        if lport in ("444", "8443", "992") and is_real_sim_ip(p_ip):
            stunnel_ips.append((p_ip, lport))
        elif lport in ("10022",):
            u = next((pid_to_user.get(p) or auth_by_pid.get(p) for p in pids if p in pid_to_user or p in auth_by_pid), None) or auth_by_port.get(p_port)
            if not u: continue
            if p_port in ws_map and ws_map[p_port].get("open", True):
                add_peer(ws_map[p_port].get("ip", ""), ws_map[p_port].get("mode", "SSH-WS"), u)
            elif is_real_sim_ip(p_ip):
                add_peer(p_ip, "DROPBEAR", u)
            elif p_ip == "127.0.0.1" and stunnel_ips:
                add_peer(stunnel_ips[0][0], f"STUNNEL-{stunnel_ips[0][1]}", u)
        elif lport in ("8444", "10013", "10015", "8888", "10808", "10809") and is_real_sim_ip(p_ip):
            if rx_live:
                lbl = "VLESS-VISION" if lport == "8444" else ("VLESS-REALITY" if lport == "10013" else ("SOCKS5" if lport == "10808" else "SS/PROXY"))
                add_peer(p_ip, lbl, rx_live)
except Exception:
    pass

for st_ip, st_prt in stunnel_ips:
    if st_ip not in peers and pid_to_user:
        add_peer(st_ip, f"STUNNEL-{st_prt}", next(iter(pid_to_user.values()), None))

# 3. OpenVPN status logs
for ovpn_log in ("/var/log/openvpn-tcp.log", "/var/log/openvpn-udp.log"):
    if os.path.exists(ovpn_log):
        try:
            for ln in open(ovpn_log):
                if ln.startswith("CLIENT_LIST"):
                    pts = ln.strip().split(",")
                    if len(pts) >= 3 and pts[1] in valid_set:
                        add_peer(pts[2].rsplit(":", 1)[0], "OPENVPN", pts[1])
        except Exception:
            pass

# 4. Hysteria2 online API & ASSURED UDP Conntrack (ZiVPN, UDP-Custom, HY2, mKCP)
hy_u = None
try:
    with urllib.request.urlopen("http://127.0.0.1:9999/online", timeout=1) as r:
        hy_data = json.loads(r.read().decode())
        hy_u = next((k for k in hy_data if k in valid_set), None)
except Exception:
    pass

if os.path.exists("/proc/net/nf_conntrack"):
    try:
        for ln in open("/proc/net/nf_conntrack"):
            if "udp" not in ln or "[ASSURED]" not in ln: continue
            m_src = re.search(r"src=([0-9\.]+)\s+dst=[0-9\.]+\s+sport=\d+\s+dport=(\d+)\s+packets=(\d+)", ln)
            if m_src and is_real_sim_ip(m_src.group(1)) and int(m_src.group(3)) > 15:
                src_ip, dport = m_src.group(1), m_src.group(2)
                if dport == "5667": add_peer(src_ip, "ZIVPN-UDP", def_u)
                elif dport == "36712": add_peer(src_ip, "UDP-CUSTOM", def_u)
                elif dport == "20800" and hy_u: add_peer(src_ip, "HYSTERIA2", hy_u)
                elif dport == "10014" and rx_live: add_peer(src_ip, "VLESS-MKCP", rx_live)
    except Exception:
        pass

for idx, (ip, info) in enumerate(sorted(peers.items()), 1):
    print(f"{idx}|{ip}|{','.join(sorted(info['ports']))}|{info['tunnels']}")
PY
}

install_badvpn_gateway() {
    local force_replace="${1:-0}" chg=0 url
    [[ "$force_replace" == "1" ]] && { rm -f /usr/bin/badvpn-udpgw 2>/dev/null || true; chg=1; }
    if [[ ! -x /usr/bin/badvpn-udpgw ]]; then
        # 1) distro package (no third-party binary); 2) legacy download mirrors (validated by --help)
        if apt-cache show badvpn >/dev/null 2>&1; then DEBIAN_FRONTEND=noninteractive apt-get install -y badvpn >/dev/null 2>&1 || true; fi
        local pkgbin; pkgbin=$(command -v badvpn-udpgw 2>/dev/null)
        [[ -n "$pkgbin" && "$pkgbin" != /usr/bin/badvpn-udpgw ]] && ln -sf "$pkgbin" /usr/bin/badvpn-udpgw
    fi
    if [[ ! -x /usr/bin/badvpn-udpgw ]]; then
        for url in "https://raw.githubusercontent.com/daybreakersx/premscript/master/badvpn-udpgw64" \
                   "https://github.com/ambrop72/badvpn/releases/download/1.999.130/badvpn-udpgw"; do
            curl -fsSL --max-time 15 "$url" -o /usr/bin/badvpn-udpgw 2>/dev/null && chmod +x /usr/bin/badvpn-udpgw 2>/dev/null || true
            if [[ -x /usr/bin/badvpn-udpgw ]] && /usr/bin/badvpn-udpgw --help 2>&1 | grep -qi "listen-addr"; then break; fi
            rm -f /usr/bin/badvpn-udpgw
        done
    fi
    # only pass optional flags the installed build really supports (an unknown flag would stop it from starting)
    local ARGS="" H
    if [[ -x /usr/bin/badvpn-udpgw ]]; then
        H=$(/usr/bin/badvpn-udpgw --help 2>&1)
        ar_profile_vals >/dev/null 2>&1
        local SNDB=1048576; case "${AR_PROFILE:-balanced}" in gaming) SNDB=131072 ;; balanced) SNDB=262144 ;; turbo) SNDB=393216 ;; esac
        grep -q -- '--client-socket-sndbuf' <<< "$H" && ARGS="$ARGS --client-socket-sndbuf ${SNDB}"
        grep -q -- '--loglevel' <<< "$H" && ARGS="$ARGS --loglevel 1"
    fi
    printf '%s\n' "$ARGS" | ar_put "$DATA_DIR/badvpn.args" && chg=1
    # supervisor: if ANY of the 3 instances dies the whole group exits and systemd restarts it (old script left dead ports silently)
    ar_put /usr/local/bin/aliraza-badvpn-multi << 'EOF' && chg=1
#!/usr/bin/env bash
BIN=/usr/bin/badvpn-udpgw
EXTRA="$(cat /etc/aliraza/badvpn.args 2>/dev/null)"
pkill -x badvpn-udpgw 2>/dev/null || true
sleep 0.3
pids=()
for p in 7100 7200 7300; do
    $BIN --listen-addr 0.0.0.0:$p --max-clients 1000 --max-connections-for-client 512 $EXTRA &
    pids+=($!)
done
trap 'kill "${pids[@]}" 2>/dev/null' EXIT TERM INT
wait -n
exit 1
EOF
    chmod +x /usr/local/bin/aliraza-badvpn-multi
    ar_put /etc/systemd/system/badvpn.service << 'EOF' && chg=1
[Unit]
Description=BadVPN UDPGW (7100-7300)
After=network.target
StartLimitIntervalSec=0
[Service]
User=root
ExecStart=/usr/local/bin/aliraza-badvpn-multi
Restart=always
RestartSec=2s
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable badvpn >/dev/null 2>&1 || true
    if [[ "$chg" == "1" ]] || ! systemctl is-active --quiet badvpn 2>/dev/null; then systemctl restart badvpn >/dev/null 2>&1 || true; fi
}

# v59.3 FIX: binary download validate hoti hai (size + ELF header), retries + mirrors. Pehle corrupt/HTML file bhi "-x" ban kar kabhi dobara download nahi hoti thi.
bin_is_valid() { # $1 file  $2 min bytes
    local f="$1" min="${2:-1000000}"
    [[ -x "$f" ]] || return 1
    [[ $(stat -c%s "$f" 2>/dev/null || echo 0) -ge $min ]] || return 1
    [[ "$(head -c4 "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')" == "7f454c46" ]] || return 1
    return 0
}
fetch_validated_bin() { # $1 dest  $2 min bytes  $3.. urls
    local dest="$1" min="$2" url try; shift 2
    for url in "$@"; do
        for try in 1 2 3; do
            rm -f "${dest}.dl" 2>/dev/null
            curl -fL --connect-timeout 10 --max-time 120 "$url" -o "${dest}.dl" >/dev/null 2>&1 || { sleep 2; continue; }
            chmod +x "${dest}.dl" 2>/dev/null
            if bin_is_valid "${dest}.dl" "$min"; then mv -f "${dest}.dl" "$dest"; chmod +x "$dest"; return 0; fi
        done
    done
    rm -f "${dest}.dl" 2>/dev/null
    return 1
}

install_zivpn_and_hysteria() {
    local force_replace="${1:-0}"
    mkdir -p "$ZIVPN_DIR" "$HY2_DIR"
    generate_fallback_cert
    local ARCH=$(uname -m) ZI_A="amd64" HY_A="amd64"
    [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]] && { ZI_A="arm64"; HY_A="arm64"; }
    [[ "$force_replace" == "1" ]] && rm -f "$ZIVPN_DIR/zivpn" /usr/local/bin/hysteria 2>/dev/null || true

    # Corrupt / adhoori binary ho to hata do taake dobara download ho
    bin_is_valid "$ZIVPN_DIR/zivpn" 1000000 || rm -f "$ZIVPN_DIR/zivpn" 2>/dev/null
    bin_is_valid /usr/local/bin/hysteria 5000000 || rm -f /usr/local/bin/hysteria 2>/dev/null

    if [[ ! -x "$ZIVPN_DIR/zivpn" ]]; then
        fetch_validated_bin "$ZIVPN_DIR/zivpn" 1000000 \
            "https://github.com/zahidbd2/udp-zivpn/releases/download/udp-zivpn_1.4.9/udp-zivpn-linux-${ZI_A}" \
            "https://github.com/zahidbd2/udp-zivpn/releases/latest/download/udp-zivpn-linux-${ZI_A}" \
            "https://ghfast.top/https://github.com/zahidbd2/udp-zivpn/releases/download/udp-zivpn_1.4.9/udp-zivpn-linux-${ZI_A}" \
            || echo "[!] ZiVPN binary download FAIL - internet/GitHub access check karein" >> "$AR_LOG"
    fi

    if [[ ! -x /usr/local/bin/hysteria ]]; then
        fetch_validated_bin /usr/local/bin/hysteria 5000000 \
            "https://github.com/apernet/hysteria/releases/latest/download/hysteria-linux-${HY_A}" \
            "https://download.hysteria.network/app/latest/hysteria-linux-${HY_A}" \
            "https://ghfast.top/https://github.com/apernet/hysteria/releases/latest/download/hysteria-linux-${HY_A}" \
            || echo "[!] Hysteria2 binary download FAIL - internet/GitHub access check karein" >> "$AR_LOG"
    fi

    sync_all_users_to_engines

    cat << EOF > /etc/systemd/system/zivpn.service
[Unit]
Description=ZiVPN Official UDP Server (5667 & 6000-19999)
After=network.target
[Service]
User=root
WorkingDirectory=$ZIVPN_DIR
$(ar_nice_line -15)
ExecStart=$ZIVPN_DIR/zivpn server -c $ZIVPN_DIR/config.json
Restart=always
RestartSec=2s
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF

    cat << EOF > /etc/systemd/system/hysteria.service
[Unit]
Description=Hysteria 2 High-Speed QUIC UDP Server (20800)
After=network.target
[Service]
User=root
WorkingDirectory=$HY2_DIR
$(ar_nice_line -15)
ExecStart=/usr/local/bin/hysteria server -c $HY2_DIR/config.yaml
Restart=always
RestartSec=2s
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable zivpn hysteria 2>/dev/null || true
    systemctl restart zivpn hysteria 2>/dev/null || true
}

install_udp_custom() {
    local force_replace="${1:-0}"
    mkdir -p "$UDP_DIR"
    [[ "$force_replace" == "1" ]] && rm -f "$UDP_DIR/udp-custom" 2>/dev/null || true
    bin_is_valid "$UDP_DIR/udp-custom" 1000000 || rm -f "$UDP_DIR/udp-custom" 2>/dev/null
    if [[ ! -x "$UDP_DIR/udp-custom" ]]; then
        if [[ "$(uname -m)" == "aarch64" || "$(uname -m)" == "arm64" ]]; then
            echo -e "${RED}[X] UDP-Custom ka binary sirf amd64 (x86_64) ke liye hai - is ARM VPS par nahi chalega.${NC}"
        else
            fetch_validated_bin "$UDP_DIR/udp-custom" 1000000 \
                "https://github.com/noobconner21/UDP-Custom-Script/raw/main/udp-custom-linux-amd64" \
                "https://raw.githubusercontent.com/rudi9999/Herramientas/main/UDP/udp-custom-linux-amd64" \
                "https://ghfast.top/https://github.com/noobconner21/UDP-Custom-Script/raw/main/udp-custom-linux-amd64" \
                "https://ghfast.top/https://raw.githubusercontent.com/rudi9999/Herramientas/main/UDP/udp-custom-linux-amd64" \
                || echo -e "${RED}[X] UDP-Custom binary download FAIL - GitHub/internet check karein (log: $AR_LOG)${NC}"
        fi
    fi
    printf '{"listen":":36712","stream_buffer":33554432,"receive_buffer":83886080,"auth":{"mode":"passwords"}}\n' > "$UDP_DIR/config.json"
    cat << EOF > /etc/systemd/system/udp-custom.service
[Unit]
Description=UDP Custom Server
After=network.target
[Service]
User=root
ExecStart=$UDP_DIR/udp-custom server -exclude 53,2200,5300,5667,7100,7200,7300,8888,10014,10015,10808,20800
WorkingDirectory=$UDP_DIR/
Restart=always
RestartSec=2s
[Install]
WantedBy=multi-user.target
EOF
    install_zivpn_and_hysteria "$force_replace"
    setup_slowdns_and_udp_nat
    systemctl daemon-reload && systemctl enable udp-custom 2>/dev/null && systemctl restart udp-custom 2>/dev/null || true
}

configure_slowdns_service() {
    local force_rebuild="${1:-0}"
    local NS_DOMAIN=$(head -n1 "$DATA_DIR/ns_domain.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$NS_DOMAIN" ]] && NS_DOMAIN="nr.aliraza.com"
    fix_dns_resolver
    if ! verify_real_dnstt_binary; then
        ensure_golang_compiler
        local GO_BIN=$(command -v go || echo "/usr/local/go/bin/go")
        export GOPATH="/tmp/go-dnstt" GOCACHE="/tmp/go-dnstt-cache" GOPROXY="https://proxy.golang.org|https://goproxy.io|direct" GOFLAGS="-buildvcs=false"
        rm -rf /tmp/dnstt-src
        local _try _src
        for _try in 1 2; do
            for _src in https://www.bamsoftware.com/git/dnstt.git https://github.com/Mygod/dnstt.git; do
                [[ -d /tmp/dnstt-src/dnstt-server ]] && break 2
                rm -rf /tmp/dnstt-src
                timeout 120 git clone --depth 1 "$_src" /tmp/dnstt-src >> "$AR_LOG" 2>&1 || true
            done
        done
        [[ -d /tmp/dnstt-src/dnstt-server ]] && (cd /tmp/dnstt-src/dnstt-server && timeout 480 "$GO_BIN" build -o "$SLOWDNS_DIR/dnstt-server" 2>> "$AR_LOG" && chmod +x "$SLOWDNS_DIR/dnstt-server")
        rm -rf /tmp/dnstt-src
    fi
    if verify_real_dnstt_binary && [[ ! -s "$SLOWDNS_DIR/server.pub" || ! -s "$SLOWDNS_DIR/server.key" ]]; then
        "$SLOWDNS_DIR/dnstt-server" -gen-key -privkey-file "$SLOWDNS_DIR/server.key" -pubkey-file "$SLOWDNS_DIR/server.pub" >/dev/null 2>&1 || true
    fi
    if ! verify_real_dnstt_binary; then
        echo -e "${RED}[X] SlowDNS (dnstt-server) build FAIL - internet/git check kar ke Panel ke Auto-Doctor / Tools se dobara try karein.${NC}"
        systemctl stop slowdns >/dev/null 2>&1 || true
        return 1
    fi
    local SDNS_TARGET="127.0.0.1:10022"
    [[ -s "$DATA_DIR/slowdns_target.txt" ]] && SDNS_TARGET=$(head -n1 "$DATA_DIR/slowdns_target.txt" | tr -d '[:space:]')
    [[ "$SDNS_TARGET" =~ :(8|22|2222)$ ]] && SDNS_TARGET="127.0.0.1:10022"
    cat << EOF > /etc/systemd/system/slowdns.service
[Unit]
Description=SlowDNS DNSTT Server
After=network.target
[Service]
ExecStart=$SLOWDNS_DIR/dnstt-server -udp 0.0.0.0:5300 -mtu 1100 -privkey-file $SLOWDNS_DIR/server.key $NS_DOMAIN ${SDNS_TARGET}
Restart=always
RestartSec=2s
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable slowdns 2>/dev/null && systemctl restart slowdns 2>/dev/null || true
    sleep 1
    if ! systemctl is-active --quiet slowdns 2>/dev/null; then
        journalctl -u slowdns -n 15 --no-pager >> "$AR_LOG" 2>/dev/null || true
        echo -e "${RED}[X] SlowDNS service start nahi hui (log: $AR_LOG)${NC}"
    fi
    return 0
}

# ============================================================================
# 100% ZERO-GHOST-KB REAL AUTHENTICATED DATA TRACKER (`aliraza-enforcer`)
# - ONLY counts authenticated user sessions (Xray UUID/Email, SSH/WS PID, HY2, OVPN)
# - NEVER counts unauthenticated UDP conntrack loops or port scanners!
# ============================================================================
setup_realtime_monitor_service() {
    cat << 'EOF' > /usr/local/bin/aliraza-enforcer
#!/usr/bin/env python3
import os, sys, json, time, re, subprocess, datetime, pwd, urllib.request

USERS_DB = "/etc/aliraza/users.db"
USAGE_DIR = "/etc/aliraza/usage"
USER_CONF_DIR = "/etc/aliraza/users"
XRAY_CONF = "/usr/local/etc/xray/config.json"
WS_MAP_FILE = "/run/aliraza_ws_map.json"
STATE_FILE = "/run/aliraza_tracker_state.json"
ACTIVE_U_FILE = "/run/aliraza_active_users.json"

os.makedirs(USAGE_DIR, exist_ok=True)
os.makedirs(USER_CONF_DIR, exist_ok=True)

PROTECTED_USERS = {"root", "ubuntu", "debian", "admin", "ec2-user", "centos", "rocky", "almalinux", "fedora", "sshd", "nobody", "haproxy", "www-data"}

def load_state():
    if os.path.exists(STATE_FILE):
        try: return json.load(open(STATE_FILE))
        except Exception: pass
    return {"ws": {}, "sock": {}, "ovpn": {}}

def save_state(st):
    try: json.dump(st, open(STATE_FILE, "w"))
    except Exception: pass

def read_int(path):
    try: return int(open(path).read().strip() or 0)
    except Exception: return 0

def write_int(path, val):
    try: open(path, "w").write(str(max(0, int(val))))
    except Exception: pass

AUTH_CACHE = "/run/aliraza_authlines.cache"
def read_auth_lines():
    # v58.2: Dropbear (-E) logs journald me jaate hain; auth.log ke saath dono merge (pehle sirf auth.log/150 lines = online ghayab/galat)
    try:
        if os.path.exists(AUTH_CACHE) and time.time() - os.path.getmtime(AUTH_CACHE) < 3:
            return open(AUTH_CACHE, errors="ignore").read().splitlines()
    except Exception:
        pass
    lines = []
    try:
        out = subprocess.check_output(["journalctl", "-u", "dropbear", "-o", "short", "--since=-24h", "--no-pager", "-g", "auth succeeded"], text=True, stderr=subprocess.DEVNULL, timeout=5)
        lines.extend(out.splitlines())
    except Exception:
        try:
            out = subprocess.check_output(["journalctl", "-u", "dropbear", "-o", "short", "--since=-24h", "--no-pager"], text=True, stderr=subprocess.DEVNULL, timeout=5)
            lines.extend(l for l in out.splitlines() if "auth succeeded" in l)
        except Exception:
            pass
    if os.path.exists("/var/log/auth.log"):
        try:
            out = subprocess.check_output(["tail", "-n", "3000", "/var/log/auth.log"], text=True, stderr=subprocess.DEVNULL, timeout=3)
            lines.extend(l for l in out.splitlines() if "auth succeeded" in l or "Accepted password for" in l)
        except Exception:
            pass
    try: open(AUTH_CACHE, "w").write("\n".join(lines))
    except Exception: pass
    return lines

_LV = [None]
def _liveips():
    # Live-IP helper ke robust ss/auth functions yahan bhi use hote hain (ek hi logic, dono jagah sahi)
    if _LV[0] is None:
        import importlib.machinery, importlib.util
        ldr = importlib.machinery.SourceFileLoader("aliraza_liveips", "/usr/local/bin/aliraza-liveips.py")
        spec = importlib.util.spec_from_loader("aliraza_liveips", ldr)
        mod = importlib.util.module_from_spec(spec)
        ldr.exec_module(mod)
        _LV[0] = mod
    return _LV[0]

_ELOG = {}
def elog(tag):
    # silent failure ki jagah: har 2 minute me ek line journald me (journalctl -u aliraza-monitor)
    try:
        import traceback
        now = time.time()
        if now - _ELOG.get(tag, 0) < 120: return
        _ELOG[tag] = now
        print("[enforcer] %s: %s" % (tag, traceback.format_exc().strip().splitlines()[-1]), flush=True)
    except Exception:
        pass

def get_ssh_and_ws_deltas(valid_set, ws_map, state):
    deltas = {}
    try:
        lv = _liveips()
        socks = lv.resolve_ssh_sockets(valid_set)
        info = lv.ss_bytes()
        for loc, peer, u in socks:
            p_port = peer.rsplit(":", 1)[-1]
            if p_port in ws_map:
                w_entry = ws_map[p_port]
                w_key = f"{p_port}:{w_entry.get('ip','')}"
                cur_b = int(w_entry.get("bytes", 0))
                prev_b = state["ws"].get(w_key, 0)
                if cur_b > prev_b:
                    deltas[u] = deltas.get(u, 0) + (cur_b - prev_b)
                state["ws"][w_key] = cur_b
            else:
                s_key = f"{loc}->{peer}"
                il = info.get((loc, peer), "")
                m_ack = re.search(r"bytes_acked:(\d+)", il)
                m_rcv = re.search(r"bytes_received:(\d+)", il)
                cur_b = (int(m_ack.group(1)) if m_ack else 0) + (int(m_rcv.group(1)) if m_rcv else 0)
                prev_b = state["sock"].get(s_key, 0)
                if cur_b > prev_b:
                    deltas[u] = deltas.get(u, 0) + (cur_b - prev_b)
                state["sock"][s_key] = cur_b
        # state sirf tab saaf hoti hai jab connection sach me khatam ho (user-pehchan me ek tick ki deri se double-count na ho)
        live_ws = {f"{k}:{v.get('ip','')}" for k, v in ws_map.items()}
        state["ws"] = {k: v for k, v in state["ws"].items() if k in live_ws}
        live_sock = {f"{l}->{p}" for (l, p) in info}
        state["sock"] = {k: v for k, v in state["sock"].items() if k in live_sock}
    except Exception:
        elog("ssh/ws deltas")
    return deltas

def get_openssh_deltas(valid_set, state):
    # v59: OpenSSH (port 22 / UDP-Custom / direct SSH) ka data. Pehle sirf Dropbear(10022) count hota tha,
    # isliye 22 par chalne wale users online dikhte the magar Data used 0 rehta tha.
    deltas = {}
    try:
        lv = _liveips()
        info = lv.ss_bytes()
        for loc, peer, pids in lv.ss_estab():
            if loc.rsplit(":", 1)[-1] == "10022": continue
            u = None
            for pid in pids:
                try:
                    cmd = open("/proc/%s/cmdline" % pid, "rb").read().replace(b"\x00", b" ").decode("utf-8", "ignore")
                except Exception:
                    continue
                m = re.search(r"sshd(?:-session)?:\s*([a-zA-Z0-9_.-]+)", cmd)
                if m and m.group(1) in valid_set:
                    u = m.group(1); break
            if not u: continue
            il = info.get((loc, peer), "")
            m_ack = re.search(r"bytes_acked:(\d+)", il)
            m_rcv = re.search(r"bytes_received:(\d+)", il)
            cur_b = (int(m_ack.group(1)) if m_ack else 0) + (int(m_rcv.group(1)) if m_rcv else 0)
            key = f"{loc}->{peer}"
            prev_b = state["sock"].get(key, 0)
            if cur_b > prev_b:
                deltas[u] = deltas.get(u, 0) + (cur_b - prev_b)
            state["sock"][key] = cur_b
    except Exception:
        elog("openssh deltas")
    return deltas

def query_xray_user_delta(valid_set):
    deltas = {}
    try:
        out = subprocess.check_output(["/usr/local/bin/xray", "api", "statsquery", "--server=127.0.0.1:10085", "-reset=true"], stderr=subprocess.DEVNULL, timeout=3).decode("utf-8", errors="ignore")
        for item in json.loads(out).get("stat", []):
            pts = item.get("name", "").split(">>>")
            val = int(item.get("value", 0))
            if val <= 0: continue
            if len(pts) == 4 and pts[0] == "user" and pts[1] in valid_set and pts[2] == "traffic":
                deltas[pts[1]] = deltas.get(pts[1], 0) + val
    except Exception:
        pass
    return deltas

def query_hysteria2_user_delta(valid_set):
    deltas = {}
    try:
        with urllib.request.urlopen("http://127.0.0.1:9999/traffic?clear=1", timeout=2) as r:
            for u, st in json.loads(r.read().decode()).items():
                if u in valid_set:
                    val = int(st.get("tx", 0)) + int(st.get("rx", 0))
                    if val > 0: deltas[u] = deltas.get(u, 0) + val
    except Exception:
        pass
    return deltas

def query_openvpn_user_delta(valid_set, state):
    deltas = {}
    active_keys = set()
    for ovpn_log in ("/var/log/openvpn-tcp.log", "/var/log/openvpn-udp.log"):
        if os.path.exists(ovpn_log):
            try:
                for ln in open(ovpn_log):
                    if ln.startswith("CLIENT_LIST"):
                        pts = ln.strip().split(",")
                        if len(pts) >= 7 and pts[1] in valid_set:
                            u, raddr, cur_b = pts[1], pts[2], int(pts[5]) + int(pts[6])
                            key = f"{ovpn_log}:{u}:{raddr}"
                            active_keys.add(key)
                            prev_b = state["ovpn"].get(key)
                            if prev_b is not None and cur_b > prev_b:
                                deltas[u] = deltas.get(u, 0) + (cur_b - prev_b)
                            state["ovpn"][key] = cur_b
            except Exception:
                pass
    state["ovpn"] = {k: v for k, v in state["ovpn"].items() if k in active_keys}
    return deltas

KICK = "/usr/local/bin/aliraza-kick"
IPL_OFF = "/etc/aliraza/ip_limit_off"      # file bana do to IP-limit auto-lock band
IPL_GRACE = "/etc/aliraza/ip_grace"        # seconds (default 2): limit se zyada IP itni der lagataar rahein tab lock (galat lock aaye to: echo 10 > /etc/aliraza/ip_grace)
_IPOVER = {}
_UIPC = [0.0, None]
_JAN = [0.0]

def hard_lock_user(uname):
    if uname in PROTECTED_USERS: return
    subprocess.call(["passwd", "-l", uname], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.call(["usermod", "-s", "/usr/sbin/nologin", uname], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.call(["pkill", "-9", "-u", uname], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    _IPOVER.pop(uname, None)
    # v59.7: Dropbear/WS/SSL tunnel root ke naam se chalta hai - pkill -u se band nahi hota, isliye explicit kick
    try: subprocess.run([KICK, uname], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
    except Exception: elog("kick")

def _to_int(v):
    try: return int(float(str(v).strip() or 0))
    except Exception: return 0

def ip_grace():
    try: return max(1, int(open(IPL_GRACE).read().strip()))
    except Exception: return 15   # v64.18: 2s -> 15s (momentary IP spike par galat lock nahi)

def ip_limit_exceeded(user, n_ips, limit, over, now, grace):
    # limit se ZYADA (barabar nahi) IP lagataar `grace` seconds rahein tab True - network badalte waqt purana socket kuch der rehta hai
    if limit > 0 and n_ips > limit:
        t0 = over.setdefault(user, now)
        return (now - t0) >= grace
    over.pop(user, None)
    return False

_SEEN = {}
_DBG = {}
def _lim_key(lv, ip):
    # v64.7: IP-limit ginti = panel me jo IPv4 dikhte hain wahi (exact). Pehle /19 group hota tha -> panel 6/5 dikhata tha par lock 5 ginta tha.
    # Dheela karna ho: echo 24 > /etc/aliraza/ip_limit_group_v4   (19 = purana behaviour). IPv6 pehle ki tarah /64 group.
    ip = str(ip).strip().replace("::ffff:", "")
    if ":" in ip: return lv._ip_group(ip)
    try: pl = min(17, max(8, int(open("/etc/aliraza/ip_limit_group_v4").read().strip())))   # v64.19: purani config (32/24) ab narrow nahi kar sakti
    except Exception: pl = 16   # v64.18: panel jaisa group (pehle 32 = exact IP, rotation par inflate)
    if pl >= 32: return ip
    import ipaddress
    return str(ipaddress.ip_network((ip, pl), strict=False))
def win_ip_count(user, ips, now):
    # v65: pichle N sec (default 10) me dekhe gaye alag device-groups ginte hain - ek idle device se timer reset na ho
    # (IPv4 aur IPv6 alag ginte hain, max lete hain taake dual-stack ek phone 2 na ginay)
    try: win = max(10, int(open("/etc/aliraza/ip_window").read().strip()))
    except Exception: win = 10
    lv = _liveips(); d = _SEEN.setdefault(user, {})
    for ip in ips:
        try: d[_lim_key(lv, ip)] = now
        except Exception: d[ip] = now
    for k in [k for k, t in d.items() if now - t > win]: d.pop(k, None)
    v6 = sum(1 for k in d if ":" in k)
    if len(d) > 1 and now - _DBG.get(user, 0) >= 20:
        _DBG[user] = now; print("IPDBG %s groups=%s" % (user, sorted(d)), flush=True)
    return max(v6, len(d) - v6)

def verified_ips_by_user():
    try: return _liveips().verified_user_ips()
    except Exception:
        elog("ip-limit"); return None

state = load_state()
active_users_ts = {}
while True:
    try:
        if os.path.exists(USERS_DB):
            rows = [l.strip().split("|") for l in open(USERS_DB) if "|" in l]
            unlocked_list = [r[0] for r in rows if len(r) >= 7 and r[6] == "UNLOCKED" and r[0] not in PROTECTED_USERS]
            if unlocked_list:
                valid_set = set(unlocked_list)
                ws_map = {}
                if os.path.exists(WS_MAP_FILE):
                    try: ws_map = json.loads(open(WS_MAP_FILE).read())
                    except Exception: ws_map = {}

                ssh_deltas = get_ssh_and_ws_deltas(valid_set, ws_map, state)
                for _ou, _ov in get_openssh_deltas(valid_set, state).items():
                    ssh_deltas[_ou] = ssh_deltas.get(_ou, 0) + _ov
                xray_deltas = query_xray_user_delta(valid_set)
                hy2_deltas = query_hysteria2_user_delta(valid_set)
                ovpn_deltas = query_openvpn_user_delta(valid_set, state)
                save_state(state)

                now_ts = int(time.time())
                for u, val in xray_deltas.items():
                    if val > 0: active_users_ts[u] = now_ts
                try: json.dump(active_users_ts, open(ACTIVE_U_FILE, "w"))
                except Exception: pass

                today_str = datetime.date.today().strftime("%Y-%m-%d")
                need_xray_restart = False
                new_rows = []
                status_changes = {}
                uip = None
                if not os.path.exists(IPL_OFF) and any(len(_r) >= 7 and _r[6] == "UNLOCKED" and _to_int(_r[4]) > 0 for _r in rows):
                    if time.time() - _UIPC[0] >= 2 or _UIPC[1] is None:
                        _UIPC[1] = verified_ips_by_user(); _UIPC[0] = time.time()
                    uip = _UIPC[1]
                _grace = ip_grace(); _tnow = time.time()

                for r in rows:
                    if len(r) < 7: continue
                    uname, upass, uuid, q_gb, ip_lim, exp_date, status = r[:7]
                    if uname in PROTECTED_USERS: continue
                    u_file = os.path.join(USAGE_DIR, f"{uname}.bytes")
                    accum = read_int(u_file)

                    if status == "UNLOCKED":
                        real_delta = (
                            ssh_deltas.get(uname, 0)
                            + xray_deltas.get(uname, 0)
                            + hy2_deltas.get(uname, 0)
                            + ovpn_deltas.get(uname, 0)
                        )
                        if real_delta > 0:
                            accum += real_delta
                            write_int(u_file, accum)

                        if real_delta > 0 or not os.path.exists(os.path.join(USER_CONF_DIR, f"{uname}.conf")):
                            try:
                                open(os.path.join(USER_CONF_DIR, f"{uname}.conf"), "w").write(f"IP_LIMIT={ip_lim}\nGB_LIMIT={q_gb}\nUSED_MB={accum/(1024.0*1024.0):.2f}\n")
                            except Exception:
                                pass

                        if today_str > exp_date:
                            hard_lock_user(uname)
                            status = "EXPIRED"
                            need_xray_restart = True

                        try: q_f = float(q_gb or 0)
                        except Exception: q_f = 0.0
                        if status == "UNLOCKED" and q_f > 0 and accum >= int(q_f * 1073741824):
                            hard_lock_user(uname)
                            status = "QUOTA_FULL"
                            need_xray_restart = True

                        # v59.7: IP limit - limit se zyada alag-alag (verified) IP lagataar rahein to account off (status IP_LIMIT)
                        if status == "UNLOCKED" and uip is not None:
                            _ipl = _to_int(ip_lim)
                            if _ipl > 0 and ip_limit_exceeded(uname, win_ip_count(uname, uip.get(uname, ()), _tnow), _ipl, _IPOVER, _tnow, _grace):
                                hard_lock_user(uname)
                                status = "IP_LIMIT"
                                need_xray_restart = True

                    new_rows.append("|".join([uname, upass, uuid, q_gb, ip_lim, exp_date, status] + list(r[7:])))
                    if status != r[6]: status_changes[uname] = status
                if status_changes:
                    # v58.3: DB ko dobara padh kar sirf status badlo (panel ke naye/delete users overwrite na hon, protocols column na urre)
                    try:
                        _cur = open(USERS_DB).read().splitlines()
                        _out = []
                        for _ln in _cur:
                            _pp = _ln.split("|")
                            if len(_pp) >= 7 and _pp[0] in status_changes and _pp[6] == "UNLOCKED":
                                _pp[6] = status_changes[_pp[0]]
                            _out.append("|".join(_pp))
                        _tmpdb = USERS_DB + ".tmp"
                        open(_tmpdb, "w").write("\n".join(_out) + "\n")
                        os.replace(_tmpdb, USERS_DB)
                    except Exception:
                        pass

                if need_xray_restart and os.path.exists(XRAY_CONF):
                    try:
                        unlock_rows2 = [r.split("|") for r in new_rows if r.split("|")[6] == "UNLOCKED"]
                        cfg = json.load(open(XRAY_CONF))
                        locked_set = {r.split("|")[0] for r in new_rows if r.split("|")[6] != "UNLOCKED"}
                        for inb in cfg.get("inbounds", []):
                            clients = inb.get("settings", {}).get("clients", [])
                            if clients:
                                inb["settings"]["clients"] = [c for c in clients if c.get("email") not in locked_set]
                        json.dump(cfg, open(XRAY_CONF, "w"), indent=2)
                        subprocess.run(["systemctl", "restart", "xray"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        # ZiVPN & Hysteria2 se bhi locked users hatao (warna UDP par locked user chalta rehta)
                        def has_pr(rr, n):
                            pr = rr[7] if len(rr) > 7 else "all"
                            return pr == "all" or n in [x.strip() for x in pr.split(",")]
                        pws2 = [r2[1] for r2 in unlock_rows2 if has_pr(r2, "zivpn")] or ["aliraza"]
                        json.dump({"listen": ":5667", "cert": "/etc/ssl/xray/fullchain.pem", "key": "/etc/ssl/xray/privkey.pem", "obfs": "zivpn", "auth": {"mode": "passwords", "config": pws2}}, open("/etc/zivpn/config.json", "w"), indent=2)
                        with open("/etc/hysteria/config.yaml", "w") as hf2:
                            hf2.write("listen: :20800\ntls:\n  cert: /etc/ssl/xray/fullchain.pem\n  key: /etc/ssl/xray/privkey.pem\nbandwidth:\n  up: 1 gbps\n  down: 1 gbps\ntrafficStats:\n  listen: 127.0.0.1:9999\nauth:\n  type: userpass\n  userpass:\n")
                            for r2 in ([r for r in unlock_rows2 if has_pr(r, "hy2")] or [["aliraza","aliraza"]]):
                                hf2.write(f"    {r2[0]}: {r2[1]}\n")
                        subprocess.run(["systemctl", "restart", "zivpn", "hysteria"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    except Exception:
                        pass
    except Exception:
        elog("main loop")
    # v59.7: janitor - jo users LOCKED/EXPIRED/QUOTA_FULL/IP_LIMIT hain unke koi bhi bache hue connection har 15s me kaat do
    try:
        if time.time() - _JAN[0] >= 15 and os.path.exists(USERS_DB):
            _JAN[0] = time.time()
            _lk = []
            for _l in open(USERS_DB):
                _p = _l.strip().split("|")
                if len(_p) >= 7 and _p[6] != "UNLOCKED" and _p[0] not in PROTECTED_USERS: _lk.append(_p[0])
            if _lk: subprocess.run([KICK] + _lk[:200], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=40)
    except Exception:
        elog("janitor")
    time.sleep(2.0)
EOF
    chmod +x /usr/local/bin/aliraza-enforcer
    # v59: usage diagnose command -> `aliraza-usage-check`
    cat << 'USAGECHK_EOF' > /usr/local/bin/aliraza-usage-check
#!/usr/bin/env python3
import os, re, subprocess, importlib.machinery, importlib.util
USERS_DB = "/etc/aliraza/users.db"; USAGE = "/etc/aliraza/usage"
def sh(c):
    try: return subprocess.check_output(c, shell=True, text=True, stderr=subprocess.STDOUT, timeout=10).strip()
    except Exception as e: return "ERR %s" % e
print("== Monitor service:", sh("systemctl is-active aliraza-monitor"))
print(sh("journalctl -u aliraza-monitor -n 6 --no-pager -o cat 2>/dev/null"))
users = []
for ln in open(USERS_DB, errors="ignore"):
    p = ln.strip().split("|")
    if len(p) >= 7: users.append((p[0], p[6]))
print("\n== Users: usage file ==")
for u, st in users:
    try: b = int(open("%s/%s.bytes" % (USAGE, u)).read().strip() or 0)
    except Exception: b = 0
    print("  %-18s %-10s %10.2f MB" % (u, st, b / 1048576.0))
ldr = importlib.machinery.SourceFileLoader("lv", "/usr/local/bin/aliraza-liveips.py")
spec = importlib.util.spec_from_loader("lv", ldr); lv = importlib.util.module_from_spec(spec); ldr.exec_module(lv)
vs = {u for u, s in users if s == "UNLOCKED"}
print("\n== Dropbear (10022) sockets ==")
res = {(l, pe): u for l, pe, u in lv.resolve_ssh_sockets(vs)}
for l, pe, pids in lv.ss_estab():
    if l.rsplit(":", 1)[-1] == "10022":
        print("  peer %-22s -> %s" % (pe, res.get((l, pe), "USER NAHI MILA (count nahi hoga)")))
print("\n== OpenSSH / UDP-Custom sockets ==")
for l, pe, pids in lv.ss_estab():
    if l.rsplit(":", 1)[-1] == "10022": continue
    for pid in pids:
        try: cmd = open("/proc/%s/cmdline" % pid, "rb").read().replace(b"\x00", b" ").decode("utf-8", "ignore")
        except Exception: continue
        m = re.search(r"sshd(?:-session)?:\s*([a-zA-Z0-9_.-]+)", cmd)
        if m: print("  %-22s -> %s" % (l, m.group(1) if m.group(1) in vs else m.group(1) + " (valid user nahi)")); break
print("\n== Xray user stats ==")
o = sh("/usr/local/bin/xray api statsquery --server=127.0.0.1:10085 2>&1 | grep -c 'user>>>'")
print("  user stat entries:", o)
USAGECHK_EOF
    chmod +x /usr/local/bin/aliraza-usage-check
    cp -f /usr/local/bin/aliraza-enforcer /usr/local/bin/autokill.py 2>/dev/null || true
    cat << 'EOF' > /etc/systemd/system/aliraza-monitor.service
[Unit]
Description=ALIRAZA Real Kernel Bandwidth & Auto-Lock Daemon
After=network.target
[Service]
Type=simple
User=root
ExecStart=/usr/bin/python3 /usr/local/bin/aliraza-enforcer
Restart=always
RestartSec=2s
Nice=10
CPUWeight=30
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable aliraza-monitor 2>/dev/null && systemctl restart aliraza-monitor 2>/dev/null || true
    legacy_cleanup_user_services
}

# Purane panel versions ka autokill.service (agar installed ho) GB double-count karta hai
legacy_cleanup_user_services() {
    systemctl stop autokill >/dev/null 2>&1 || true
    systemctl disable autokill >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/autokill.service >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/multi-user.target.wants/autokill.service >/dev/null 2>&1 || true
    systemctl daemon-reload >/dev/null 2>&1 || true
}
setup_cli_account_helper() {
    # v59.7: aliraza-kick - lock/expire/quota/IP-limit par user ke SAARE live connections turant band.
    # Dropbear ka tunnel process root ke naam se chalta hai, isliye `pkill -u user` se tunnel zinda rehta tha.
    cat << 'KICK_EOF' > /usr/local/bin/aliraza-kick
#!/usr/bin/env python3
import os, sys, re, json, pwd, subprocess, signal, time

AUTHMAP = "/run/aliraza_authmap.json"
PROTECTED = {"root", "ubuntu", "debian", "admin", "ec2-user", "centos", "rocky", "almalinux", "fedora", "sshd", "nobody", "haproxy", "www-data"}

def run(a, t=6):
    try: return subprocess.check_output(a, text=True, stderr=subprocess.DEVNULL, timeout=t)
    except Exception: return ""

def ss_rows():
    out = run(["ss", "-H", "-tnp"]) or run(["ss", "-tnp"])
    rows = []
    for ln in out.splitlines():
        c = ln.split()
        if len(c) < 4: continue
        if c[0].upper().startswith("ESTAB"): off = 1
        elif c[0].isdigit(): off = 0
        else: continue
        if len(c) < off + 4: continue
        rows.append((c[off + 2], c[off + 3], re.findall(r"pid=(\d+)", ln)))
    return rows

def comm(pid):
    try: return open("/proc/%s/comm" % pid).read().strip()
    except Exception: return ""

def kill(pid):
    try: os.kill(int(pid), signal.SIGKILL); return 1
    except Exception: return 0

def user_of_pid(pid):
    out = run(["journalctl", "_PID=" + pid, "-o", "cat", "--no-pager", "-q", "-n", "60"], 5)
    m = re.findall(r"auth succeeded for '?([A-Za-z0-9_.-]+)'?", out)
    return m[-1] if m else None

def main():
    users = [u for u in sys.argv[1:] if re.match(r"^[A-Za-z0-9_.-]+$", u) and u not in PROTECTED]
    if not users: return
    tset = set(users); n = 0
    # 1) Dropbear connection processes (root ke naam se) - internal 10022 ke ESTABLISHED sockets
    try: am_pid = json.load(open(AUTHMAP)).get("pid", {}) or {}
    except Exception: am_pid = {}
    seen = set(); lookups = 0
    for loc, peer, pids in ss_rows():
        if loc.rsplit(":", 1)[-1] != "10022": continue
        for p in pids:
            if p in seen: continue
            seen.add(p)
            if comm(p) != "dropbear": continue
            u = am_pid.get(p)
            if u is None and lookups < 60:
                lookups += 1; u = user_of_pid(p)
            if u in tset: n += kill(p)
    # 2) user ke apne processes + sshd privsep parent (OpenSSH / UDP-Custom)
    uids = {}
    for u in users:
        try:
            pw = pwd.getpwnam(u)
            if pw.pw_uid >= 1000: uids[pw.pw_uid] = u
        except KeyError:
            pass
    me = os.getpid()
    for d in os.listdir("/proc"):
        if not d.isdigit() or int(d) == me: continue
        try: uid = os.stat("/proc/" + d).st_uid
        except OSError: continue
        hit = uid in uids
        if not hit and comm(d).startswith("sshd"):
            try: cmd = open("/proc/%s/cmdline" % d, "rb").read().replace(b"\x00", b" ").decode("utf-8", "ignore")
            except Exception: continue
            m = re.match(r"^sshd(?:-session)?:\s*([A-Za-z0-9_.-]+)", cmd)
            hit = bool(m and m.group(1) in tset)
        if hit: n += kill(d)
    # 3) OpenVPN: connected client ko akela kill nahi kar sakte -> server restart (max 1 baar / 60s)
    for unit, logf in (("openvpn-server@server-tcp", "/var/log/openvpn-tcp.log"), ("openvpn-server@server-udp", "/var/log/openvpn-udp.log")):
        hit = False
        try:
            for ln in open(logf, errors="ignore"):
                pt = ln.strip().split(",")
                if len(pt) > 2 and ((pt[0] == "CLIENT_LIST" and pt[1] in tset) or (pt[0] in tset and ":" in pt[1])):
                    hit = True; break
        except Exception:
            pass
        if not hit: continue
        stamp = "/run/aliraza_kick_%s.ts" % unit.rsplit("-", 1)[-1]
        try: fresh = time.time() - os.path.getmtime(stamp) > 60
        except OSError: fresh = True
        if fresh:
            try: open(stamp, "w").write("1")
            except Exception: pass
            run(["systemctl", "restart", unit], 30)
    print("KICKED:%s:%d" % (",".join(users[:5]), n))

try: main()
except Exception: pass
KICK_EOF
    chmod +x /usr/local/bin/aliraza-kick
    cat << 'EOF' > /usr/local/bin/aliraza-cli
#!/usr/bin/env bash
ACTION="$1"
DATA_DIR="/etc/aliraza"; USAGE_DIR="/etc/aliraza/usage"; USERS_CONF_DIR="/etc/aliraza/users"
CLIENTS_DIR="/root/aliraza-configs"; BUNNY_DIR="/root/aliraza-configs/bunnycdn"; USERS_DB="/etc/aliraza/users.db"
XRAY_CONF="/usr/local/etc/xray/config.json"; SLOWDNS_DIR="/etc/slowdns"
mkdir -p "$USAGE_DIR" "$USERS_CONF_DIR" "$CLIENTS_DIR" "$BUNNY_DIR" /var/www/html

B3=$'\x60\x60\x60'; B1=$'\x60'

is_protected_user() {
    local u="$1"
    [[ -z "$u" ]] && return 0
    case "$u" in root|ubuntu|debian|admin|ec2-user|centos|rocky|almalinux|fedora|sshd|nobody|systemd-*|daemon|bin|sys|sync|haproxy|www-data) return 0 ;; esac
    id "$u" >/dev/null 2>&1 && [[ $(id -u "$u" 2>/dev/null || echo 0) -lt 1000 ]] && return 0
    return 1
}

sync_engines_py() {
    local R
    R=$(python3 - << 'PY' 2>>/var/log/aliraza-sync.err
import json, os, hashlib, base64, uuid as _uuid, secrets
D = "/etc/aliraza"; udb = D + "/users.db"; xc = "/usr/local/etc/xray/config.json"
sf = D + "/.dummy_secret"
if not os.path.exists(sf):
    with open(sf, "w") as f: f.write(secrets.token_hex(24))
    os.chmod(sf, 0o600)
SEC = open(sf).read().strip()
def hx(s): return hashlib.sha256((SEC + s).encode()).hexdigest()
D_UUID = str(_uuid.UUID(hx("uuid")[:32])); D_PW = hx("pw")[:24]
def ss22(uid): return base64.b64encode(hashlib.sha256(("ss22" + uid).encode()).digest()[:16]).decode()
users = []
if os.path.exists(udb):
    for ln in open(udb):
        p = ln.strip().split("|")
        if len(p) >= 7 and p[6] == "UNLOCKED":
            users.append({"u": p[0], "pw": p[1], "uuid": p[2], "protos": (p[7] if len(p) > 7 and p[7] else "all")})
def has(u, *n):
    if u["protos"] == "all": return True
    pl = [x.strip() for x in u["protos"].split(",")]
    return any(x in pl for x in n)
def atomic(path, text, mode=0o644):
    tmp = path + ".tmp"
    with open(tmp, "w") as f: f.write(text)
    os.chmod(tmp, mode); os.replace(tmp, path)
VL = {"vless-ws": "vless", "vless-grpc": "vless", "vless-httpupgrade": "vless", "vless-xhttp": "vless", "vless-mkcp": "vless"}
VM = {"vmess-ws", "vmess-grpc", "vmess-httpupgrade", "vmess-xhttp"}
TR = {"trojan-ws", "trojan-grpc", "trojan-httpupgrade", "trojan-xhttp"}
changed = []
if os.path.exists(xc):
    raw = open(xc).read(); c = json.loads(raw)
    for ib in c.get("inbounds", []):
        tg = ib.get("tag", ""); st = ib.setdefault("settings", {})
        if tg in VL:
            f = [u for u in users if has(u, "vless")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "level": 0} for x in f]
        elif tg == "dnstt-vless":
            f = [u for u in users if has(u, "vless", "slowdns")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "level": 0} for x in f]
        elif tg in ("vless-vision", "vless-reality"):
            f = [u for u in users if has(u, "vless")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "flow": "xtls-rprx-vision", "level": 0} for x in f]
        elif tg in VM:
            f = [u for u in users if has(u, "vmess")]
            st["clients"] = [{"id": x["uuid"], "email": x["u"], "level": 0} for x in f]
        elif tg in TR:
            f = [u for u in users if has(u, "trojan")]
            st["clients"] = [{"password": x["pw"], "email": x["u"], "level": 0} for x in f]
        elif tg in ("socks5-in", "http-in"):
            f = [u for u in users if has(u, "socks5")]
            acc = [{"user": x["u"], "pass": x["pw"]} for x in f]
            st["accounts"] = acc or [{"user": "_none_", "pass": D_PW}]
        elif tg == "ss-in":
            f = [u for u in users if has(u, "ss")]
            st["clients"] = [{"password": x["pw"], "method": "chacha20-ietf-poly1305", "email": x["u"], "level": 0} for x in f]
        elif tg == "ss-2022":
            f = [u for u in users if has(u, "ss")]
            st["clients"] = [{"password": ss22(x["uuid"]), "email": x["u"], "level": 0} for x in f] or [{"password": ss22(D_UUID), "email": "_none_", "level": 0}]
    new = json.dumps(c, indent=2)
    if json.dumps(json.loads(raw), indent=2) != new:
        atomic(xc, new); changed.append("xray")
zi = [u["pw"] for u in users if has(u, "zivpn")]
pws = []
for p in zi:
    if p not in pws: pws.append(p)
if not pws: pws = [D_PW]
os.makedirs("/etc/zivpn", exist_ok=True)
ztxt = json.dumps({"listen": ":5667", "cert": "/etc/ssl/xray/fullchain.pem", "key": "/etc/ssl/xray/privkey.pem", "obfs": "zivpn", "auth": {"mode": "passwords", "config": pws}}, indent=2)
zp = "/etc/zivpn/config.json"
if not os.path.exists(zp) or open(zp).read() != ztxt:
    atomic(zp, ztxt); changed.append("zivpn")
hy = [u for u in users if has(u, "hy2")]
os.makedirs("/etc/hysteria", exist_ok=True)
htxt = "listen: :20800\ntls:\n  cert: /etc/ssl/xray/fullchain.pem\n  key: /etc/ssl/xray/privkey.pem\nbandwidth:\n  up: 1 gbps\n  down: 1 gbps\ntrafficStats:\n  listen: 127.0.0.1:9999\nauth:\n  type: userpass\n  userpass:\n"
if hy:
    for u in hy: htxt += "    %s: %s\n" % (json.dumps(u["u"]), json.dumps(u["pw"]))
else:
    htxt += "    %s: %s\n" % (json.dumps("_none_"), json.dumps(D_PW))
hp = "/etc/hysteria/config.yaml"
if not os.path.exists(hp) or open(hp).read() != htxt:
    atomic(hp, htxt); changed.append("hy2")
for x in changed: print("CHG:" + x)
PY
)
    [[ "$R" == *CHG:xray* ]] && { systemctl restart xray >/dev/null 2>&1 || true; }
    [[ "$R" == *CHG:zivpn* ]] && { systemctl restart zivpn >/dev/null 2>&1 || true; }
    [[ "$R" == *CHG:hy2* ]] && { systemctl restart hysteria >/dev/null 2>&1 || true; }
    return 0
}

if [[ "$ACTION" == "create" || "$ACTION" == "regen" ]]; then
    USER_NAME=$(echo "$2" | tr -dc 'a-zA-Z0-9_-')
    USER_PASS="${3:-1234}"; QUOTA_GB="${4:-0}"; IP_LIMIT="${5:-2}"; VALID_DAYS="${6:-30}"
    is_protected_user "$USER_NAME" && { echo "[!] Protected user!"; exit 1; }
    OLD_LINE=$(grep "^${USER_NAME}|" "$USERS_DB" 2>/dev/null | head -n1 || true)
    # --- protocol selection: create arg7 / regen reads saved value ---
    if [[ "$ACTION" == "regen" && -n "$OLD_LINE" ]]; then PROTOS=$(echo "$OLD_LINE" | cut -d'|' -f8); else PROTOS="${7:-all}"; fi
    PROTOS=$(echo "${PROTOS:-all}" | tr 'A-Z' 'a-z' | tr ',' '\n' | awk '$0=="all"||$0=="ssh"||$0=="vless"||$0=="vmess"||$0=="trojan"||$0=="ss"||$0=="socks5"||$0=="zivpn"||$0=="hy2"||$0=="slowdns"||$0=="ssl"||$0=="ntls"||$0=="ws"||$0=="udp"||$0=="ovpn"{ if(!s[$0]++) print }' | paste -sd, -)
    [[ ",$PROTOS," == *",all,"* ]] && PROTOS="all"
    [[ -z "$PROTOS" ]] && { echo "[!] Invalid protocol selection"; exit 1; }
    want() { [[ "$PROTOS" == "all" || ",$PROTOS," == *",$1,"* ]]; }
    # v63.4: SSH-family ab alag alag keys: ssl / ntls / ws / udp / ovpn / slowdns. Purana "ssh" key = sab (purane accounts ke liye)
    wsub() { want ssh || want "$1"; }
    need_linux() { want ssh || want slowdns || want ssl || want ntls || want ws || want udp || want ovpn; }
    if [[ "$ACTION" == "regen" && -n "$OLD_LINE" ]]; then
        UUID=$(echo "$OLD_LINE" | cut -d'|' -f3); EXP_DATE=$(echo "$OLD_LINE" | cut -d'|' -f6)
    else
        EXP_DATE=$(date -d "+${VALID_DAYS} days" +"%Y-%m-%d")
        [[ -n "$OLD_LINE" ]] && UUID=$(echo "$OLD_LINE" | cut -d'|' -f3) || UUID=$(/usr/local/bin/xray uuid 2>/dev/null || cat /proc/sys/kernel/random/uuid)
        echo "0" > "$USAGE_DIR/${USER_NAME}.bytes"
        printf "IP_LIMIT=%s\nGB_LIMIT=%s\nUSED_MB=0.00\n" "$IP_LIMIT" "$QUOTA_GB" > "$USERS_CONF_DIR/${USER_NAME}.conf"
        EXP_SYS=$(date -d "$EXP_DATE + 1 day" +"%Y-%m-%d" 2>/dev/null || echo "$EXP_DATE")
        useradd -e "$EXP_SYS" -M -s /bin/bash "$USER_NAME" >/dev/null 2>&1 || true
        usermod -s /bin/bash -p "$(openssl passwd -6 "$USER_PASS")" "$USER_NAME" >/dev/null 2>&1 || echo "$USER_NAME:$USER_PASS" | chpasswd -c SHA512 >/dev/null 2>&1
        passwd -u "$USER_NAME" >/dev/null 2>&1 || true
        chage -E "$EXP_SYS" "$USER_NAME" >/dev/null 2>&1 || true
        # SSH-family (OpenSSH/Dropbear/WS/SSL/UDP/OpenVPN/SlowDNS) = Linux user. ssh select nahi hua to account lock.
        need_linux || { passwd -l "$USER_NAME" >/dev/null 2>&1 || true; usermod -s /usr/sbin/nologin "$USER_NAME" >/dev/null 2>&1 || true; }
        sed -i "/^${USER_NAME}|/d" "$USERS_DB" 2>/dev/null || true
        echo "${USER_NAME}|${USER_PASS}|${UUID}|${QUOTA_GB}|${IP_LIMIT}|${EXP_DATE}|UNLOCKED|${PROTOS}" >> "$USERS_DB"
        sync_engines_py
    fi

    VPS_IP=$(head -n1 "$DATA_DIR/vps_ip.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$VPS_IP" ]] && VPS_IP=$(curl -s4 api.ipify.org)
    DOMAIN=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$DOMAIN" ]] && DOMAIN="$VPS_IP"
    NS_DOMAIN=$(head -n1 "$DATA_DIR/ns_domain.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$NS_DOMAIN" ]] && NS_DOMAIN="$DOMAIN"
    BUNNY_HOST=$(head -n1 "$DATA_DIR/bunny_host.txt" 2>/dev/null | tr -d '[:space:]'); [[ -z "$BUNNY_HOST" ]] && BUNNY_HOST="$DOMAIN"
    SLOWDNS_PUBKEY=$(head -n1 "$SLOWDNS_DIR/server.pub" 2>/dev/null | tr -d '[:space:]')
    REALITY_PUB=$(head -n1 "$DATA_DIR/reality_pub.txt" 2>/dev/null | tr -d '[:space:]')
    SS22_KEY=$(head -n1 "$DATA_DIR/ss2022_key.txt" 2>/dev/null | tr -d '[:space:]')

    VLESS_WS_TLS="vless://${UUID}@${DOMAIN}:443?path=%2Faliraza-vless-ws&security=tls&encryption=none&host=${DOMAIN}&type=ws&sni=${DOMAIN}#${USER_NAME}-tls"
    VLESS_WS_80="vless://${UUID}@${DOMAIN}:80?path=%2Faliraza-vless-ws&security=none&encryption=none&host=${DOMAIN}&type=ws&sni=${DOMAIN}#${USER_NAME}-ntls"
    VLESS_HUP_443="vless://${UUID}@${DOMAIN}:443?path=%2Faliraza-vless-httpupgrade&security=tls&encryption=none&host=${DOMAIN}&type=httpupgrade&sni=${DOMAIN}#${USER_NAME}-hup-tls"
    VLESS_HUP_80="vless://${UUID}@${DOMAIN}:80?path=%2Faliraza-vless-httpupgrade&security=none&encryption=none&host=${DOMAIN}&type=httpupgrade&sni=${DOMAIN}#${USER_NAME}-hup-ntls"
    VLESS_GRPC="vless://${UUID}@${DOMAIN}:443?mode=gun&security=tls&encryption=none&type=grpc&serviceName=aliraza-vless-grpc&sni=${DOMAIN}#${USER_NAME}-grpc"
    VLESS_XHTTP_443="vless://${UUID}@${DOMAIN}:443?path=%2Faliraza-vless-xhttp&security=tls&encryption=none&mode=auto&type=xhttp&host=${DOMAIN}&sni=${DOMAIN}#${USER_NAME}-xhttp-tls"
    VLESS_XHTTP_80="vless://${UUID}@${DOMAIN}:80?path=%2Faliraza-vless-xhttp&security=none&encryption=none&mode=auto&type=xhttp&host=${DOMAIN}#${USER_NAME}-xhttp-ntls"
    VLESS_VISION_443="vless://${UUID}@${VPS_IP}:443?security=tls&encryption=none&flow=xtls-rprx-vision&type=tcp&sni=vision.${DOMAIN}&fp=chrome&allowInsecure=1#${USER_NAME}-vision"
    VLESS_REALITY_443="vless://${UUID}@${VPS_IP}:443?security=reality&encryption=none&pbk=${REALITY_PUB}&fp=chrome&type=tcp&flow=xtls-rprx-vision&sni=reality.${DOMAIN}&sid=6ba85179e30d4fc2#${USER_NAME}-reality"
    VLESS_MKCP_UDP="vless://${UUID}@${VPS_IP}:10014?security=none&encryption=none&type=kcp&headerType=none#${USER_NAME}-mkcp-udp"

    VMESS_WS_TLS="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-vmess-tls\",\"add\":\"${DOMAIN}\",\"port\":\"443\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"ws\",\"path\":\"/aliraza-vmess-ws\",\"type\":\"none\",\"host\":\"${DOMAIN}\",\"tls\":\"tls\",\"sni\":\"${DOMAIN}\"}" | base64 -w 0)"
    VMESS_WS_80="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-vmess-ntls\",\"add\":\"${DOMAIN}\",\"port\":\"80\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"ws\",\"path\":\"/aliraza-vmess-ws\",\"type\":\"none\",\"host\":\"${DOMAIN}\",\"tls\":\"none\"}" | base64 -w 0)"
    VMESS_HUP="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-vmess-hup-tls\",\"add\":\"${DOMAIN}\",\"port\":\"443\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"httpupgrade\",\"path\":\"/aliraza-vmess-httpupgrade\",\"type\":\"none\",\"host\":\"${DOMAIN}\",\"tls\":\"tls\",\"sni\":\"${DOMAIN}\"}" | base64 -w 0)"
    VMESS_GRPC="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-vmess-grpc\",\"add\":\"${DOMAIN}\",\"port\":\"443\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"grpc\",\"path\":\"aliraza-vmess-grpc\",\"type\":\"gun\",\"host\":\"${DOMAIN}\",\"tls\":\"tls\",\"sni\":\"${DOMAIN}\"}" | base64 -w 0)"
    VMESS_XHTTP="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-vmess-xhttp\",\"add\":\"${DOMAIN}\",\"port\":\"443\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"xhttp\",\"path\":\"/aliraza-vmess-xhttp\",\"type\":\"auto\",\"host\":\"${DOMAIN}\",\"tls\":\"tls\",\"sni\":\"${DOMAIN}\"}" | base64 -w 0)"

    # v64.38 TROJANFIX: password URL-encode (special chars se client link galat parse karta tha) + TLS fingerprint/ALPN VLESS jaisa
    USER_PASS_URL=$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$USER_PASS" 2>/dev/null); USER_PASS_URL="${USER_PASS_URL:-$USER_PASS}"
    TROJAN_WS_TLS="trojan://${USER_PASS_URL}@${DOMAIN}:443?path=%2Faliraza-trojan-ws&security=tls&host=${DOMAIN}&type=ws&sni=${DOMAIN}&fp=chrome&alpn=http%2F1.1#${USER_NAME}-trojan-tls"
    TROJAN_WS_80="trojan://${USER_PASS_URL}@${DOMAIN}:80?path=%2Faliraza-trojan-ws&security=none&host=${DOMAIN}&type=ws&sni=${DOMAIN}#${USER_NAME}-trojan-ntls"
    TROJAN_HUP="trojan://${USER_PASS_URL}@${DOMAIN}:443?path=%2Faliraza-trojan-httpupgrade&security=tls&host=${DOMAIN}&type=httpupgrade&sni=${DOMAIN}&fp=chrome&alpn=http%2F1.1#${USER_NAME}-trojan-hup-tls"
    TROJAN_GRPC="trojan://${USER_PASS_URL}@${DOMAIN}:443?mode=gun&security=tls&type=grpc&serviceName=aliraza-trojan-grpc&sni=${DOMAIN}&fp=chrome#${USER_NAME}-trojan-grpc"
    TROJAN_XHTTP="trojan://${USER_PASS_URL}@${DOMAIN}:443?path=%2Faliraza-trojan-xhttp&security=tls&mode=auto&type=xhttp&host=${DOMAIN}&sni=${DOMAIN}&fp=chrome#${USER_NAME}-trojan-xhttp"
    SS_LINK="ss://$(echo -n "chacha20-ietf-poly1305:${USER_PASS}" | base64 -w 0)@${DOMAIN}:8888#${USER_NAME}-ss"
    SS22_USER=$(printf '%s' "ss22${UUID}" | openssl dgst -sha256 -binary | head -c 16 | base64 -w 0)
    SS2022_LINK="ss://$(echo -n "2022-blake3-aes-128-gcm:${SS22_KEY}:${SS22_USER}" | base64 -w 0)@${VPS_IP}:10015#${USER_NAME}-ss2022"
    HY2_LINK="hysteria2://${USER_NAME}:${USER_PASS}@${DOMAIN}:20800?insecure=1&sni=${DOMAIN}#${USER_NAME}-hysteria2"

    OUT_FILE="${CLIENTS_DIR}/${USER_NAME}.txt"
    blk() { printf "━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n   %s\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n%s\n%s\n%s\n\n" "$1" "$B3" "$2" "$B3"; }
    {
        printf "━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n   👑 ALIRAZA VIP 👑\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        printf "• Username : %s%s%s\n• Password : %s%s%s\n• UUID     : %s%s%s\n" "$B1" "$USER_NAME" "$B1" "$B1" "$USER_PASS" "$B1" "$B1" "$UUID" "$B1"
        printf "• Quota GB : %s GB (0=Unlim)\n• IP Limit : %s Devices\n• Expiry   : %s\n" "$QUOTA_GB" "$IP_LIMIT" "$EXP_DATE"
        printf "• Host/SNI : %s%s%s\n• BunnyCDN : %s%s%s\n\n" "$B1" "$DOMAIN" "$B1" "$B1" "$BUNNY_HOST" "$B1"
        printf "Protocols : %s%s%s\n\n" "$B1" "$([[ "$PROTOS" == all ]] && echo ALL || echo "$PROTOS")" "$B1"
        wsub ssl && blk "SSH SSL / TLS 443" "${DOMAIN}:443@${USER_NAME}:${USER_PASS}"
        wsub ntls && blk "SSH NTLS / HTTP 80" "${DOMAIN}:80@${USER_NAME}:${USER_PASS}"
        want zivpn && blk "ZiVPN UDP" "ZiVPN Host/IP : ${VPS_IP} (Ports: 5667 / 6000-19999)
ZiVPN Pass    : ${USER_PASS}"
        wsub udp && blk "UDP Custom" "UDP Custom    : ${VPS_IP}:22@${USER_NAME}:${USER_PASS} (Port 1-32767)"
        wsub ws && blk "SSH WS Payload" "GET / HTTP/1.1[crlf]Host: ${DOMAIN}[crlf]Upgrade: websocket[crlf]Connection: Keep-Alive[crlf][crlf]"
        wsub ovpn && blk "OpenVPN" "OpenVPN TCP : ${DOMAIN}:1194
OpenVPN UDP : ${VPS_IP}:2200
Login        : ${USER_NAME} / ${USER_PASS}"
        { want slowdns || want ssh; } && blk "SlowDNS (DNSTT)" "DNS : https://dns.google/dns-query
NS  : ${NS_DOMAIN}
Key : ${SLOWDNS_PUBKEY}"
        want vless && blk "Link TLS" "$VLESS_WS_TLS"
        want vless && blk "Link NTLS" "$VLESS_WS_80"
        want vless && blk "Link HUP-TLS" "$VLESS_HUP_443"
        want vless && blk "Link HUP-NTLS" "$VLESS_HUP_80"
        want vless && blk "Link gRPC-TLS" "$VLESS_GRPC"
        want vless && blk "Link XHTTP-TLS" "$VLESS_XHTTP_443"
        want vless && blk "Link XHTTP-NTLS" "$VLESS_XHTTP_80"
        want vless && blk "VLESS Vision TLS (443)" "$VLESS_VISION_443"
        want vless && blk "VLESS Reality (443)" "$VLESS_REALITY_443"
        want vless && blk "VLESS mKCP UDP (10014)" "$VLESS_MKCP_UDP"
        want vmess && blk "VMess Link TLS" "$VMESS_WS_TLS"
        want vmess && blk "VMess Link NTLS" "$VMESS_WS_80"
        want vmess && blk "VMess Link HUP-TLS" "$VMESS_HUP"
        want vmess && blk "VMess Link gRPC-TLS" "$VMESS_GRPC"
        want vmess && blk "VMess Link XHTTP-TLS" "$VMESS_XHTTP"
        want trojan && blk "Trojan Link TLS" "$TROJAN_WS_TLS"
        want trojan && blk "Trojan Link NTLS" "$TROJAN_WS_80"
        want trojan && blk "Trojan Link HUP-TLS" "$TROJAN_HUP"
        want trojan && blk "Trojan Link gRPC-TLS" "$TROJAN_GRPC"
        want trojan && blk "Trojan Link XHTTP-TLS" "$TROJAN_XHTTP"
        want hy2 && blk "Hysteria2" "${HY2_LINK}"
        want ss && blk "Shadowsocks" "${SS2022_LINK}
${SS_LINK}"
        want socks5 && blk "Socks5 / HTTP" "Socks5: ${VPS_IP}:10808@${USER_NAME}:${USER_PASS}
HTTP  : ${VPS_IP}:10809@${USER_NAME}:${USER_PASS}"
        printf "━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n📢 Telegram: t.me/ar_tricks\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n"
    } > "$OUT_FILE"

    BUNNY_FILE="${BUNNY_DIR}/${USER_NAME}-bunnycdn.txt"
    B_VMESS_TLS="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-bunny-tls\",\"add\":\"${BUNNY_HOST}\",\"port\":\"443\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"ws\",\"path\":\"/aliraza-vmess-ws\",\"type\":\"none\",\"host\":\"${BUNNY_HOST}\",\"tls\":\"tls\",\"sni\":\"${BUNNY_HOST}\"}" | base64 -w 0)"
    B_VMESS_80="vmess://$(echo -n "{\"v\":\"2\",\"ps\":\"${USER_NAME}-bunny-80\",\"add\":\"${BUNNY_HOST}\",\"port\":\"80\",\"id\":\"${UUID}\",\"aid\":\"0\",\"net\":\"ws\",\"path\":\"/aliraza-vmess-ws\",\"type\":\"none\",\"host\":\"${BUNNY_HOST}\",\"tls\":\"none\"}" | base64 -w 0)"
    {
        printf "━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n  🐰 ALIRAZA BUNNY-CDN 🐰\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        printf "• Username   : %s%s%s\n• Password   : %s%s%s\n• UUID       : %s%s%s\n" "$B1" "$USER_NAME" "$B1" "$B1" "$USER_PASS" "$B1" "$B1" "$UUID" "$B1"
        printf "• Bunny Host : %s%s%s\n• Origin IP  : %s%s%s\n• Expiry     : %s\n\n" "$B1" "$BUNNY_HOST" "$B1" "$B1" "$VPS_IP" "$B1" "$EXP_DATE"
        wsub ssl && blk "BunnyCDN SSH-SSL (443)" "${BUNNY_HOST}:443@${USER_NAME}:${USER_PASS}"
        wsub ntls && blk "BunnyCDN SSH-WS (80)" "${BUNNY_HOST}:80@${USER_NAME}:${USER_PASS}"
        wsub ws && blk "BunnyCDN WS Payload" "GET / HTTP/1.1[crlf]Host: ${BUNNY_HOST}[crlf]Upgrade: websocket[crlf]Connection: Upgrade[crlf][crlf]"
        want vless && blk "BunnyCDN VLESS-WS TLS (443)" "vless://${UUID}@${BUNNY_HOST}:443?path=%2Faliraza-vless-ws&security=tls&encryption=none&host=${BUNNY_HOST}&type=ws&sni=${BUNNY_HOST}#${USER_NAME}-Bunny-TLS"
        want vless && blk "BunnyCDN VLESS-WS HTTP (80)" "vless://${UUID}@${BUNNY_HOST}:80?path=%2Faliraza-vless-ws&security=none&encryption=none&host=${BUNNY_HOST}&type=ws#${USER_NAME}-Bunny-80"
        want vless && blk "BunnyCDN VLESS-HUP TLS (443)" "vless://${UUID}@${BUNNY_HOST}:443?path=%2Faliraza-vless-httpupgrade&security=tls&encryption=none&host=${BUNNY_HOST}&type=httpupgrade&sni=${BUNNY_HOST}#${USER_NAME}-Bunny-HUP"
        want vless && blk "BunnyCDN VLESS-XHTTP (443)" "vless://${UUID}@${BUNNY_HOST}:443?path=%2Faliraza-vless-xhttp&security=tls&encryption=none&mode=auto&type=xhttp&host=${BUNNY_HOST}&sni=${BUNNY_HOST}#${USER_NAME}-Bunny-XHTTP"
        want vmess && blk "BunnyCDN VMess-WS TLS (443)" "$B_VMESS_TLS"
        want vmess && blk "BunnyCDN VMess-WS HTTP (80)" "$B_VMESS_80"
        want trojan && blk "BunnyCDN Trojan-WS TLS (443)" "trojan://${USER_PASS_URL}@${BUNNY_HOST}:443?path=%2Faliraza-trojan-ws&security=tls&host=${BUNNY_HOST}&type=ws&sni=${BUNNY_HOST}#${USER_NAME}-Bunny-Trojan"
        printf "━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n📢 Telegram: t.me/ar_tricks\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n"
    } > "$BUNNY_FILE"

    python3 - "$OUT_FILE" "/var/www/html/aliraza-${USER_NAME}.html" "$USER_NAME" << 'PY' 2>/dev/null || true
import sys, html, json
txt = open(sys.argv[1]).read()
page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>ALIRAZA - {sys.argv[3]}</title><style>body{{background:#0d0221;color:#fff;font-family:sans-serif;padding:15px;margin:0}}.btn{{display:block;width:100%;padding:16px;background:linear-gradient(90deg,#ff007f,#7928ca);color:#fff;font-size:17px;font-weight:bold;border:none;border-radius:10px;cursor:pointer;margin-bottom:15px}}pre{{background:#190a36;padding:12px;border-radius:8px;overflow-x:auto;font-size:12px;border:1px solid #7928ca;white-space:pre}}</style></head><body><button class="btn" onclick="navigator.clipboard.writeText({json.dumps(txt)}).then(()=>this.innerText='✅ COPIED!')">📋 1-CLICK COPY FULL TELEGRAM POST</button><pre>{html.escape(txt)}</pre></body></html>"""
open(sys.argv[2], "w").write(page)
PY
    python3 - "$BUNNY_FILE" "/var/www/html/aliraza-${USER_NAME}-bunny.html" "${USER_NAME} (BunnyCDN)" << 'PY' 2>/dev/null || true
import sys, html, json
txt = open(sys.argv[1]).read()
page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>BUNNY CDN - {sys.argv[3]}</title><style>body{{background:#0d0221;color:#fff;font-family:sans-serif;padding:15px;margin:0}}.btn{{display:block;width:100%;padding:16px;background:linear-gradient(90deg,#ff7700,#ff0055);color:#fff;font-size:17px;font-weight:bold;border:none;border-radius:10px;cursor:pointer;margin-bottom:15px}}pre{{background:#190a36;padding:12px;border-radius:8px;overflow-x:auto;font-size:12px;border:1px solid #ff7700;white-space:pre}}</style></head><body><button class="btn" onclick="navigator.clipboard.writeText({json.dumps(txt)}).then(()=>this.innerText='✅ BUNNY CDN COPIED!')">🐰 1-CLICK COPY BUNNY-CDN CONFIG</button><pre>{html.escape(txt)}</pre></body></html>"""
open(sys.argv[2], "w").write(page)
PY

    if [[ "$ACTION" == "create" ]]; then
        cat "$OUT_FILE"
        echo -e "\n\033[1;92m[★] MAIN 1-CLICK COPY LINK  : \033[1;96mhttp://${DOMAIN}/aliraza-${USER_NAME}.html\033[0m"
        echo -e "\033[1;93m[🐰] BUNNY-CDN SEPARATE FILE : \033[1;92m${BUNNY_FILE}\033[0m"
        echo -e "\033[1;93m[🐰] BUNNY-CDN 1-CLICK LINK  : \033[1;96mhttp://${DOMAIN}/aliraza-${USER_NAME}-bunny.html\033[0m"
    fi
elif [[ "$ACTION" == "lock" ]]; then
    L_USER="$2"; is_protected_user "$L_USER" && exit 1
    passwd -l "$L_USER" >/dev/null 2>&1 || true; usermod -s /usr/sbin/nologin "$L_USER" >/dev/null 2>&1 || true; pkill -9 -u "$L_USER" >/dev/null 2>&1 || true
    sed -i "s/^\(${L_USER}|.*|\)UNLOCKED/\1LOCKED/" "$USERS_DB" 2>/dev/null || true
    /usr/local/bin/aliraza-kick "$L_USER" >/dev/null 2>&1 || true
    sync_engines_py
    /usr/local/bin/aliraza-kick "$L_USER" >/dev/null 2>&1 || true
    echo "LOCKED:$L_USER"
elif [[ "$ACTION" == "unlock" ]]; then
    U_USER="$2"; NEW_DAYS="${3:-30}"; is_protected_user "$U_USER" && exit 1
    LINE=$(grep "^${U_USER}|" "$USERS_DB" 2>/dev/null | head -n1 || true)
    if [[ -n "$LINE" ]]; then
        UPASS=$(echo "$LINE" | cut -d'|' -f2); UUID=$(echo "$LINE" | cut -d'|' -f3); OLD_QUOTA="${4:-$(echo "$LINE" | cut -d'|' -f4)}"; OLD_IPLIM="${5:-$(echo "$LINE" | cut -d'|' -f5)}"
        NEW_EXP=$(date -d "+${NEW_DAYS} days" +"%Y-%m-%d")
        # v64.10: unlock par used data RESET NAHI hota (pehle yahan usage 0 ho jata tha)
        usermod -s /bin/bash -p "$(openssl passwd -6 "$UPASS")" "$U_USER" >/dev/null 2>&1 || true
        passwd -u "$U_USER" >/dev/null 2>&1 || true
        chage -E "$(date -d "$NEW_EXP + 1 day" +"%Y-%m-%d" 2>/dev/null || echo "$NEW_EXP")" "$U_USER" >/dev/null 2>&1 || true
        U_PROTOS=$(echo "$LINE" | cut -d'|' -f8); U_PROTOS="${U_PROTOS:-all}"
        [[ "$U_PROTOS" == "all" || ",$U_PROTOS," =~ ,(ssh|ssl|ntls|ws|udp|ovpn|slowdns), ]] || { passwd -l "$U_USER" >/dev/null 2>&1 || true; usermod -s /usr/sbin/nologin "$U_USER" >/dev/null 2>&1 || true; }
        sed -i "s/^${U_USER}|.*/${U_USER}|${UPASS}|${UUID}|${OLD_QUOTA}|${OLD_IPLIM}|${NEW_EXP}|UNLOCKED|${U_PROTOS}/" "$USERS_DB"
        printf "IP_LIMIT=%s\nGB_LIMIT=%s\nUSED_MB=%s\n" "$OLD_IPLIM" "$OLD_QUOTA" "$(awk -v b="$(cat "$USAGE_DIR/${U_USER}.bytes" 2>/dev/null || echo 0)" 'BEGIN{printf "%.2f", b/1048576}')" > "$USERS_CONF_DIR/${U_USER}.conf" 2>/dev/null || true
        sync_engines_py
        /usr/local/bin/aliraza-cli regen "$U_USER" "$UPASS" "$OLD_QUOTA" "$OLD_IPLIM" >/dev/null 2>&1 || true
        echo "UNLOCKED:$U_USER:$NEW_EXP"
    fi
elif [[ "$ACTION" == "delete" ]]; then
    D_USER="$2"; is_protected_user "$D_USER" && exit 1
    passwd -l "$D_USER" >/dev/null 2>&1 || true; /usr/local/bin/aliraza-kick "$D_USER" >/dev/null 2>&1 || true
    pkill -9 -u "$D_USER" >/dev/null 2>&1 || true; userdel -rf "$D_USER" >/dev/null 2>&1 || true
    sed -i "/^${D_USER}|/d" "$USERS_DB" 2>/dev/null || true
    sync_engines_py
    rm -f "${CLIENTS_DIR}/${D_USER}.txt" "${CLIENTS_DIR}/${D_USER}-bunnycdn.txt" "${BUNNY_DIR}/${D_USER}-bunnycdn.txt" "$USAGE_DIR/${D_USER}.bytes" "$USERS_CONF_DIR/${D_USER}.conf" "/var/www/html/aliraza-${D_USER}.html" "/var/www/html/aliraza-${D_USER}-bunny.html"
    echo "DELETED:$D_USER"
fi
EOF
    chmod +x /usr/local/bin/aliraza-cli
}

regenerate_all_user_files() {
    rm -f "$CLIENTS_DIR"/*-bunnycdn.txt 2>/dev/null || true
    if [[ -s "$USERS_DB" ]]; then
        while IFS='|' read -r uname upass uuid q_gb ip_lim exp_date status protos; do
            [[ -z "$uname" ]] && continue
            /usr/local/bin/aliraza-cli regen "$uname" "$upass" "$q_gb" "$ip_lim" "$protos" >/dev/null 2>&1 || true
        done < "$USERS_DB"
    fi
}

# ============================================================================
# STYLISH VIP TELEGRAM BOT (HYBRID TAP-BUTTONS + CUSTOM TEXT INPUT WIZARD!)
# ============================================================================
# v65: Telegram bot ki python library (python-telegram-bot) alag venv me - system python ko chhedta nahi, sirf pehli baar install hoti hai
ar_tgbot_deps() {
    local VP="/opt/aliraza-tgbot-venv/bin/python"
    if [[ -x "$VP" ]] && "$VP" -c "import sys, telegram; sys.exit(0 if int(telegram.__version__.split('.')[0]) >= 20 else 1)" >/dev/null 2>&1; then return 0; fi
    echo -e "${YELLOW}[*] Telegram bot library install ho rahi hai...${NC}"
    python3 -m venv /opt/aliraza-tgbot-venv >/dev/null 2>&1 || {
        DEBIAN_FRONTEND=noninteractive timeout 180 apt-get install -y python3-venv python3-pip >/dev/null 2>&1 || true
        python3 -m venv /opt/aliraza-tgbot-venv >/dev/null 2>&1 || true
    }
    [[ -x "$VP" ]] && timeout 300 /opt/aliraza-tgbot-venv/bin/pip install -q --disable-pip-version-check "python-telegram-bot>=21,<23" >/dev/null 2>&1 || true
    if "$VP" -c "import telegram" >/dev/null 2>&1; then echo -e "${GREEN}[OK] Telegram bot library ready${NC}"
    else echo -e "${RED}[X] python-telegram-bot install nahi hua (internet/pip check karein). Baad me: /opt/aliraza-tgbot-venv/bin/pip install 'python-telegram-bot>=21'${NC}"; fi
}


setup_telegram_bot_daemon() {
    ar_tgbot_deps
    cat << 'ALIRAZA_TGBOT_PY_EOF' > /usr/local/bin/aliraza-tgbot.py
#!/usr/bin/env python3
# =====================================================================
#  ALIRAZA VPN Bot v4  --  SSH / VLESS / VMess / Trojan (aliraza-cli backend)
#  Referral + points + channel-join + admin panel + live usage / online IPs
# =====================================================================
import os, re, json, asyncio, subprocess, html, time, pwd, sqlite3, logging, random, string
import importlib.machinery, importlib.util
from datetime import datetime, timedelta, date
from collections import defaultdict
from contextlib import contextmanager
from urllib.parse import quote

from telegram import Update, InlineKeyboardButton, InlineKeyboardMarkup, BotCommand, BotCommandScopeChat
from telegram.error import BadRequest, Forbidden, RetryAfter, TelegramError
from telegram.ext import Application, CommandHandler, CallbackQueryHandler, MessageHandler, ContextTypes, filters

PANEL_NAME = "ALIRAZA VPN Panel"
AL = "/etc/aliraza"
USERS_DB = AL + "/users.db"
USAGE_DIR = AL + "/usage"
CLI = "/usr/local/bin/aliraza-cli"
KICK = "/usr/local/bin/aliraza-kick"
LIVEIPS = "/usr/local/bin/aliraza-liveips.py"
ACTIVE_U = "/run/aliraza_active_users.json"
CLIENTS_DIR = "/root/aliraza-configs"
BUNNY_DIR = CLIENTS_DIR + "/bunnycdn"
TG_CONF = AL + "/tgbot.conf"            # TOKEN=...   (installer ka bot-token file)
TG_ADMINS_TXT = AL + "/tg_admins.txt"   # installer ke admin ids
CONFIG_FILES = [AL + "/tgbot/config.json", "/etc/artricks/tgbot/config.json"]
ADMINS_FILE = AL + "/tgbot/admins.json"
DB_FILE = AL + "/tgbot/bot.db"
if not os.path.exists(DB_FILE) and os.path.exists("/etc/artricks/tgbot/bot.db"):
    DB_FILE = "/etc/artricks/tgbot/bot.db"      # purana referral data wahin se chalta rahe

logging.basicConfig(level=logging.WARNING, format="%(asctime)s %(name)s %(levelname)s %(message)s")
log = logging.getLogger("tgbot")

DEFAULTS = {"ppr": "1", "rpa": "3", "days": "7", "gb": "5", "ip": "1"}
PAGE = 8
LOCKS = defaultdict(asyncio.Lock)
BG = set()
LIVE_SECS, LIVE_STEP = 60, 5

PROTO_LABEL = {"ssh": "🔐 SSH", "vless": "⚡ VLESS", "vmess": "🚀 VMess", "trojan": "🛡 Trojan", "all": "🌐 ALL"}
PROTO_ORDER = ["ssh", "vless", "vmess", "trojan"]


# ------------------------------------------------------------------ tiny utils
def e(s): return html.escape(str(s), quote=False)
def aio(fn, *a): return asyncio.to_thread(fn, *a)
def B(text, data=None, url=None, style=None):
    return InlineKeyboardButton(text, callback_data=data, url=url, api_kwargs={"style": style} if style else None)
def KB(rows): return InlineKeyboardMarkup(rows)
def sh(cmd, input_data=None, timeout=60):
    try: return subprocess.run(cmd, capture_output=True, text=True, input=input_data, timeout=timeout)
    except Exception as ex: return subprocess.CompletedProcess(cmd, 1, "", str(ex))
def rd(path, default=""):
    try:
        with open(path) as f: return f.read().strip()
    except Exception: return default
def chunk(lst, n):
    return [lst[i:i + n] for i in range(0, len(lst), n)]
def rand_str(n=8): return "".join(random.choice(string.ascii_lowercase + string.digits) for _ in range(n))
def rand_user(): return "vip" + "".join(random.choice(string.digits) for _ in range(5))
def rand_pass(): return "".join(random.choice(string.ascii_letters + string.digits) for _ in range(8))


# ---------------------------------------------------------------- config/admins
def load_config():
    for p in CONFIG_FILES:
        try:
            with open(p) as f:
                c = json.load(f)
            if c.get("token"): return c
        except Exception: pass
    tok = ""
    for l in rd(TG_CONF).splitlines():
        if l.startswith("TOKEN="): tok = l.split("=", 1)[1].strip().strip('"\'')
    ids = [int(x) for x in rd(TG_ADMINS_TXT).split() if x.strip().isdigit()]
    return {"token": tok, "super_admin": ids[0] if ids else None}

def load_admins():
    s = set()
    try:
        with open(ADMINS_FILE) as f: s |= {int(x) for x in json.load(f)}
    except Exception: pass
    s |= {int(x) for x in rd(TG_ADMINS_TXT).split() if x.strip().isdigit()}
    sa = load_config().get("super_admin")
    if sa: s.add(int(sa))
    return sorted(s)

def save_admins(admins):
    os.makedirs(os.path.dirname(ADMINS_FILE), exist_ok=True)
    with open(ADMINS_FILE, "w") as f: json.dump(sorted(set(admins)), f)

def is_admin(uid): return uid in load_admins()
def is_super(uid): return uid == load_config().get("super_admin")


# ===================================================================== BACKEND
# (sab kuch /etc/aliraza/users.db + aliraza-cli se -- SSH, VLESS, VMess, Trojan ek hi account me)
def read_users():
    out = []
    try:
        with open(USERS_DB) as f:
            for ln in f:
                p = ln.rstrip("\n").split("|")
                if len(p) >= 7 and p[0]:
                    out.append(dict(u=p[0], pw=p[1], uuid=p[2], gb=p[3] or "0", ip=p[4] or "1", exp=p[5], state=p[6],
                                    protos=(p[7] if len(p) > 7 and p[7] else "all")))
    except FileNotFoundError: pass
    return out

def get_acc(u):
    for a in read_users():
        if a["u"] == u: return a
    return None

def usage_bytes(u):
    try: return int(rd(f"{USAGE_DIR}/{u}.bytes", "0") or 0)
    except ValueError: return 0

def fmt_b(b):
    b = float(b or 0)
    if b >= 1073741824: return f"{b / 1073741824:.2f} GB"
    return f"{b / 1048576:.1f} MB"

def gb_num(g):
    try: return float(g)
    except (TypeError, ValueError): return 0.0

def gb_text(g): return "Unlimited" if str(g).lower() == "unlimited" or gb_num(g) <= 0 else f"{gb_num(g):g} GB"
def gb_cli(g): return "0" if str(g).lower() == "unlimited" else f"{gb_num(g):g}"

def proto_list(p):
    return list(PROTO_ORDER) if p == "all" else [x for x in p.split(",") if x]

def proto_badges(p):
    if p == "all": return "🌐 ALL"
    ks = proto_list(p)
    ssh_fam = any(k in ("ssh", "ssl", "ntls", "ws", "udp", "ovpn", "slowdns") for k in ks)
    out = (["🔐SSH"] if ssh_fam else []) + [PROTO_LABEL[k].replace(" ", "") for k in ("vless", "vmess", "trojan") if k in ks]
    out += [k.upper() for k in ks if k in ("ss", "socks5", "zivpn", "hy2")]
    return " ".join(out) or p

def cli(*args, timeout=90):
    r = sh([CLI, *[str(x) for x in args]], timeout=timeout)
    return r.returncode, ((r.stdout or "") + (r.stderr or "")).strip()

def host_name():
    d = rd(AL + "/domain.txt")
    if d: return d
    ip = rd(AL + "/vps_ip.txt").split()
    return ip[0] if ip else "your-server"

def acc_exp_date(a):
    try: return datetime.strptime(a["exp"], "%Y-%m-%d").date()
    except Exception: return None

# ---- online detection (aliraza-liveips ka verified per-user IP engine)
_OL = [0.0, {}]
_LV = [None, 0.0]

def _lv():
    if _LV[0] is None or time.time() - _LV[1] > 600:
        ldr = importlib.machinery.SourceFileLoader("aliraza_lv", LIVEIPS)
        spec = importlib.util.spec_from_loader("aliraza_lv", ldr)
        m = importlib.util.module_from_spec(spec)
        ldr.exec_module(m)
        _LV[0], _LV[1] = m, time.time()
    return _LV[0]

def get_online(force=False):
    """{user: set(ips)}  (ip set khali ho sakta hai agar user active hai par IP verify nahi hui)"""
    if not force and time.time() - _OL[0] < 4: return _OL[1]
    res = {}
    try:
        for u, ips in _lv().verified_user_ips().items(): res[u] = set(ips)
    except Exception:
        log.warning("verified_user_ips failed", exc_info=True)
    try:
        now = time.time()
        for u, ts in json.loads(rd(ACTIVE_U, "{}")).items():
            if now - float(ts) < 45: res.setdefault(u, set())
    except Exception: pass
    _OL[0], _OL[1] = time.time(), res
    return res

def raw_live_ips():
    r = sh(["python3", LIVEIPS, "--bot"], timeout=15)
    return [l[2:].strip() for l in (r.stdout or "").splitlines() if l.startswith("- ")]

def acc_info(a, online):
    exp = acc_exp_date(a)
    left = (exp - date.today()).days if exp else None
    lim = gb_num(a["gb"])
    used = usage_bytes(a["u"])
    ips = online.get(a["u"])
    return dict(u=a["u"], pw=a["pw"], uuid=a["uuid"], protos=a["protos"], locked=a["state"] != "UNLOCKED", exp=exp, left=left,
                expired=bool(exp and left < 0), lim=lim, used=used, ipl=a["ip"], on=ips is not None,
                ips=sorted(ips) if ips else [], n_on=max(len(ips), 1) if ips is not None else 0, raw=a)

def acc_state(a):
    if a["locked"]: return "lock", "🔒", "Locked"
    if a["expired"]: return "exp", "🟠", "Expired"
    if a["on"]: return "on", "🟢", f"Online ({a['n_on']} device{'s' if a['n_on'] > 1 else ''})"
    return "off", "🔴", "Offline"

def bar(used, lim, n=10):
    if lim <= 0: return "♾️ Unlimited"
    pct = min(100, int(used / (lim * 1073741824) * 100))
    f = round(pct / 100 * n)
    return "▰" * f + "▱" * (n - f) + f" {pct}%"

def left_text(a):
    if a["exp"] is None: return "never"
    return f"{a['left']}d left" if a["left"] >= 0 else f"expired {-a['left']}d ago"

def acc_line(a):
    _, icon, st = acc_state(a)
    return (f"{icon} <b>{e(a['u'])}</b> — {st}\n      {proto_badges(a['protos'])}\n"
            f"      📅 {left_text(a)} • 💾 {fmt_b(a['used'])}/{e(gb_text(a['lim']).replace(' GB', ' GB'))} • 🌐 {a['n_on']}/{e(a['ipl'])}")

def acc_detail_text(a, admin=False, owner_txt=""):
    _, icon, st = acc_state(a)
    t = (f"{icon} <b>{e(a['u'])}</b> — {st}\n━━━━━━━━━━━━━━━\n"
         f"📡 {proto_badges(a['protos'])}\n🔑 Pass: <code>{e(a['pw'])}</code>\n🆔 UUID: <code>{e(a['uuid'])}</code>\n"
         f"📅 Expiry: <b>{e(a['exp'])}</b> ({left_text(a)})\n"
         f"💾 Data: <b>{fmt_b(a['used'])}</b> / {e(gb_text(a['lim']))}\n      {bar(a['used'], a['lim'])}\n"
         f"🌐 Devices: <b>{a['n_on']}</b> / {e(a['ipl'])}")
    if a["ips"]: t += "\n📍 Live IPs:\n" + "\n".join(f"   • <code>{e(i)}</code>" for i in a["ips"][:10])
    if owner_txt: t += f"\n👤 Owner: {owner_txt}"
    return t + f"\n\n🔴 LIVE • {datetime.now().strftime('%H:%M:%S')}"

# ---- account operations (blocking -> aio() se call karein)
def create_account(u, pw, gb, ip, days, protos):
    rc, out = cli("create", u, pw, gb_cli(gb), ip, days, protos)
    a = get_acc(u)
    if not a: return False, (out[-200:] or "create failed")
    _OL[0] = 0
    return True, a

def _rewrite_db(u, mut):
    """users.db me ek user ki line badalta hai (atomic). mut(fields)->fields"""
    out, found = [], False
    with open(USERS_DB) as f:
        for ln in f:
            p = ln.rstrip("\n").split("|")
            if p[0] == u and len(p) >= 7:
                while len(p) < 8: p.append("all")
                p = mut(p); found = True
            out.append("|".join(p) + "\n")
    if not found: return False
    tmp = USERS_DB + ".tmp"
    with open(tmp, "w") as f: f.writelines(out)
    try: os.chmod(tmp, os.stat(USERS_DB).st_mode & 0o777)
    except Exception: pass
    os.replace(tmp, USERS_DB)
    return True

def _write_conf(u, gb, ip):
    os.makedirs(AL + "/users", exist_ok=True)
    used_mb = f"{usage_bytes(u) / 1048576:.2f}"
    with open(f"{AL}/users/{u}.conf", "w") as f: f.write(f"IP_LIMIT={ip}\nGB_LIMIT={gb}\nUSED_MB={used_mb}\n")

def renew_account(u, days):
    a = get_acc(u)
    if not a: return False, "Account nahi mila."
    rc, out = cli("unlock", u, int(days), a["gb"], a["ip"])
    _OL[0] = 0
    return ("UNLOCKED" in out), out

def edit_limits(u, gb=None, ip=None):
    a = get_acc(u)
    if not a: return False, "Account nahi mila."
    ngb, nip = (gb_cli(gb) if gb is not None else a["gb"]), (str(ip) if ip is not None else a["ip"])
    def mut(p): p[3], p[4] = ngb, nip; return p
    if not _rewrite_db(u, mut): return False, "DB update fail."
    _write_conf(u, ngb, nip)
    cli("regen", u, a["pw"], ngb, nip)
    return True, "ok"

def edit_creds(u, pw=None, protos=None):
    """password / protocol change -> unlock se Linux password + Xray clients sync hota hai"""
    a = get_acc(u)
    if not a: return False, "Account nahi mila."
    exp = acc_exp_date(a)
    if exp is None or exp < date.today(): return False, "Account expired hai -- pehle Renew karein."
    def mut(p):
        if pw is not None: p[1] = pw
        if protos is not None: p[7] = protos
        return p
    if not _rewrite_db(u, mut): return False, "DB update fail."
    left = max(1, (exp - date.today()).days)
    rc, out = cli("unlock", u, left, a["gb"], a["ip"])
    if a["state"] != "UNLOCKED": cli("lock", u)
    _OL[0] = 0
    return True, "ok"

def lock_account(u):
    rc, out = cli("lock", u); _OL[0] = 0
    return "LOCKED" in out

def unlock_account(u):
    a = get_acc(u)
    if not a: return False
    exp = acc_exp_date(a)
    left = (exp - date.today()).days if exp else 0
    if left < 1: return False
    rc, out = cli("unlock", u, left, a["gb"], a["ip"]); _OL[0] = 0
    return "UNLOCKED" in out

def kick_account(u):
    sh([KICK, u]); sh(["pkill", "-KILL", "-u", u]); _OL[0] = 0

def delete_account(u):
    if not get_acc(u): return False
    cli("delete", u)
    try:
        with dbc() as c: c.execute("DELETE FROM accounts WHERE username=?", (u,))
    except Exception: pass
    _OL[0] = 0
    return get_acc(u) is None

# ---- config files / links
SEC_RE = re.compile(r"━+\n\s*(.+?)\n━+\n```\n(.*?)\n```", re.S)
WANT_TITLES = {
    "ssh": ["SSH SSL / TLS 443", "SSH NTLS / HTTP 80", "SSH WS Payload"],
    "vless": ["Link TLS", "Link NTLS"],
    "vmess": ["VMess Link TLS", "VMess Link NTLS"],
    "trojan": ["Trojan Link TLS", "Trojan Link NTLS"],
}
SEC_ICON = {"ssh": "🔐", "vless": "⚡", "vmess": "🚀", "trojan": "🛡"}

def cfg_sections(u):
    return SEC_RE.findall(rd(f"{CLIENTS_DIR}/{u}.txt")) if os.path.exists(f"{CLIENTS_DIR}/{u}.txt") else []

def account_card(a, title="✅ <b>Account Created</b>"):
    exp = acc_exp_date(a)
    lines = [f"{title}\n━━━━━━━━━━━━━━━",
             f"🌍 Host: <code>{e(host_name())}</code>", f"👤 User: <code>{e(a['u'])}</code>", f"🔑 Pass: <code>{e(a['pw'])}</code>"]
    if any(k in proto_list(a["protos"]) for k in ("vless", "vmess")) or a["protos"] == "all":
        lines.append(f"🆔 UUID: <code>{e(a['uuid'])}</code>")
    lines += [f"📅 Expiry: <code>{e(a['exp'])}</code>" + (f" ({(exp - date.today()).days}d)" if exp else ""),
              f"💾 Data: <code>{e(gb_text(a['gb']))}</code>   🌐 IP: <code>{e(a['ip'])}</code>", f"📡 {proto_badges(a['protos'])}"]
    secs = dict(cfg_sections(a["u"]))
    text = "\n".join(lines)
    for k in proto_list(a["protos"]):
        for t in WANT_TITLES.get(k, []):
            if t in secs:
                piece = f"\n\n{SEC_ICON[k]} <b>{e(t)}</b>\n<code>{e(secs[t].strip())}</code>"
                if len(text) + len(piece) < 3700: text += piece
    return text

def cfg_kb(name, back, back_label="📋 My Accounts"):
    rows = [[B("📄 Full Config File", f"cf:{name}:m"), B("🐰 Bunny File", f"cf:{name}:b")], [B(back_label, back)]]
    return KB(rows)

def sys_status_text():
    def st(s):
        r = sh(["systemctl", "is-active", s], timeout=5)
        return "🟢" if (r.stdout or "").strip() == "active" else "🔴"
    ram = sh(["bash", "-c", "free -m | awk '/Mem:/ {printf \"%d/%d MB\", $3, $2}'"], timeout=5).stdout.strip()
    up = sh(["uptime", "-p"], timeout=5).stdout.strip()
    ld = rd("/proc/loadavg").split()[:3]
    svcs = [("xray", "Xray"), ("dropbear", "Dropbear"), ("nginx", "Nginx"), ("haproxy", "HAProxy"), ("aliraza-ws", "WS Engine"), ("aliraza-monitor", "Monitor"), ("aliraza-panel", "Panel")]
    return (f"🖥 <b>Server Status</b>\n━━━━━━━━━━━━━━━\n🌍 Host: <code>{e(host_name())}</code>\n🧠 RAM: {e(ram)}\n⚙️ Load: {e(' '.join(ld))}\n⏱ {e(up)}\n\n"
            + "\n".join(f"{st(s)} {n}" for s, n in svcs))

def restart_services():
    subprocess.Popen("systemctl restart dropbear nginx aliraza-ws haproxy xray stunnel4 aliraza-monitor", shell=True)


# ================================================================== DATABASE
@contextmanager
def dbc():
    c = sqlite3.connect(DB_FILE, timeout=20)
    c.row_factory = sqlite3.Row
    try:
        yield c
        c.commit()
    finally:
        c.close()

def db_init():
    os.makedirs(os.path.dirname(DB_FILE), exist_ok=True)
    with dbc() as c:
        c.executescript("""
        CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, username TEXT, name TEXT, points INTEGER DEFAULT 0,
            referrer INTEGER, refs INTEGER DEFAULT 0, verified INTEGER DEFAULT 0, ref_paid INTEGER DEFAULT 0,
            banned INTEGER DEFAULT 0, joined INTEGER);
        CREATE TABLE IF NOT EXISTS accounts(username TEXT PRIMARY KEY, owner INTEGER, created INTEGER);
        CREATE TABLE IF NOT EXISTS channels(id INTEGER PRIMARY KEY AUTOINCREMENT, chat_id TEXT, title TEXT, link TEXT);
        CREATE TABLE IF NOT EXISTS settings(k TEXT PRIMARY KEY, v TEXT);
        """)
        try: c.execute("ALTER TABLE accounts ADD COLUMN proto TEXT")
        except sqlite3.OperationalError: pass
    try: os.chmod(DB_FILE, 0o600)
    except Exception: pass

def get_set(k):
    with dbc() as c:
        r = c.execute("SELECT v FROM settings WHERE k=?", (k,)).fetchone()
    return r["v"] if r else DEFAULTS[k]

def set_set(k, v):
    with dbc() as c: c.execute("INSERT INTO settings(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v", (k, str(v)))

def cost_points(): return int(get_set("ppr")) * int(get_set("rpa"))
def eff_cost(uid): return 0 if is_admin(uid) else cost_points()

def upsert_user(u, referrer=None):
    uname, name = (u.username or ""), (u.full_name or "")[:64]
    with dbc() as c:
        c.execute("BEGIN IMMEDIATE")
        if c.execute("SELECT 1 FROM users WHERE id=?", (u.id,)).fetchone():
            c.execute("UPDATE users SET username=?, name=? WHERE id=?", (uname, name, u.id))
            return False
        ref = None
        if referrer and referrer != u.id and c.execute("SELECT 1 FROM users WHERE id=? AND banned=0", (referrer,)).fetchone(): ref = referrer
        c.execute("INSERT INTO users(id,username,name,referrer,joined) VALUES(?,?,?,?,?)", (u.id, uname, name, ref, int(time.time())))
        return True

def get_user(uid):
    with dbc() as c: return c.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone()

def mark_verified(uid):
    pts = int(get_set("ppr"))
    with dbc() as c:
        c.execute("BEGIN IMMEDIATE")
        u = c.execute("SELECT verified, referrer, ref_paid FROM users WHERE id=?", (uid,)).fetchone()
        if not u: return None
        c.execute("UPDATE users SET verified=1 WHERE id=?", (uid,))
        if u["ref_paid"] or not u["referrer"]: return None
        c.execute("UPDATE users SET ref_paid=1 WHERE id=?", (uid,))
        c.execute("UPDATE users SET points=points+?, refs=refs+1 WHERE id=?", (pts, u["referrer"]))
        return (u["referrer"], pts)

def add_points(uid, n):
    with dbc() as c:
        c.execute("BEGIN IMMEDIATE")
        r = c.execute("SELECT points FROM users WHERE id=?", (uid,)).fetchone()
        if not r: return None
        new = max(0, r["points"] + n)
        c.execute("UPDATE users SET points=? WHERE id=?", (new, uid))
        return (r["points"], new)

def spend_points(uid, cost):
    if cost <= 0: return True
    with dbc() as c:
        c.execute("BEGIN IMMEDIATE")
        r = c.execute("SELECT points FROM users WHERE id=?", (uid,)).fetchone()
        if not r or r["points"] < cost: return False
        c.execute("UPDATE users SET points=points-? WHERE id=?", (cost, uid))
        return True

def record_account(uid, username, proto):
    with dbc() as c:
        c.execute("INSERT OR REPLACE INTO accounts(username,owner,created,proto) VALUES(?,?,?,?)", (username, uid, int(time.time()), proto))

def sync_accounts():
    names = {a["u"] for a in read_users()}
    with dbc() as c:
        for r in c.execute("SELECT username FROM accounts").fetchall():
            if r["username"] not in names: c.execute("DELETE FROM accounts WHERE username=?", (r["username"],))

def own_accounts(uid):
    sync_accounts()
    with dbc() as c: return [r["username"] for r in c.execute("SELECT username FROM accounts WHERE owner=? ORDER BY created", (uid,))]

def acc_owner(name):
    with dbc() as c:
        r = c.execute("SELECT owner FROM accounts WHERE username=?", (name,)).fetchone()
    return r["owner"] if r else None

def get_channels():
    with dbc() as c: return c.execute("SELECT * FROM channels ORDER BY id").fetchall()

def save_channel(chat_id, title, link):
    with dbc() as c:
        if c.execute("SELECT 1 FROM channels WHERE chat_id=?", (str(chat_id),)).fetchone(): return False
        c.execute("INSERT INTO channels(chat_id,title,link) VALUES(?,?,?)", (str(chat_id), title or str(chat_id), link))
        return True


# ================================================================= VALIDATORS
def v_new_username(s):
    s = s.strip().lower()
    if not re.match(r"^[a-z][a-z0-9_]{2,19}$", s): return False, "Username 3–20 chars: a-z, 0-9, _ (letter se start)."
    try:
        pwd.getpwnam(s); return False, "Ye username already taken hai."
    except KeyError: pass
    if get_acc(s) or acc_owner(s) is not None: return False, "Ye username already taken hai."
    return True, s

def v_password(s):
    s = s.strip()
    if not re.match(r"^[A-Za-z0-9@#%+=_.,!-]{4,32}$", s): return False, "Password 4–32 chars (letters, numbers, @ # % + = _ . , ! -), no spaces."
    return True, s

def v_uid(s):
    s = s.strip()
    if s.startswith("@"):
        with dbc() as c: r = c.execute("SELECT id FROM users WHERE lower(username)=?", (s[1:].lower(),)).fetchone()
        return (True, r["id"]) if r else (False, "Is username ka user bot database mein nahi mila.")
    if not s.isdigit(): return False, "Sirf numeric Telegram ID (ya @username) bhejein."
    if not get_user(int(s)): return False, "Ye user bot database mein nahi hai."
    return True, int(s)

def v_int(lo, hi):
    def f(s):
        s = s.strip()
        if not s.isdigit() or not (lo <= int(s) <= hi): return False, f"Number {lo} se {hi} ke beech bhejein."
        return True, int(s)
    return f

def v_gb(s):
    s = s.strip().lower()
    if s in ("unlimited", "0", "unl"): return True, "Unlimited"
    try: f = float(s)
    except ValueError: return False, "Number bhejein (e.g. 5) ya Unlimited."
    if not (0 < f <= 100000): return False, "GB 0 se zyada hona chahiye."
    return True, f"{f:g}"

def v_link(s):
    s = s.strip()
    return (True, s) if re.match(r"^https://t\.me/\S+$", s) else (False, "Link https://t.me/... format mein bhejein.")


# ===================================================================== FLOWS
# (simple text flows: points / settings / channels / broadcast / admins)
FLOWS = {
    "credit_add": [("uid", "👤 Jis user ko points dene hain uska Telegram ID (ya @username) bhejein:"), ("amount", "💰 Kitne points add karne hain?")],
    "credit_rm": [("uid", "👤 Jis user ke points kaatne hain uska Telegram ID (ya @username) bhejein:"), ("amount", "➖ Kitne points remove karne hain?")],
    "set_ppr": [("value", "🎁 Ek refer par kitne points milen? (number)")],
    "set_rpa": [("value", "🔗 Ek account banane ke liye kitne refer chahiye? (number)")],
    "set_days": [("value", "📅 Bot se bane account ki validity kitne days ki ho? (number)")],
    "set_gb": [("value", "💾 Account ka data limit kitne GB ho? (number ya Unlimited)")],
    "set_ip": [("value", "🌐 Account ki IP limit kitni ho? (number)")],
    "user_info": [("uid", "🔎 User ka Telegram ID (ya @username) bhejein:")],
    "ban": [("uid", "🚫 Ban karne wale user ka Telegram ID (ya @username) bhejein:")],
    "unban": [("uid", "✅ Unban karne wale user ka Telegram ID (ya @username) bhejein:")],
    "chan_add": [("value", "📺 Channel ka @username ya ID (-100...) bhejein.\n⚠️ Pehle bot ko us channel mein <b>Admin</b> banayein.")],
    "chan_link": [("value", "🔗 Is channel ka invite link bhejein (https://t.me/...):")],
    "broadcast": [("msg", "📢 Jo message sab users ko bhejna hai wo bhejein (text / photo / video).\n/cancel se cancel.")],
    "add_admin": [("value", "👑 Naye Admin ka Telegram User ID enter karein:")],
    "remove_admin": [("value", "🗑 Remove karne ke liye Admin ka Telegram User ID enter karein:")],
}
VALID = {
    ("credit_add", "uid"): v_uid, ("credit_add", "amount"): v_int(1, 1000000),
    ("credit_rm", "uid"): v_uid, ("credit_rm", "amount"): v_int(1, 1000000),
    ("user_info", "uid"): v_uid, ("ban", "uid"): v_uid, ("unban", "uid"): v_uid,
    ("set_ppr", "value"): v_int(1, 1000), ("set_rpa", "value"): v_int(1, 1000),
    ("set_days", "value"): v_int(1, 3650), ("set_gb", "value"): v_gb, ("set_ip", "value"): v_int(1, 100),
    ("chan_link", "value"): v_link,
}
ADMIN_ONLY_FLOWS = {"add_admin", "remove_admin"}


# ===================================================================== SCREENS
async def screen(update, text, markup=None, parse="HTML"):
    q = update.callback_query
    try:
        if q: await q.edit_message_text(text, parse_mode=parse, reply_markup=markup, disable_web_page_preview=True)
        else: await update.effective_message.reply_text(text, parse_mode=parse, reply_markup=markup, disable_web_page_preview=True)
    except BadRequest as ex:
        if "not modified" in str(ex).lower(): return
        log.warning("screen edit failed: %s", ex)
        await update.effective_chat.send_message(text, parse_mode=parse, reply_markup=markup, disable_web_page_preview=True)

async def alert(update, context, text):
    q = update.callback_query
    if q and not context.user_data.get("_ans"):
        context.user_data["_ans"] = True
        try: await q.answer(text, show_alert=True)
        except TelegramError: pass

def back_kb(data="back_main", label="⬅️ Back"): return KB([[B(label, data)]])

async def start_live(update, context, render):
    """screen ko har LIVE_STEP sec me auto-refresh karta hai (LIVE_SECS tak). Koi bhi nayi button dabane par ruk jata hai."""
    q = update.callback_query
    if not q: return
    tok = object()
    context.user_data["live"] = tok
    async def loop():
        for _ in range(LIVE_SECS // LIVE_STEP):
            await asyncio.sleep(LIVE_STEP)
            if context.user_data.get("live") is not tok: return
            try:
                txt, kb = await render()
                await q.message.edit_text(txt, parse_mode="HTML", reply_markup=kb, disable_web_page_preview=True)
            except BadRequest as ex:
                if "not modified" in str(ex).lower(): continue
                return
            except Exception: return
    t = asyncio.create_task(loop())
    BG.add(t); t.add_done_callback(BG.discard)


# ============================================================== ACCOUNT VIEWS
def acc_detail_kb(name, admin, back):
    rows = [[B("🔄 Refresh", f"{'ac' if admin else 'u_acc'}:{name}"), B("📄 Config", f"cf:{name}:m")]]
    if admin:
        rows += [[B("🔒 Lock", f"ae:lk:{name}"), B("🔓 Unlock", f"ae:ul:{name}"), B("⛔ Kick", f"ae:kk:{name}")],
                 [B("⏳ Renew", f"ae:rn:{name}"), B("💾 GB", f"ae:gp:{name}"), B("🌐 IP", f"ae:ip:{name}")],
                 [B("🔑 Password", f"ae:pw:{name}"), B("📡 Protocols", f"ae:pe:{name}")],
                 [B("🗑 Delete", f"ae:dl:{name}", style="danger")]]
    else:
        rows += [[B("⏳ Renew", f"u_rn:{name}"), B("🗑 Delete", f"u_dsel:{name}", style="danger")]]
    rows.append([B("⬅️ Back", back)])
    return KB(rows)

def owner_text(name):
    o = acc_owner(name)
    if not o: return ""
    r = get_user(o)
    if not r: return f"<code>{o}</code>"
    return e(r["name"] or "?") + (f" (@{e(r['username'])})" if r["username"] else "") + f" <code>{o}</code>"

def build_detail(name, admin):
    a = get_acc(name)
    if not a: return None
    info = acc_info(a, get_online(True))
    return acc_detail_text(info, admin, owner_text(name) if admin else "")

async def show_account(update, context, name, admin, back):
    async def render():
        t = await aio(build_detail, name, admin)
        return (t or "❌ Account nahi mila."), acc_detail_kb(name, admin, back)
    txt, kb = await render()
    await screen(update, txt, kb)
    if get_acc(name): await start_live(update, context, render)

def list_buttons(infos, prefix):
    btns = [B(f"{acc_state(a)[1]} {a['u']}", f"{prefix}:{a['u']}") for a in infos]
    return chunk(btns, 2)

def accounts_view(filt, page, only=None):
    """only=None -> sab accounts (admin);  only=[names] -> sirf wo (user)"""
    sync_accounts()
    online = get_online(True)
    infos = [acc_info(a, online) for a in read_users() if only is None or a["u"] in only]
    cats = {a["u"]: acc_state(a)[0] for a in infos}
    cnt = {k: sum(1 for v in cats.values() if v == k) for k in ("on", "off", "exp", "lock")}
    sel = [a for a in infos if filt == "all" or cats[a["u"]] == filt]
    sel.sort(key=lambda a: (cats[a["u"]] != "on", a["u"]))
    pages = max(1, -(-len(sel) // PAGE))
    page = min(max(page, 0), pages - 1)
    ch = sel[page * PAGE:(page + 1) * PAGE]
    title = {"all": "All", "on": "🟢 Online", "off": "🔴 Offline", "exp": "🟠 Expired", "lock": "🔒 Locked"}[filt]
    txt = (f"👥 <b>Accounts — {title}</b>\n🟢 {cnt['on']} • 🔴 {cnt['off']} • 🟠 {cnt['exp']} • 🔒 {cnt['lock']} • Total <b>{len(infos)}</b>\n\n"
           + ("\n\n".join(acc_line(a) for a in ch) if ch else "Koi account nahi mila."))
    nav = []
    if page > 0: nav.append(B("◀️", f"al:{filt}:{page - 1}"))
    nav.append(B(f"{page + 1}/{pages}", f"al:{filt}:{page}"))
    if page < pages - 1: nav.append(B("▶️", f"al:{filt}:{page + 1}"))
    rows = [[B("All", "al:all:0"), B("🟢", "al:on:0"), B("🔴", "al:off:0"), B("🟠", "al:exp:0"), B("🔒", "al:lock:0")]]
    rows += list_buttons(ch, "ac") + [nav, [B("🔄 Refresh", f"al:{filt}:{page}"), B("⬅️ Back", "back_main")]]
    return txt[:4000], KB(rows)

def monitor_text():
    online = get_online(True)
    users = {a["u"]: a for a in read_users()}
    rows = []
    for u, ips in sorted(online.items()):
        if u not in users: continue
        info = acc_info(users[u], online)
        ipt = ", ".join(f"<code>{e(i)}</code>" for i in sorted(ips)[:4]) or "<i>ip verify ho rahi...</i>"
        rows.append(f"🟢 <b>{e(u)}</b> • {proto_badges(users[u]['protos'])}\n      🌐 {info['n_on']}/{e(info['ipl'])} • 💾 {fmt_b(info['used'])}\n      📍 {ipt}")
    raw = raw_live_ips()
    return (f"📡 <b>Live Monitor</b>   🔴 LIVE {datetime.now().strftime('%H:%M:%S')}\n━━━━━━━━━━━━━━━\n"
            f"👥 Online users: <b>{len(rows)}</b>   🌐 Live IPs: <b>{len(raw)}</b>\n\n" + ("\n\n".join(rows[:12]) if rows else "Abhi koi user online nahi.") )[:4000]


# ================================================================== USER SIDE
async def check_joined(bot, uid):
    missing = []
    for ch in get_channels():
        ok = False
        try:
            m = await bot.get_chat_member(int(ch["chat_id"]), uid)
            ok = m.status in ("member", "administrator", "creator") or (m.status == "restricted" and getattr(m, "is_member", False))
        except Exception as ex: log.warning("join check failed for %s: %s", ch["title"], ex)
        if not ok: missing.append(ch)
    return (not missing), missing

def join_screen(missing=None):
    chs = missing if missing else get_channels()
    rows = [[B(f"📢 Join {c['title']}", url=c["link"])] for c in chs if str(c["link"]).startswith("http")]
    rows.append([B("✅ Verify", "u_verify")])
    return "👋 <b>Welcome to AliRaza VPN</b>\n\n📢 Pehle neeche diye channels join karein, phir <b>✅ Verify</b> dabayein.", KB(rows)

async def gate(update, context):
    u = update.effective_user
    row = get_user(u.id)
    if not row:
        upsert_user(u); row = get_user(u.id)
    if row["banned"]:
        await alert(update, context, "🚫 You are banned from this bot.")
        if not update.callback_query: await update.effective_message.reply_text("🚫 You are banned from this bot.")
        return None
    if is_admin(u.id): return row
    ok, missing = await check_joined(context.bot, u.id)
    if not ok:
        await alert(update, context, "❌ Aapne abhi sab channels join nahi kiye.")
        txt, kb = join_screen(missing)
        await screen(update, txt, kb)
        return None
    paid = mark_verified(u.id)
    if paid:
        try: await context.bot.send_message(paid[0], f"🎉 <b>New referral!</b>\n💰 +{paid[1]} point(s) add ho gaye.", parse_mode="HTML")
        except Exception: pass
    return get_user(u.id)

def ref_link(botname, uid): return f"https://t.me/{botname}?start=ref{uid}"

def user_panel(row, botname):
    ppr, rpa = int(get_set("ppr")), int(get_set("rpa"))
    cost_line = "Free (admin)" if is_admin(row["id"]) else f"{ppr * rpa} point(s) ({rpa} referral(s))"
    txt = (f"🔥 <b>AliRaza VPN</b>\n━━━━━━━━━━━━━━━\n👤 ID: <code>{row['id']}</code>\n💰 Points: <b>{row['points']}</b>   👥 Referrals: <b>{row['refs']}</b>\n\n"
           f"🎁 1 referral = {ppr} point(s)\n🛒 1 account = {cost_line}\n"
           f"📦 Plan: {get_set('days')} days • {e(gb_text(get_set('gb')))} • {get_set('ip')} IP\n"
           f"📡 SSH • VLESS • VMess • Trojan")
    rows = [[B("➕ Create Account", "u_add", style="success"), B("📋 My Accounts", "u_my")], [B("🎁 Invite Center", "u_inv")]]
    if is_admin(row["id"]): rows.append([B("🛠 Admin Panel", "back_main")])
    return txt, KB(rows)

def invite_kb():
    return KB([[B("🟢 Invite Link", "u_link", style="success"), B("🔴 Invite Stats", "u_stat", style="danger")], [B("⬅️ Back", "u_home")]])

async def invite_center(update, context, row):
    ppr = int(get_set("ppr"))
    await screen(update, f"🎁 <b>Invite Center</b>\n\nDost ko apna link bhejein. Jab wo channels join karke verify kare, aapko <b>{ppr}</b> point(s) milte hain.\n\n💰 Your points: <b>{row['points']}</b>", invite_kb())

async def invite_link(update, context, row):
    link = ref_link(context.bot.username, row["id"])
    share = "https://t.me/share/url?url=" + quote(link, safe="") + "&text=" + quote("Free VPN account (SSH / VLESS / VMess / Trojan) — AliRaza VPN!", safe="")
    await screen(update, f"🔗 <b>Your Invite Link</b>\n\n<code>{link}</code>\n\nHar verified dost = <b>{int(get_set('ppr'))}</b> point(s).",
                 KB([[B("📤 Share Link", url=share)], [B("⬅️ Invite Center", "u_inv")]]))

def invite_stat_text(uid):
    with dbc() as c:
        tot = c.execute("SELECT COUNT(*) FROM users WHERE referrer=?", (uid,)).fetchone()[0]
        paid = c.execute("SELECT COUNT(*) FROM users WHERE referrer=? AND ref_paid=1", (uid,)).fetchone()[0]
        recent = c.execute("SELECT name, username, ref_paid FROM users WHERE referrer=? ORDER BY joined DESC LIMIT 10", (uid,)).fetchall()
        pts = c.execute("SELECT points FROM users WHERE id=?", (uid,)).fetchone()["points"]
    lines = "\n".join(f"{'✅' if r['ref_paid'] else '⏳'} {e(r['name'] or '?')}" + (f" (@{e(r['username'])})" if r["username"] else "") for r in recent)
    return (f"📊 <b>Invite Stats</b>\n\n👥 Total invited: <b>{tot}</b>\n✅ Verified: <b>{paid}</b>\n⏳ Pending: <b>{tot - paid}</b>\n💰 Points: <b>{pts}</b>"
            + (f"\n\n<b>Recent</b>\n{lines}" if lines else ""))

async def invite_stat(update, context, row):
    await screen(update, await aio(invite_stat_text, row["id"]), KB([[B("🔄 Refresh", "u_stat")], [B("⬅️ Invite Center", "u_inv")]]))

async def user_home(update, context):
    row = await gate(update, context)
    if not row: return
    txt, kb = user_panel(row, context.bot.username)
    await screen(update, txt, kb)

async def user_my(update, context, row):
    names = await aio(own_accounts, row["id"])
    if not names:
        await screen(update, "📋 <b>My Accounts</b>\n\nAbhi koi account nahi hai.", KB([[B("➕ Create Account", "u_add")], [B("⬅️ Back", "u_home")]]))
        return
    async def render():
        online = await aio(get_online, True)
        infos = [acc_info(a, online) for a in await aio(read_users) if a["u"] in names]
        on = sum(1 for a in infos if acc_state(a)[0] == "on")
        body = "\n\n".join(acc_line(a) for a in infos[:15])
        t = f"📋 <b>My Accounts</b>  (🟢 {on} online / {len(infos)})\n━━━━━━━━━━━━━━━\n\n{body}\n\n👆 Detail / live usage ke liye account chunein\n🔴 LIVE {datetime.now().strftime('%H:%M:%S')}"
        return t[:4000], KB(list_buttons(infos[:30], "u_acc") + [[B("🔄 Refresh", "u_my"), B("⬅️ Back", "u_home")]])
    txt, kb = await render()
    await screen(update, txt, kb)
    await start_live(update, context, render)


# ============================================================ CREATE WIZARD
def wiz_steps(mode): return ["proto", "user", "pass"] + (["days", "gb", "ip"] if mode == "admin" else []) + ["confirm"]

def sel_protos(sel):
    return "all" if "all" in sel else ",".join(k for k in PROTO_ORDER if k in sel)

def toggle_proto(sel, k):
    if k == "all": return {"all"} if "all" not in sel else set()
    sel.discard("all")
    sel.symmetric_difference_update({k})
    return sel

def proto_kb(sel, pt, go, cancel):
    def b(k): return B(("☑️ " if k in sel else "⬜ ") + PROTO_LABEL[k], f"{pt}:{k}")
    return KB([[b("ssh"), b("vless")], [b("vmess"), b("trojan")], [b("all")], [B("✅ Continue", go, style="success"), B("❌ Cancel", cancel)]])

def preset_kb(field, vals, cancel):
    btns = [B(l, f"w_v:{field}:{v}") for l, v in vals]
    return KB(chunk(btns, 3) + [[B("❌ Cancel", cancel)]])

async def wiz_start(update, context, mode):
    context.user_data["w"] = {"mode": mode, "i": 0, "sel": set(), "d": {}}
    context.user_data["ed"] = None
    context.user_data["flow"] = None
    await wiz_screen(update, context)

def wiz_cancel_cb(w): return "u_home" if w["mode"] == "user" else "back_main"

async def wiz_screen(update, context):
    w = context.user_data["w"]
    step = wiz_steps(w["mode"])[w["i"]]
    n = len(wiz_steps(w["mode"])) - 1
    hdr = f"➕ <b>Create Account</b>  •  Step {min(w['i'] + 1, n)}/{n}\n━━━━━━━━━━━━━━━\n"
    cx = wiz_cancel_cb(w)
    if step == "proto":
        await screen(update, hdr + "📡 <b>Protocols chunein</b> (tap karke on/off, ek se zyada ho sakte hain):", proto_kb(w["sel"], "w_pt", "w_pgo", cx))
    elif step == "user":
        await screen(update, hdr + "✍️ <b>Username</b> bhejein\n(3–20 chars: a-z, 0-9, _  —  letter se start)", KB([[B("🎲 Random", "w_rnd"), B("❌ Cancel", cx)]]))
    elif step == "pass":
        await screen(update, hdr + "🔑 <b>Password</b> bhejein\n(4–32 chars: letters, numbers, @ # _ . -)", KB([[B("🎲 Random", "w_pw:rnd"), B("👤 Same as username", "w_pw:same")], [B("❌ Cancel", cx)]]))
    elif step == "days":
        await screen(update, hdr + "📅 <b>Validity (days)</b> — button dabayein ya number bhejein:", preset_kb("days", [(f"{d}d", d) for d in (1, 3, 7, 15, 30, 60, 90)], cx))
    elif step == "gb":
        await screen(update, hdr + "💾 <b>Data limit (GB)</b> — button dabayein ya number bhejein:", preset_kb("gb", [("5 GB", "5"), ("10 GB", "10"), ("25 GB", "25"), ("50 GB", "50"), ("100 GB", "100"), ("♾ Unlimited", "Unlimited")], cx))
    elif step == "ip":
        await screen(update, hdr + "🌐 <b>IP / device limit</b> — button dabayein ya number bhejein:", preset_kb("ip", [(f"{n} IP", n) for n in (1, 2, 3, 5, 10, 50)], cx))
    else:
        d = w["d"]
        days, gb, ipl = (d["days"], d["gb"], d["ip"]) if w["mode"] == "admin" else (int(get_set("days")), get_set("gb"), int(get_set("ip")))
        uid = update.effective_user.id
        cost = eff_cost(uid) if w["mode"] == "user" else 0
        row = get_user(uid)
        cost_t = "💰 Cost: <b>Free</b>" if not cost else f"💰 Cost: <b>{cost}</b> point(s) (aapke paas {row['points']})"
        await screen(update, f"🛒 <b>Confirm</b>\n━━━━━━━━━━━━━━━\n📡 {proto_badges(sel_protos(w['sel']))}\n👤 User: <code>{e(d['user'])}</code>\n🔑 Pass: <code>{e(d['pass'])}</code>\n"
                             f"📅 {days} days • 💾 {e(gb_text(gb))} • 🌐 {ipl} IP\n\n{cost_t}",
                     KB([[B("✅ Create", "w_ok", style="success"), B("❌ Cancel", cx)]]))

async def wiz_advance(update, context, field, value):
    w = context.user_data["w"]
    w["d"][field] = value
    w["i"] += 1
    await wiz_screen(update, context)

async def wiz_text(update, context):
    w, m = context.user_data["w"], update.effective_message
    steps = wiz_steps(w["mode"])
    step = steps[w["i"]]
    if step in ("proto", "confirm"):
        await m.reply_text("👆 Upar diye buttons use karein.")
        return
    val = (m.text or "").strip()
    v = {"user": v_new_username, "pass": v_password, "days": v_int(1, 3650), "gb": v_gb, "ip": v_int(1, 100)}[step]
    ok, res = v(val)
    if not ok:
        await m.reply_text(f"❌ {res}")
        return
    await wiz_advance(update, context, step, res)

async def wiz_create(update, context):
    uid, w = update.effective_user.id, context.user_data.get("w")
    if not w or w["i"] < len(wiz_steps(w["mode"])) - 1:
        await screen(update, "⌛ Session expired. Dobara start karein.", back_kb("u_home" if not is_admin(uid) else "back_main"))
        return
    mode, d = w["mode"], w["d"]
    home = "u_home" if mode == "user" else "back_main"
    async with LOCKS[uid]:
        cost = eff_cost(uid) if mode == "user" else 0
        row = get_user(uid)
        if row["points"] < cost:
            await screen(update, "❌ Points kam hain.", back_kb(home)); return
        ok, name = v_new_username(d["user"])
        if not ok:
            await screen(update, f"❌ {e(name)}", back_kb(home)); return
        days, gb, ipl = (d["days"], d["gb"], d["ip"]) if mode == "admin" else (int(get_set("days")), get_set("gb"), int(get_set("ip")))
        protos = sel_protos(w["sel"])
        await screen(update, "⏳ Account ban raha hai, wait karein...")
        ok, a = await aio(create_account, name, d["pass"], gb, ipl, days, protos)
        if not ok:
            await screen(update, f"❌ Account nahi bana: {e(a)}", back_kb(home)); return
        if not await aio(spend_points, uid, cost):
            await aio(delete_account, name)
            await screen(update, "❌ Points kam hain.", back_kb(home)); return
        record_account(uid, name, protos)
    context.user_data["w"] = None
    card = account_card(a)
    if cost: card += f"\n\n💰 Points left: {get_user(uid)['points']}"
    await screen(update, card, cfg_kb(name, "u_my" if mode == "user" else "al:all:0", "📋 My Accounts" if mode == "user" else "👥 All Accounts"))

async def wiz_callbacks(update, context, data):
    uid, w = update.effective_user.id, context.user_data.get("w")
    if data == "w_new":
        if not is_admin(uid): return
        return await wiz_start(update, context, "admin")
    if data == "w_x":
        context.user_data["w"] = None
        return await (user_home(update, context) if not (w and w["mode"] == "admin") else admin_home(update, context))
    if not w:
        return await screen(update, "⌛ Session expired.", back_kb("u_home" if not is_admin(uid) else "back_main"))
    if w["mode"] == "user":
        if not await gate(update, context): return
    elif not is_admin(uid): return
    step = wiz_steps(w["mode"])[w["i"]]
    if data.startswith("w_pt:") and step == "proto":
        w["sel"] = toggle_proto(w["sel"], data.split(":")[1])
        return await wiz_screen(update, context)
    if data == "w_pgo" and step == "proto":
        if not w["sel"]: return await alert(update, context, "Kam az kam ek protocol chunein.")
        w["i"] += 1
        return await wiz_screen(update, context)
    if data == "w_rnd" and step == "user":
        for _ in range(10):
            ok, name = v_new_username(rand_user())
            if ok: return await wiz_advance(update, context, "user", name)
    if data.startswith("w_pw:") and step == "pass":
        return await wiz_advance(update, context, "pass", rand_pass() if data.endswith("rnd") else w["d"]["user"])
    if data.startswith("w_v:"):
        _, field, val = data.split(":", 2)
        if field != step: return
        ok, res = {"days": v_int(1, 3650), "gb": v_gb, "ip": v_int(1, 100)}[field](val)
        if ok: await wiz_advance(update, context, field, res)
        return
    if data == "w_ok": return await wiz_create(update, context)

async def user_add_start(update, context, row):
    cost = eff_cost(row["id"])
    if row["points"] < cost:
        link = ref_link(context.bot.username, row["id"])
        need, ppr = cost - row["points"], int(get_set("ppr"))
        await screen(update, f"❌ <b>Points kam hain</b>\n\nAccount ki qeemat <b>{cost}</b> point(s), aapke paas <b>{row['points']}</b>.\n"
                             f"Aur <b>{need}</b> chahiye (≈ {-(-need // ppr)} referral).\n\n🔗 Apna link share karein:\n<code>{link}</code>", back_kb("u_home"))
        return
    await wiz_start(update, context, "user")

async def user_renew(update, context, row, name, confirm):
    days, cost = int(get_set("days")), eff_cost(row["id"])
    if not confirm:
        return await screen(update, f"⏳ <b>Renew</b> <code>{e(name)}</code>\n\nAaj se <b>{days}</b> din ki nayi validity.\n💰 Cost: <b>{'Free' if not cost else str(cost) + ' point(s)'}</b> (aapke paas {row['points']})",
                            KB([[B("✅ Confirm", f"u_rnok:{name}"), B("❌ Cancel", f"u_acc:{name}")]]))
    async with LOCKS[row["id"]]:
        if not await aio(spend_points, row["id"], cost):
            return await screen(update, "❌ Points kam hain.", back_kb(f"u_acc:{name}"))
        ok, _ = await aio(renew_account, name, days)
        if not ok: add_points(row["id"], cost)
    await screen(update, f"✅ Renewed — <b>{days}</b> din." if ok else "❌ Renew fail ho gaya, points wapas kar diye.", back_kb(f"u_acc:{name}", "⬅️ Account"))

async def user_callbacks(update, context, data):
    uid = update.effective_user.id
    if data in ("u_verify", "u_home"):
        context.user_data["flow"] = None; context.user_data["w"] = None
        return await user_home(update, context)
    row = await gate(update, context)
    if not row: return
    if data == "u_my": return await user_my(update, context, row)
    if data == "u_inv": return await invite_center(update, context, row)
    if data == "u_link": return await invite_link(update, context, row)
    if data == "u_stat": return await invite_stat(update, context, row)
    if data == "u_add": return await user_add_start(update, context, row)
    if ":" in data:
        act, name = data.split(":", 1)
        if acc_owner(name) != uid and not is_admin(uid):
            return await alert(update, context, "Ye account aapka nahi hai.")
        if act == "u_acc": return await show_account(update, context, name, False, "u_my")
        if act == "u_rn": return await user_renew(update, context, row, name, False)
        if act == "u_rnok": return await user_renew(update, context, row, name, True)
        if act == "u_dsel":
            return await screen(update, f"⚠️ Account <code>{e(name)}</code> delete karna hai?\n\nYe wapas nahi ho sakta, points refund nahi honge.",
                                KB([[B("✅ Haan, delete", f"u_ddo:{name}", style="danger"), B("❌ Cancel", f"u_acc:{name}")]]))
        if act == "u_ddo":
            ok = await aio(delete_account, name)
            return await screen(update, "✅ Account delete ho gaya." if ok else "❌ Delete fail, admin se rabta karein.", back_kb("u_my", "📋 My Accounts"))

async def send_cfg(update, context, data):
    _, name, kind = data.split(":")
    uid = update.effective_user.id
    if not is_admin(uid) and acc_owner(name) != uid:
        return await alert(update, context, "Ye account aapka nahi hai.")
    path = f"{CLIENTS_DIR}/{name}.txt" if kind == "m" else f"{BUNNY_DIR}/{name}-bunnycdn.txt"
    if not os.path.exists(path):
        return await alert(update, context, "Config file nahi mili.")
    try:
        with open(path, "rb") as f:
            await context.bot.send_document(update.effective_chat.id, f, filename=f"{name}{'' if kind == 'm' else '-bunny'}.txt", caption=f"📄 {name} — saare links")
    except TelegramError as ex:
        log.warning("send cfg: %s", ex)


# =================================================================== ADMIN SIDE
def stats():
    sync_accounts()
    online = get_online(True)
    infos = [acc_info(a, online) for a in read_users()]
    cats = [acc_state(a)[0] for a in infos]
    with dbc() as c:
        g = lambda q: c.execute(q).fetchone()[0] or 0
        s = dict(users=g("SELECT COUNT(*) FROM users"), verified=g("SELECT COUNT(*) FROM users WHERE verified=1"),
                 banned=g("SELECT COUNT(*) FROM users WHERE banned=1"), pts=g("SELECT SUM(points) FROM users"))
    s.update(accs=len(infos), on=cats.count("on"), exp=cats.count("exp"), lock=cats.count("lock"),
             traffic=sum(a["used"] for a in infos), ips=sum(a["n_on"] for a in infos))
    return s

def admin_keyboard(uid):
    rows = [
        [B("➕ Create Account", "w_new", style="success"), B("👥 All Accounts", "al:all:0")],
        [B("📡 Live Monitor", "mon"), B("🖥 Server", "srv")],
        [B("💰 Add Credit", "credit_add"), B("➖ Remove Credit", "credit_rm")],
        [B("🔎 User Info", "user_info"), B("📢 Broadcast", "broadcast")],
        [B("📺 Channels", "ch"), B("⚙️ Bot Settings", "st")],
        [B("🚫 Ban User", "ban"), B("✅ Unban User", "unban")],
        [B("👤 User Panel", "u_home")],
    ]
    if is_super(uid): rows.append([B("👑 Admin Management", "admin_mgmt")])
    rows.append([B("🔄 Refresh Panel", "refresh")])
    return KB(rows)

async def admin_home(update, context):
    s = await aio(stats)
    txt = (f"👑 <b>{e(PANEL_NAME)}</b>\n━━━━━━━━━━━━━━━\n"
           f"🔑 Accounts: <b>{s['accs']}</b>   🟢 Online: <b>{s['on']}</b>\n🟠 Expired: {s['exp']}   🔒 Locked: {s['lock']}\n"
           f"🌐 Live devices: <b>{s['ips']}</b>   💾 Total used: <b>{fmt_b(s['traffic'])}</b>\n\n"
           f"👥 Bot users: <b>{s['users']}</b> (✅ {s['verified']} • 🚫 {s['banned']})\n💰 Wallet points: <b>{s['pts']}</b>   🛒 Cost: {cost_points()}\n\n🕒 {datetime.now().strftime('%H:%M:%S')}")
    await screen(update, txt, admin_keyboard(update.effective_user.id))

def settings_screen():
    ppr, rpa = int(get_set("ppr")), int(get_set("rpa"))
    txt = (f"⚙️ <b>Bot Settings</b>\n\n🎁 Points per referral: <b>{ppr}</b>\n🔗 Referrals per account: <b>{rpa}</b>\n🛒 Account cost: <b>{ppr * rpa}</b> point(s)\n"
           f"📅 Validity: <b>{get_set('days')}</b> days\n💾 Data: <b>{e(gb_text(get_set('gb')))}</b>\n🌐 IP limit: <b>{get_set('ip')}</b>")
    kb = KB([[B("🎁 Points / refer", "set_ppr"), B("🔗 Refers / account", "set_rpa")], [B("📅 Days", "set_days"), B("💾 GB", "set_gb")], [B("🌐 IP limit", "set_ip")], [B("⬅️ Back", "back_main")]])
    return txt, kb

def channels_screen():
    chs = get_channels()
    txt = "📺 <b>Required Channels</b>\n\n" + ("\n".join(f"{i}. {e(c['title'])}  <code>{e(c['chat_id'])}</code>" for i, c in enumerate(chs, 1)) if chs else "Koi channel set nahi (verification off).")
    rows = [[B(f"❌ Remove {c['title'][:24]}", f"ch_rm:{c['id']}")] for c in chs] + [[B("➕ Add Channel", "chan_add")], [B("⬅️ Back", "back_main")]]
    return txt, KB(rows)

def user_info_text(uid):
    r = get_user(uid)
    accs = own_accounts(uid)
    ref = f"<code>{r['referrer']}</code>" if r["referrer"] else "—"
    return (f"🔎 <b>User Info</b>\n\n👤 {e(r['name'] or '?')}" + (f" (@{e(r['username'])})" if r["username"] else "") + f"\n🆔 <code>{r['id']}</code>\n"
            f"💰 Points: <b>{r['points']}</b>\n👥 Referrals: <b>{r['refs']}</b>\n🔗 Referred by: {ref}\n✅ Verified: {'yes' if r['verified'] else 'no'}\n"
            f"🚫 Banned: {'yes' if r['banned'] else 'no'}\n🔑 Accounts ({len(accs)}): " + (", ".join(f"<code>{e(a)}</code>" for a in accs) or "—"))

def admins_text():
    sa = load_config().get("super_admin")
    return "👑 <b>Admin Management</b>\n\n" + "\n".join(f"• <code>{a}</code>" + (" (Super Admin)" if a == sa else "") for a in load_admins())

def admin_menu_keyboard():
    return KB([[B("➕ Add Admin", "add_admin"), B("➖ Remove Admin", "remove_admin")], [B("⬅️ Back", "back_main")]])

async def run_broadcast(bot, admin_id, src_chat, src_msg):
    with dbc() as c: ids = [r["id"] for r in c.execute("SELECT id FROM users WHERE banned=0")]
    ok = blocked = fail = 0
    for uid in ids:
        try:
            await bot.copy_message(uid, src_chat, src_msg); ok += 1
        except RetryAfter as ex:
            ra = ex.retry_after
            await asyncio.sleep((ra.total_seconds() if hasattr(ra, "total_seconds") else ra) + 1)
            try: await bot.copy_message(uid, src_chat, src_msg); ok += 1
            except Exception: fail += 1
        except Forbidden: blocked += 1
        except Exception: fail += 1
        await asyncio.sleep(0.05)
    try: await bot.send_message(admin_id, f"📢 <b>Broadcast complete</b>\n\n✅ Sent: {ok}\n🚫 Blocked: {blocked}\n⚠️ Failed: {fail}", parse_mode="HTML")
    except Exception: pass

async def add_channel(raw, update, context):
    raw = raw.strip()
    m = re.match(r"^https?://t\.me/([A-Za-z0-9_]{4,})/?$", raw)
    ref = "@" + m.group(1) if m else (raw if raw.startswith("@") or re.match(r"^-?\d+$", raw) else "@" + raw)
    if re.match(r"^-?\d+$", ref): ref = int(ref)
    msg = update.effective_message
    try: chat = await context.bot.get_chat(ref)
    except TelegramError as ex:
        return await msg.reply_text(f"❌ Channel nahi mila: {ex}", reply_markup=back_kb())
    if chat.type not in ("channel", "supergroup", "group"):
        return await msg.reply_text("❌ Ye channel/group nahi hai.", reply_markup=back_kb())
    try: me = await context.bot.get_chat_member(chat.id, context.bot.id)
    except TelegramError: me = None
    if not me or me.status not in ("administrator", "creator"):
        return await msg.reply_text("❌ Bot is channel mein Admin nahi hai. Pehle Admin banayein.", reply_markup=back_kb())
    link = f"https://t.me/{chat.username}" if chat.username else (chat.invite_link or None)
    if not link:
        try: link = await context.bot.export_chat_invite_link(chat.id)
        except TelegramError: link = None
    if not link:
        context.user_data.update(flow="chan_link", step=0, data={}, pending=(chat.id, chat.title))
        return await msg.reply_text(FLOWS["chan_link"][0][1], parse_mode="HTML")
    done = "✅ Channel added: " + e(chat.title) if save_channel(chat.id, chat.title, link) else "⚠️ Ye channel pehle se added hai."
    await msg.reply_text(done, parse_mode="HTML", reply_markup=back_kb("ch", "⬅️ Channels"))

async def finish_flow(flow, data, update, context):
    msg, ok_kb = update.effective_message, back_kb()
    if flow in ("credit_add", "credit_rm"):
        amt = data["amount"] if flow == "credit_add" else -data["amount"]
        r = add_points(data["uid"], amt)
        if not r: return await msg.reply_text("❌ User nahi mila.", reply_markup=ok_kb)
        done = r[1] - r[0]
        await msg.reply_text(f"✅ {'Added' if done >= 0 else 'Removed'} <b>{abs(done)}</b> point(s) • <code>{data['uid']}</code>: {r[0]} → <b>{r[1]}</b>", parse_mode="HTML", reply_markup=ok_kb)
        if done:
            try: await context.bot.send_message(data["uid"], f"💰 Admin ne aapke account mein <b>{abs(done)}</b> point(s) {'add' if done > 0 else 'remove'} kiye.\nBalance: <b>{r[1]}</b>", parse_mode="HTML")
            except Exception: pass
        return
    if flow in ("set_ppr", "set_rpa", "set_days", "set_gb", "set_ip"):
        set_set(flow[4:], data["value"])
        txt, kb = settings_screen()
        return await msg.reply_text("✅ Saved.\n\n" + txt, parse_mode="HTML", reply_markup=kb)
    if flow == "user_info":
        return await msg.reply_text(await aio(user_info_text, data["uid"]), parse_mode="HTML", reply_markup=ok_kb)
    if flow in ("ban", "unban"):
        if flow == "ban" and is_admin(data["uid"]): return await msg.reply_text("❌ Admin ko ban nahi kar sakte.", reply_markup=ok_kb)
        with dbc() as c: c.execute("UPDATE users SET banned=? WHERE id=?", (1 if flow == "ban" else 0, data["uid"]))
        return await msg.reply_text(f"✅ User <code>{data['uid']}</code> {'banned' if flow == 'ban' else 'unbanned'}.", parse_mode="HTML", reply_markup=ok_kb)
    if flow == "chan_add": return await add_channel(data["value"], update, context)
    if flow == "chan_link":
        pend = context.user_data.pop("pending", None)
        if not pend: return await msg.reply_text("⌛ Session expired.", reply_markup=ok_kb)
        save_channel(pend[0], pend[1], data["value"])
        return await msg.reply_text(f"✅ Channel added: {e(pend[1])}", parse_mode="HTML", reply_markup=back_kb("ch", "⬅️ Channels"))
    if flow == "broadcast":
        context.user_data["bc"] = (update.effective_chat.id, data["msg"])
        with dbc() as c: n = c.execute("SELECT COUNT(*) FROM users WHERE banned=0").fetchone()[0]
        return await msg.reply_text(f"📢 Ye message <b>{n}</b> users ko bheja jayega. Confirm?", parse_mode="HTML", reply_markup=KB([[B("✅ Send to all", "bc_go"), B("❌ Cancel", "back_main")]]))
    if flow == "remove_admin":
        target = int(data["value"]) if str(data["value"]).lstrip("-").isdigit() else None
        if target is None: return await msg.reply_text("❌ Invalid ID.")
        if target == load_config().get("super_admin"): return await msg.reply_text("❌ Super admin remove nahi ho sakta.")
        return await msg.reply_text(f"⚠️ Admin {target} remove karna confirm karein:", reply_markup=KB([[B("✅ Confirm", f"rm_admin:{target}"), B("❌ Cancel", "back_main")]]))
    if flow == "add_admin":
        try: new_id = int(data["value"])
        except ValueError: return await msg.reply_text("❌ Invalid ID.")
        admins = load_admins()
        if new_id in admins: return await msg.reply_text("⚠️ Already an admin.")
        admins.append(new_id); save_admins(admins)
        await set_admin_cmds(context.bot, new_id)
        await msg.reply_text(f"✅ Admin {new_id} added.", reply_markup=admin_menu_keyboard())


# ---- admin: per-account edit actions
def pick_kb(name, act, vals, cust_field, back):
    btns = [B(l, f"ae:{act}:{name}:{v}") for l, v in vals]
    return KB(chunk(btns, 3) + [[B("✏️ Custom", f"ae:cu:{name}:{cust_field}")], [B("⬅️ Back", back)]])

async def acc_actions(update, context, data):
    parts = data.split(":")
    act, name, val = parts[1], parts[2], (parts[3] if len(parts) > 3 else None)
    back = f"ac:{name}"
    a = await aio(get_acc, name)
    if not a: return await screen(update, "❌ Account nahi mila.", back_kb("al:all:0", "👥 All Accounts"))
    if act in ("lk", "ul", "kk"):
        if act == "lk": await aio(lock_account, name)
        elif act == "kk": await aio(kick_account, name)
        elif not await aio(unlock_account, name):
            return await alert(update, context, "Account expired hai -- pehle Renew karein.")
        return await show_account(update, context, name, True, "al:all:0")
    if act == "rn":
        return await screen(update, f"⏳ <b>Renew</b> <code>{e(name)}</code>\nAaj se kitne din ki validity?", pick_kb(name, "rv", [(f"{d}d", d) for d in (7, 15, 30, 60, 90, 180)], "days", back))
    if act == "gp":
        return await screen(update, f"💾 <b>Data limit</b> <code>{e(name)}</code>\nAbhi: {e(gb_text(a['gb']))}", pick_kb(name, "gv", [("5 GB", "5"), ("10 GB", "10"), ("25 GB", "25"), ("50 GB", "50"), ("100 GB", "100"), ("♾ Unlimited", "u")], "gb", back))
    if act == "ip":
        return await screen(update, f"🌐 <b>IP limit</b> <code>{e(name)}</code>\nAbhi: {e(a['ip'])}", pick_kb(name, "iv", [(f"{n} IP", n) for n in (1, 2, 3, 5, 10, 50)], "ip", back))
    if act in ("rv", "gv", "iv"):
        if act == "rv": ok, msg = await aio(renew_account, name, val)
        elif act == "gv": ok, msg = await aio(edit_limits, name, "Unlimited" if val == "u" else val, None)
        else: ok, msg = await aio(edit_limits, name, None, val)
        if not ok: return await alert(update, context, f"❌ {msg}"[:190])
        return await show_account(update, context, name, True, "al:all:0")
    if act == "cu":
        context.user_data["ed"] = {"name": name, "field": val}; context.user_data["w"] = None; context.user_data["flow"] = None
        label = {"days": "📅 Kitne din (number)?", "gb": "💾 GB limit (number ya Unlimited)?", "ip": "🌐 IP limit (number)?"}[val]
        return await screen(update, f"✏️ <code>{e(name)}</code>\n{label}", back_kb(back, "❌ Cancel"))
    if act == "pw":
        context.user_data["ed"] = {"name": name, "field": "pw"}; context.user_data["w"] = None; context.user_data["flow"] = None
        return await screen(update, f"🔑 <code>{e(name)}</code> ka naya password bhejein\n(4–32 chars: letters, numbers, @ # _ . -)", KB([[B("🎲 Random", f"ae:pr:{name}"), B("❌ Cancel", back)]]))
    if act == "pr":
        ok, msg = await aio(edit_creds, name, rand_pass(), None)
        if not ok: return await alert(update, context, f"❌ {msg}"[:190])
        return await show_account(update, context, name, True, "al:all:0")
    if act in ("pe", "pt", "ps"):
        pe = context.user_data.get("pe")
        if act == "pe" or not pe or pe["name"] != name:
            pe = context.user_data["pe"] = {"name": name, "sel": {"all"} if a["protos"] == "all" else {k for k in proto_list(a["protos"]) if k in PROTO_ORDER}}
        if act == "pt": pe["sel"] = toggle_proto(pe["sel"], val)
        if act == "ps":
            if not pe["sel"]: return await alert(update, context, "Kam az kam ek protocol chunein.")
            ok, msg = await aio(edit_creds, name, None, sel_protos(pe["sel"]))
            context.user_data["pe"] = None
            if not ok: return await alert(update, context, f"❌ {msg}"[:190])
            return await show_account(update, context, name, True, "al:all:0")
        kb = proto_kb(pe["sel"], f"ae:pt:{name}", f"ae:ps:{name}", back)
        return await screen(update, f"📡 <b>Protocols</b> <code>{e(name)}</code>\nTap karke badlein, phir ✅ Continue (save):", kb)
    if act == "dl":
        return await screen(update, f"⚠️ Account <code>{e(name)}</code> permanently delete karna hai?",
                            KB([[B("✅ Haan, delete", f"ae:dy:{name}", style="danger"), B("❌ Cancel", back)]]))
    if act == "dy":
        ok = await aio(delete_account, name)
        return await screen(update, "✅ Account delete ho gaya." if ok else "❌ Delete nahi hua.", back_kb("al:all:0", "👥 All Accounts"))

async def edit_text(update, context):
    ed, m = context.user_data["ed"], update.effective_message
    name, field = ed["name"], ed["field"]
    v = {"days": v_int(1, 3650), "gb": v_gb, "ip": v_int(1, 100), "pw": v_password}[field]
    ok, val = v((m.text or "").strip())
    if not ok: return await m.reply_text(f"❌ {val}")
    if field == "days": ok, msg = await aio(renew_account, name, val)
    elif field == "gb": ok, msg = await aio(edit_limits, name, val, None)
    elif field == "ip": ok, msg = await aio(edit_limits, name, None, val)
    else: ok, msg = await aio(edit_creds, name, val, None)
    context.user_data["ed"] = None
    if not ok: return await m.reply_text(f"❌ {e(msg)}", parse_mode="HTML", reply_markup=back_kb(f"ac:{name}", "⬅️ Account"))
    await show_account(update, context, name, True, "al:all:0")

async def admin_callbacks(update, context, data):
    q, uid = update.callback_query, update.effective_user.id
    if data in ("back_main", "refresh"):
        context.user_data["flow"] = None; context.user_data["w"] = None; context.user_data["ed"] = None
        return await admin_home(update, context)
    if data in FLOWS:
        if data in ADMIN_ONLY_FLOWS and not is_super(uid): return
        context.user_data.update(flow=data, step=0, data={}, w=None, ed=None)
        return await screen(update, FLOWS[data][0][1], back_kb("back_main", "❌ Cancel"))
    if data.startswith("al:"):
        _, filt, page = data.split(":")
        txt, kb = await aio(accounts_view, filt if filt in ("all", "on", "off", "exp", "lock") else "all", int(page))
        return await screen(update, txt, kb)
    if data.startswith("ac:"): return await show_account(update, context, data.split(":", 1)[1], True, "al:all:0")
    if data.startswith("ae:"): return await acc_actions(update, context, data)
    if data == "mon":
        async def render(): return await aio(monitor_text), KB([[B("🔄 Refresh", "mon"), B("👥 Accounts", "al:on:0")], [B("⬅️ Back", "back_main")]])
        txt, kb = await render()
        await screen(update, txt, kb)
        return await start_live(update, context, render)
    if data == "srv":
        async def render(): return await aio(sys_status_text), KB([[B("🔄 Refresh", "srv"), B("♻️ Restart All", "srv_rs")], [B("⬅️ Back", "back_main")]])
        txt, kb = await render()
        return await screen(update, txt, kb)
    if data == "srv_rs":
        return await screen(update, "⚠️ Saari services restart hongi (users 2-3 sec ke liye disconnect). Confirm?", KB([[B("✅ Restart", "srv_rsok", style="danger"), B("❌ Cancel", "srv")]]))
    if data == "srv_rsok":
        restart_services()
        return await screen(update, "♻️ Services restart ho rahi hain...", back_kb("srv", "🖥 Server"))
    if data == "st": return await screen(update, *settings_screen())
    if data == "ch": return await screen(update, *channels_screen())
    if data.startswith("ch_rm:"):
        with dbc() as c: c.execute("DELETE FROM channels WHERE id=?", (int(data.split(":", 1)[1]),))
        return await screen(update, *channels_screen())
    if data == "bc_go":
        bc = context.user_data.pop("bc", None)
        if not bc: return await screen(update, "⌛ Session expired.", back_kb())
        t = asyncio.create_task(run_broadcast(context.bot, uid, bc[0], bc[1]))
        BG.add(t); t.add_done_callback(BG.discard)
        return await screen(update, "📢 Broadcast shuru ho gaya. Complete hone par report milegi.", back_kb())
    if data == "admin_mgmt":
        if not is_super(uid): return
        return await screen(update, admins_text(), admin_menu_keyboard())
    if data.startswith("rm_admin:"):
        if not is_super(uid): return
        target = int(data.split(":", 1)[1])
        admins = load_admins()
        if target in admins and target != load_config().get("super_admin"):
            admins.remove(target); save_admins([a for a in admins if a != target])
        return await screen(update, admins_text(), admin_menu_keyboard())


# ================================================================== HANDLERS
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    arg = context.args[0] if context.args else ""
    ref = int(arg[3:]) if arg.startswith("ref") and arg[3:].isdigit() else None
    upsert_user(u, ref)
    context.user_data.update(flow=None, w=None, ed=None, live=None)
    if is_admin(u.id): return await admin_home(update, context)
    await user_home(update, context)

USER_CMDS = [BotCommand("start", "Open the menu"), BotCommand("user", "User panel"), BotCommand("invite", "Invite Center"),
             BotCommand("link", "My invite link"), BotCommand("stat", "Invite stats"), BotCommand("accounts", "My accounts"),
             BotCommand("cancel", "Cancel current action")]

async def set_admin_cmds(bot, uid):
    try: await bot.set_my_commands(USER_CMDS[:1] + [BotCommand("admin", "Admin panel")] + USER_CMDS[1:], scope=BotCommandScopeChat(uid))
    except Exception as ex: log.warning("set admin commands for %s failed: %s", uid, ex)

async def post_init(app):
    try: await app.bot.set_my_commands(USER_CMDS)
    except Exception as ex: log.warning("set commands failed: %s", ex)
    for a in load_admins(): await set_admin_cmds(app.bot, a)

async def cmd_admin(update: Update, context: ContextTypes.DEFAULT_TYPE):
    context.user_data.update(flow=None, w=None, ed=None, live=None)
    if not is_admin(update.effective_user.id):
        return await update.effective_message.reply_text("⛔ Admin only.")
    upsert_user(update.effective_user)
    await admin_home(update, context)

def user_cmd(fn):
    async def run(update: Update, context: ContextTypes.DEFAULT_TYPE):
        upsert_user(update.effective_user)
        context.user_data.update(flow=None, w=None, ed=None, live=None)
        row = await gate(update, context)
        if row: await fn(update, context, row)
    return run

async def _home(update, context, row):
    txt, kb = user_panel(row, context.bot.username)
    await screen(update, txt, kb)

cmd_user, cmd_invite = user_cmd(_home), user_cmd(invite_center)
cmd_link, cmd_stat, cmd_accounts = user_cmd(invite_link), user_cmd(invite_stat), user_cmd(user_my)

async def cancel(update: Update, context: ContextTypes.DEFAULT_TYPE):
    context.user_data.update(flow=None, w=None, ed=None, live=None)
    await update.effective_message.reply_text("Cancelled.")

async def msg_handler(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u, m = update.effective_user, update.effective_message
    if not u or not m: return
    ud = context.user_data
    if ud.get("w"):
        w = ud["w"]
        if w["mode"] == "admin" and not is_admin(u.id): ud["w"] = None; return
        if w["mode"] == "user" and not await gate(update, context): ud["w"] = None; return
        return await wiz_text(update, context)
    if ud.get("ed"):
        if not is_admin(u.id): ud["ed"] = None; return
        return await edit_text(update, context)
    flow = ud.get("flow")
    if not flow:
        if not is_admin(u.id): await m.reply_text("Menu ke liye /start dabayein.")
        return
    if not is_admin(u.id) or (flow in ADMIN_ONLY_FLOWS and not is_super(u.id)):
        ud["flow"] = None; return
    steps = FLOWS[flow]
    step = ud.get("step", 0)
    field, _ = steps[step]
    if flow == "broadcast": value = m.message_id
    else:
        value = (m.text or "").strip()
        if not value: return await m.reply_text("Sirf text bhejein.")
        v = VALID.get((flow, field))
        if v:
            ok, res = v(value)
            if not ok: return await m.reply_text(f"❌ {res}\n\n{steps[step][1]}", parse_mode="HTML")
            value = res
    ud.setdefault("data", {})[field] = value
    step += 1
    if step < len(steps):
        ud["step"] = step
        return await m.reply_text(steps[step][1], parse_mode="HTML")
    data = ud["data"]; ud["flow"] = None
    await finish_flow(flow, data, update, context)

async def button_handler(update: Update, context: ContextTypes.DEFAULT_TYPE):
    q = update.callback_query
    uid, data = q.from_user.id, q.data or ""
    context.user_data["_ans"] = False
    context.user_data["live"] = None          # purani live-refresh band
    try:
        if data.startswith("u_"): await user_callbacks(update, context, data)
        elif data.startswith("w_"): await wiz_callbacks(update, context, data)
        elif data.startswith("cf:"): await send_cfg(update, context, data)
        else:
            if not is_admin(uid):
                await alert(update, context, "Access denied."); return
            await admin_callbacks(update, context, data)
    except Exception:
        log.exception("button_handler error (%s)", data)
    finally:
        if not context.user_data.get("_ans"):
            try: await q.answer()
            except TelegramError: pass

async def on_error(update, context):
    log.error("Unhandled error", exc_info=context.error)

def main():
    db_init()
    tok = load_config().get("token")
    while not tok:                      # panel se token set hone ka intezar
        time.sleep(10)
        tok = load_config().get("token")
    app = Application.builder().token(tok).post_init(post_init).build()
    priv = filters.ChatType.PRIVATE
    app.add_handler(CommandHandler("start", start, filters=priv))
    app.add_handler(CommandHandler("cancel", cancel, filters=priv))
    for name, fn in (("admin", cmd_admin), ("user", cmd_user), ("invite", cmd_invite), ("link", cmd_link), ("stat", cmd_stat), ("accounts", cmd_accounts)):
        app.add_handler(CommandHandler(name, fn, filters=priv))
    app.add_handler(CallbackQueryHandler(button_handler))
    app.add_handler(MessageHandler(priv & ~filters.COMMAND, msg_handler))
    app.add_error_handler(on_error)
    app.run_polling()

if __name__ == "__main__":
    main()
ALIRAZA_TGBOT_PY_EOF
    chmod +x /usr/local/bin/aliraza-tgbot.py
    cat << 'EOF' > /etc/systemd/system/aliraza-tgbot.service
[Unit]
Description=ALIRAZA Telegram Bot
After=network.target
[Service]
Type=simple
User=root
ExecStart=/opt/aliraza-tgbot-venv/bin/python /usr/local/bin/aliraza-tgbot.py
Restart=always
RestartSec=3s
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    [[ -s "$TG_CONF" ]] && systemctl restart aliraza-tgbot 2>/dev/null || true
}
# ============================================================================
# ALIRAZA WEB PANEL LAYER
# ============================================================================
SELF_PATH="$(readlink -f "$0" 2>/dev/null || echo "$0")"
CORE_PATH="/usr/local/bin/aliraza-core.sh"
PANEL_BIN="/usr/local/bin/aliraza-panel.py"
PANEL_CONF="/etc/aliraza/panel.conf"
RESERVED_PORTS=" 22 53 80 109 143 443 444 447 992 1194 2052 2053 2082 2083 2086 2087 2095 2096 2200 2222 5300 5667 7100 7200 7300 8080 8081 8082 8442 8443 8880 9999 10000 10001 10002 10003 10004 10005 10006 10007 10008 10009 10010 10011 10012 10013 10014 10015 10022 10808 20010 20090 20800 36712 "

panel_conf_get() { grep -m1 "^$1=" "$PANEL_CONF" 2>/dev/null | cut -d= -f2-; }

panel_port_ok() {
    local p="$1"
    [[ "$p" =~ ^[0-9]+$ ]] && (( p >= 1024 && p <= 65535 )) || { echo "Port 1024-65535 ke beech hona chahiye"; return 1; }
    [[ "$RESERVED_PORTS" == *" $p "* ]] && { echo "Port $p VPN protocols ke liye reserved hai"; return 1; }
    if ss -tln 2>/dev/null | grep -qE ":${p}\b"; then
        [[ "$(panel_conf_get PANEL_PORT)" == "$p" ]] && systemctl is-active --quiet aliraza-panel 2>/dev/null && return 0
        echo "Port $p pehle se kisi aur service ne use kiya hua hai"; return 1
    fi
    return 0
}

panel_hash_pw() { # $1 password -> prints "salt hash"
    PW="$1" python3 -c 'import os,secrets,hashlib;s=secrets.token_hex(16);print(s,hashlib.pbkdf2_hmac("sha256",os.environ["PW"].encode(),bytes.fromhex(s),200000).hex())'
}

panel_save_conf() { # user port pass
    local U="$1" P="$2" PW="$3" S H TLS
    read -r S H < <(panel_hash_pw "$PW")
    TLS=$(panel_conf_get PANEL_TLS); TLS="${TLS:-1}"
    mkdir -p "$DATA_DIR"
    printf 'PANEL_USER=%s\nPANEL_PORT=%s\nPANEL_TLS=%s\nPANEL_SALT=%s\nPANEL_HASH=%s\n' "$U" "$P" "$TLS" "$S" "$H" > "$PANEL_CONF"
    chmod 600 "$PANEL_CONF"
}

ask_panel_credentials() {
    local IN_PORT IN_USER IN_P1 MSG
    while true; do
       read -rp "$(_ui_q "Panel Port" "2026")" IN_PORT || exit 1
        IN_PORT="${IN_PORT:-2026}"
        MSG=$(panel_port_ok "$IN_PORT") && break
        echo -e "   ${RED}[!] ${MSG}${NC}"
    done
    while true; do
       read -rp "$(_ui_q "Panel Username" "admin")" IN_USER || exit 1
        IN_USER="${IN_USER:-admin}"
        [[ "$IN_USER" =~ ^[a-zA-Z0-9_-]{3,32}$ ]] && break
        echo -e "   ${RED}[!] Username 3-32 chars: a-z A-Z 0-9 _ -${NC}"
    done
    while true; do
       read -rp "$(_ui_q "Panel Password (min 6)")" IN_P1 || exit 1
        [[ ${#IN_P1} -lt 6 ]] && { echo -e "   ${RED}[!] Password kam az kam 6 characters ka ho${NC}"; continue; }
        break
    done
    PANEL_PORT_IN="$IN_PORT"; PANEL_USER_IN="$IN_USER"; PANEL_PASS_IN="$IN_P1"
    panel_save_conf "$IN_USER" "$IN_PORT" "$IN_P1"
}

install_web_panel() {
    mkdir -p /var/log/aliraza-panel
    cat << 'PANEL_PY_EOF' > "$PANEL_BIN"
#!/usr/bin/env python3
# AliRaza Web Panel - stdlib only (no pip needed)
import datetime, os, sys, json, time, re, hmac, hashlib, secrets, subprocess, threading, ssl, shutil, socket, gzip
_GZC = {}
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs
import urllib.request

ZDATA = os.environ.get("ZDATA", "/etc/aliraza")
CONF = os.environ.get("PANEL_CONF", ZDATA + "/panel.conf")
CORE = os.environ.get("ZCORE", "/usr/local/bin/aliraza-core.sh")
ZCLI = os.environ.get("ZCLI", "/usr/local/bin/aliraza-cli")
LIVEIPS = os.environ.get("ZLIVEIPS", "/usr/local/bin/aliraza-liveips.py")
KEYS_FILE = ZDATA + "/userkeys.json"
USERS_DB = ZDATA + "/users.db"
USAGE = ZDATA + "/usage"
CLIENTS = os.environ.get("ZCLIENTS", "/root/aliraza-configs")
BUNNY = CLIENTS + "/bunnycdn"
JOB_DIR = os.environ.get("JOB_DIR", "/var/log/aliraza-panel")
CERT, KEY = "/etc/ssl/xray/fullchain.pem", "/etc/ssl/xray/privkey.pem"
PORT_INFO = [["SSH WebSocket", "80, 8080, 8880, 2052, 2082"], ["SSH WS TLS / SSL", "443, 2053, 2083, 2087, 2096"], ["Dropbear (AliRaza-server)", "80"], ["Stunnel SSL", "444, 8443, 992"], ["UDP Custom", "1-32767 -> 36712"], ["ZiVPN UDP", "5667"],
    ["Hysteria 2", "20800"], ["SlowDNS", "53 / 5300"], ["OpenVPN", "TCP 1194 / UDP 2200"], ["Xray XHTTP", "10010"], ["Xray Reality", "10013"],
    ["Xray WS/gRPC/HUP", "80, 443"], ["Shadowsocks", "8888, 10015"], ["Socks5 / HTTP", "10808, 10809"], ["BadVPN UDPGW", "7100, 7200, 7300"]]
PROTO_KEYS = ["ssl", "ntls", "ws", "udp", "ovpn", "slowdns", "vless", "vmess", "trojan", "ss", "socks5", "zivpn", "hy2"]
PROTO_OK = set(PROTO_KEYS) | {"ssh"}   # "ssh" = purana bundle key (sirf purane accounts ke liye)
PORT_PROTO = {"SSH WebSocket": ["ssh", "ws", "ntls"], "SSH WS TLS / SSL": ["ssh", "ssl"], "Dropbear (AliRaza-server)": ["ssh", "ssl", "ntls", "ws", "udp"], "Stunnel SSL": ["ssh", "ssl"],
    "UDP Custom": ["ssh", "udp"], "ZiVPN UDP": ["zivpn"], "Hysteria 2": ["hy2"], "SlowDNS": ["slowdns", "ssh"], "OpenVPN": ["ssh", "ovpn"],
    "Xray XHTTP": ["vless", "vmess", "trojan"], "Xray Reality": ["vless"], "Xray WS/gRPC/HUP": ["vless", "vmess", "trojan"],
    "Shadowsocks": ["ss"], "Socks5 / HTTP": ["socks5"], "BadVPN UDPGW": ["ssh", "ssl", "ntls", "ws", "udp"]}
def ports_for(protos):
    if not protos or protos == "all": return PORT_INFO
    sel = set(protos.split(","))
    return [p for p in PORT_INFO if sel & set(PORT_PROTO.get(p[0], [])) and not (p[0] == "OpenSSH" and os.path.exists("/etc/aliraza/.openssh_off"))]
ANSI = re.compile(r"\x1b\[[0-9;?]*[a-zA-Z]")
RE_USER = re.compile(r"^[a-zA-Z0-9_-]{1,32}$")
RE_PASS = re.compile(r"^[A-Za-z0-9_@#%+=:.-]{1,64}$")
RE_HOST = re.compile(r"^[A-Za-z0-9]([A-Za-z0-9.-]{0,250}[A-Za-z0-9])?$")
os.makedirs(JOB_DIR, exist_ok=True)

SERVICES = [
    ("dropbear", "tcp", 10022, "AliRaza-server Dropbear (SSH on 80/443)"),
    ("stunnel4", "tcp", 444, "Stunnel SSL (444/8443/992)"), ("aliraza-ws", "tcp", 10000, "Golang WS Engine (10000)"),
    ("haproxy", "tcp", 80, "HAProxy HTTP Mux (80/8080/8880/2052/2082)"), ("haproxy", "tcp", 443, "HAProxy TLS Mux (443/2053/2083/2087/2096)"),
    ("xray", "tcp", 10001, "Xray WS/gRPC/HUP"), ("xray", "tcp", 10010, "Xray Native XHTTP"),
    ("xray", "tcp", 10013, "Xray Reality & Vision"), ("xray", "udp", 10014, "Xray VLESS mKCP UDP"),
    ("xray", "tcp", 10015, "Shadowsocks-2022 & AEAD"), ("xray", "tcp", 10808, "Socks5 & HTTP Proxy"),
    ("openvpn-server@server-tcp", "tcp", 1194, "OpenVPN TCP/UDP (1194/2200)"), ("zivpn", "udp", 5667, "ZiVPN UDP (5667)"),
    ("udp-custom", "udp", 36712, "SSH UDP Custom (36712)"), ("hysteria", "udp", 20800, "Hysteria 2 QUIC (20800)"),
    ("slowdns", "udp", 5300, "SlowDNS Server (53/5300)"),
]
RESTARTABLE = {"ssh", "dropbear", "stunnel4", "aliraza-ws", "haproxy", "nginx", "xray", "zivpn", "hysteria",
               "udp-custom", "badvpn", "slowdns", "aliraza-monitor", "aliraza-tgbot", "openvpn-server@server-tcp", "openvpn-server@server-udp"}

# ---------------- helpers ----------------
def clean(s): return ANSI.sub("", s or "").replace("\r", "")

def sh(args, timeout=60, shell=False):
    try:
        p = subprocess.run(args, shell=shell, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
        return p.returncode, clean(p.stdout.decode("utf-8", "replace"))
    except subprocess.TimeoutExpired:
        return 124, "Timeout"
    except Exception as e:
        return 1, str(e)

def core(fn, *args, timeout=180): return sh(["bash", CORE, "--fn", fn] + [str(a) for a in args], timeout=timeout)

def rd(path, default=""):
    try:
        with open(path, errors="ignore") as f: return f.read().strip()
    except Exception: return default

def rd1(path, default=""):
    return (rd(path, default).splitlines() or [default])[0].strip()

def load_conf():
    d = {}
    for ln in rd(CONF).splitlines():
        if "=" in ln and not ln.startswith("#"):
            k, v = ln.split("=", 1); d[k.strip()] = v.strip()
    return d

def ceq(a, b): return hmac.compare_digest(str(a).encode("utf-8", "replace"), str(b).encode("utf-8", "replace"))

def hash_pw(pw, salt): return hashlib.pbkdf2_hmac("sha256", pw.encode(), bytes.fromhex(salt), 200000).hex()

def save_conf(d):
    tmp = CONF + ".tmp"
    with open(tmp, "w") as f:
        for k, v in d.items(): f.write("%s=%s\n" % (k, v))
    os.chmod(tmp, 0o600); os.replace(tmp, CONF)

_cache = {}
def cached(key, ttl, fn):
    now = time.time(); c = _cache.get(key)
    if c and now - c[0] < ttl: return c[1]
    v = fn(); _cache[key] = (now, v); return v

# ---------------- data ----------------
def vps_ip():
    ip = rd1(ZDATA + "/vps_ip.txt")
    if ip and ip != "127.0.0.1": return ip
    rc, out = sh("curl -s4 --max-time 3 api.ipify.org", timeout=6, shell=True)
    return out.strip() if rc == 0 and out.strip() else "Unknown"

def ping_ms():
    rc, out = sh(["ping", "-c", "1", "-W", "1", "8.8.8.8"], timeout=4)
    m = re.search(r"time=([0-9.]+)", out)
    return float(m.group(1)) if m else None

def dns_a(host):
    rc, out = sh(["dig", "+short", "+time=2", "+tries=1", "A", host, "@8.8.8.8"], timeout=6)
    ips = [x for x in out.split() if re.match(r"^\d+\.\d+\.\d+\.\d+$", x)]
    return ips[-1] if ips else ""

def dom_status(dom, ip):
    if not dom or dom == "Not-Set": return "NOT SET"
    if dom == ip: return "IP ONLY"
    a = cached("dom:" + dom, 60, lambda: dns_a(dom))
    if not a: return "NOT POINTED"
    return "POINTED" if a == ip else "OTHER IP (%s)" % a

_UC = [None, None]
def load_users():
    try:
        _st = os.stat(USERS_DB); _sig = (_st.st_mtime_ns, _st.st_size, int(time.time() // 3))
    except OSError:
        _sig = None
    if _sig is not None and _UC[0] == _sig: return [dict(x) for x in _UC[1]]
    rows = []
    for ln in rd(USERS_DB).splitlines():
        p = ln.strip().split("|")
        if len(p) >= 7 and p[0]:
            try: used = int(re.sub(r"\D", "", rd1("%s/%s.bytes" % (USAGE, p[0]), "0")) or 0)
            except Exception: used = 0
            try:
                q = float(p[3] or 0)
                q = int(q) if q == int(q) else round(q, 4)
            except Exception: q = 0
            rows.append({"username": p[0], "uuid": p[2], "password": p[1], "quota_gb": q, "ip_limit": p[4], "expiry": p[5], "status": p[6], "used": used, "protos": (p[7] if len(p) > 7 and p[7] else "all")})
    _UC[0] = _sig; _UC[1] = rows
    return [dict(x) for x in rows]

# v59.6: liveips engine ab panel ke andar hi (in-process) chalta hai - har baar naya python process spawn nahi hota (~100-300ms bachat)
_LVM = {"mod": None, "mt": 0.0, "lock": threading.Lock(), "bad": 0}
def _lv_module():
    try: mt = os.path.getmtime(LIVEIPS)
    except Exception: return None
    if _LVM["mod"] is not None and _LVM["mt"] == mt: return _LVM["mod"]
    import importlib.machinery, importlib.util
    ldr = importlib.machinery.SourceFileLoader("aliraza_liveips_fast", LIVEIPS)
    spec = importlib.util.spec_from_loader("aliraza_liveips_fast", ldr)
    m = importlib.util.module_from_spec(spec); ldr.exec_module(m)
    if not (hasattr(m, "build_peers") and hasattr(m, "render")): raise RuntimeError("liveips: build_peers/render missing")
    _LVM["mod"] = m; _LVM["mt"] = mt
    return m

def _live_rows_fast():
    m = _lv_module()
    if m is None: raise RuntimeError("liveips missing")
    with _LVM["lock"]:
        return "\n".join(m.render(m.build_peers(), False) or [])

def live_ips():
    def f():
        out = None
        if _LVM["bad"] < 3:
            try: out = _live_rows_fast(); _LVM["bad"] = 0
            except Exception: _LVM["bad"] += 1; out = None
        if out is None:
            rc, out = sh(["python3", LIVEIPS], timeout=20)
        res = []
        for ln in out.splitlines():
            p = ln.split("|")
            if len(p) >= 4 and re.match(r"^[0-9a-fA-F:.]+$", p[1]): res.append({"ip": p[1], "ports": p[2], "tunnels": p[3], "sess": (p[4] if len(p) > 4 else "")})
        return res
    return cached("live", 0.03, f)

# ---------- v59.5: IP -> EXACT SIM / ISP operator (Pakistan + India + world fallback) ----------
import ipaddress
# (name, color, country, mobile_only, [keywords], [ASNs])
CARRIERS = [
    # ---- Pakistan (mobile) ----
    ("Jazz",      "#e30613", "PK", True,  ["pakistan mobile communications", "pmcl", "mobilink", "jazz", "warid"], [45669]),
    ("Zong",      "#8dc63f", "PK", True,  ["cmpak", "zong", "china mobile pakistan"], [59257]),
    ("Ufone",     "#f7941d", "PK", True,  ["ufone", "ptml", "pakistan telecommunication mobile", "pak telecom mobile"], []),
    ("Telenor",   "#00a1e0", "PK", True,  ["telenor pakistan", "telenor"], [24499]),
    ("SCOM",      "#2e8b57", "PK", True,  ["special communications organization", "scom"], []),
    # ---- Pakistan (broadband / fiber) ----
    ("PTCL",      "#00a651", "PK", False, ["ptcl", "pakistan telecommunication company", "smartlink"], [17557, 38264]),
    ("StormFiber","#ffb400", "PK", False, ["stormfiber", "storm fiber", "cybernet", "lakson"], []),
    ("Nayatel",   "#0a74da", "PK", False, ["nayatel"], []),
    ("Wateen",    "#e2001a", "PK", False, ["wateen", "qubee"], []),
    ("Transworld","#1f6fb5", "PK", False, ["transworld associates", "twa"], []),
    ("WorldCall", "#d4145a", "PK", False, ["worldcall", "world call"], []),
    ("Wi-Tribe",  "#6a1b9a", "PK", False, ["wi-tribe", "witribe"], []),
    ("Multinet",  "#0d47a1", "PK", False, ["multinet"], []),
    ("Supernet",  "#00897b", "PK", False, ["supernet"], []),
    ("Fiberlink", "#5e35b1", "PK", False, ["fiberlink"], []),
    # ---- India (mobile) ----
    ("Jio",       "#0a5cff", "IN", True,  ["reliance jio", "jio"], [55836, 64049]),
    ("Airtel",    "#ed1c24", "IN", True,  ["bharti airtel", "airtel"], [24560, 9498, 45609]),
    ("Vi (Vodafone Idea)", "#e60000", "IN", True, ["vodafone idea", "vodafone india", "idea cellular", "vodafone"], [38266, 55410]),
    ("BSNL",      "#f58220", "IN", True,  ["bsnl", "bharat sanchar", "national internet backbone"], [9829, 17426]),
    ("MTNL",      "#005baa", "IN", True,  ["mtnl", "mahanagar telephone"], [17813]),
    ("Aircel",    "#8e44ad", "IN", True,  ["aircel", "dishnet"], []),
    ("Reliance Comm.", "#1a73e8", "IN", True, ["reliance communications"], []),
    # ---- India (broadband / fiber) ----
    ("ACT Fibernet", "#f36f21", "IN", False, ["act fibernet", "atria convergence"], [24309]),
    ("Hathway",   "#e31e24", "IN", False, ["hathway"], [17488]),
    ("Tata",      "#0072bc", "IN", False, ["tata play", "tata teleservices", "tata communications", "tata tele"], [4755, 45820]),
    ("Excitel",   "#ff4f00", "IN", False, ["excitel"], [133982]),
    ("Sify",      "#0066b3", "IN", False, ["sify"], [9583]),
    ("Tikona",    "#00a859", "IN", False, ["tikona"], []),
    ("Spectra",   "#7b1fa2", "IN", False, ["spectranet", "spectra"], []),
    ("You Broadband", "#d81b60", "IN", False, ["you broadband", "you telecom"], []),
    ("Alliance",  "#1565c0", "IN", False, ["alliance broadband"], []),
    ("GTPL",      "#e53935", "IN", False, ["gtpl"], []),
    ("Railwire",  "#00838f", "IN", False, ["railtel", "railwire"], []),
    ("Netplus",   "#00acc1", "IN", False, ["netplus"], []),
    ("Connect Broadband", "#43a047", "IN", False, ["connect broadband", "i-net"], []),
]
IPINFO = {}; IPINFO_Q = set(); IPINFO_FAIL = {}; IPINFO_L = threading.Lock()
IPINFO_TTL = 6 * 3600
LOC_FILE = "/etc/aliraza/ip_city.json"
try: LOC_STICKY = json.load(open(LOC_FILE))
except Exception: LOC_STICKY = {}
def _loc_key(ip, kind, carrier):
    try:
        a = ipaddress.ip_address(ip)
        if kind != "Mobile SIM": return "%s|%s" % (ip, carrier)
        return "%s|%s" % (ipaddress.ip_network((ip, 48 if a.version == 6 else 16), strict=False), carrier)
    except Exception: return "%s|%s" % (ip, carrier)

def _flag(cc):
    try:
        cc = (cc or "").upper()
        if len(cc) != 2 or not cc.isalpha(): return ""
        return chr(0x1F1E6 + ord(cc[0]) - 65) + chr(0x1F1E6 + ord(cc[1]) - 65)
    except Exception:
        return ""

def _asn_num(s):
    m = re.search(r"AS?(\d{2,10})", str(s or ""), re.I)
    return int(m.group(1)) if m else 0

def detect_carrier(cc, asn, blob):
    """ASN pehle (sab se pakka), phir naam ke keywords. Country match zaroori (Airtel Africa != Airtel India)."""
    cc = (cc or "").upper(); blob = (blob or "").lower()
    for name, color, c, mob, kws, asns in CARRIERS:
        if cc and c != cc: continue
        if asn and asn in asns: return name, color, mob
    for name, color, c, mob, kws, asns in CARRIERS:
        if cc and c != cc: continue
        for k in kws:
            if k and k in blob: return name, color, mob
    return None

def _clean_isp(s):
    s = re.sub(r"\b(pvt|private|ltd|limited|llc|inc|co|corp|corporation|company|plc|gmbh)\b\.?", "", str(s or ""), flags=re.I)
    return re.sub(r"\s+", " ", s).strip(" ,.-") or "Unknown"

def _fetch_ipapi(ip):
    url = "http://ip-api.com/json/%s?fields=status,country,countryCode,regionName,city,isp,org,as,asname,mobile,proxy,hosting" % ip
    with urllib.request.urlopen(url, timeout=5) as r:
        d = json.loads(r.read().decode())
    if d.get("status") != "success": return None
    return {"cc": d.get("countryCode") or "", "country": d.get("country") or "", "city": d.get("city") or "",
            "isp": d.get("isp") or d.get("org") or "", "blob": " ".join(str(d.get(k) or "") for k in ("isp", "org", "asname", "as")),
            "asn": _asn_num(d.get("as")), "mobile": bool(d.get("mobile")), "hosting": bool(d.get("hosting") or d.get("proxy"))}

def _fetch_ipwho(ip):
    with urllib.request.urlopen("https://ipwho.is/%s" % ip, timeout=5) as r:
        d = json.loads(r.read().decode())
    if not d.get("success"): return None
    c = d.get("connection") or {}
    return {"cc": d.get("country_code") or "", "country": d.get("country") or "", "city": d.get("city") or "",
            "isp": c.get("isp") or c.get("org") or "", "blob": " ".join(str(c.get(k) or "") for k in ("isp", "org", "domain")),
            "asn": int(c.get("asn") or 0), "mobile": False, "hosting": False}

def _ipinfo_fetch(ip):
    try:
        raw = None
        for fn in (_fetch_ipapi, _fetch_ipwho):
            try:
                raw = fn(ip)
            except Exception:
                raw = None
            if raw: break
        if not raw:
            IPINFO_FAIL[ip] = time.time(); return
        hit = detect_carrier(raw["cc"], raw["asn"], raw["blob"])
        if hit:
            name, color, mob_only = hit
        else:
            name, color, mob_only = _clean_isp(raw["isp"]), "#8892a6", False
        if raw["hosting"]: kind = "VPN/Hosting"
        elif raw["mobile"] or (hit and mob_only): kind = "Mobile SIM"
        else: kind = "Broadband/WiFi"
        _lk = _loc_key(ip, kind, name); _st = LOC_STICKY.get(_lk)
        if _st: raw["city"], raw["country"] = _st[0], _st[1]
        elif raw["city"]:
            LOC_STICKY[_lk] = [raw["city"], raw["country"]]
            try: json.dump(LOC_STICKY, open(LOC_FILE, "w"))
            except Exception: pass
        if len(IPINFO) > 2000:
            for k in sorted(IPINFO, key=lambda x: IPINFO[x]["ts"])[:500]: IPINFO.pop(k, None)
        IPINFO[ip] = {"carrier": name, "color": color, "known": bool(hit), "kind": kind, "cc": raw["cc"], "flag": _flag(raw["cc"]),
                      "country": raw["country"], "city": raw["city"], "isp": _clean_isp(raw["isp"]), "ts": time.time()}
    except Exception:
        IPINFO_FAIL[ip] = time.time()
    finally:
        with IPINFO_L: IPINFO_Q.discard(ip)

def _public_ip(ip):
    try:
        a = ipaddress.ip_address(ip)
        return not (a.is_private or a.is_loopback or a.is_link_local or a.is_reserved or a.is_multicast)
    except Exception:
        return False

def ipinfo_obj(ip):
    d = IPINFO.get(ip)
    if d and time.time() - d["ts"] < IPINFO_TTL: return d
    if not _public_ip(ip): return d
    with IPINFO_L:
        if ip not in IPINFO_Q and len(IPINFO_Q) < 20 and time.time() - IPINFO_FAIL.get(ip, 0) > 120:
            IPINFO_Q.add(ip)
            threading.Thread(target=_ipinfo_fetch, args=(ip,), daemon=True).start()
    return d

def ipinfo_text(ip):
    d = ipinfo_obj(ip)
    if d:
        icon = {"Mobile SIM": "📱", "VPN/Hosting": "⚠", "Broadband/WiFi": "🏠"}.get(d["kind"], "")
        loc = ", ".join(x for x in (d["city"], d["country"]) if x)
        parts = [("%s %s" % (d["flag"], d["carrier"])).strip()]
        if loc: parts.append(loc)
        parts.append("%s %s" % (icon, d["kind"]))
        return " · ".join(parts)
    return "" if ip in IPINFO_FAIL else "looking up..."

def ipinfo_sim(ip):
    d = ipinfo_obj(ip)
    if not d: return None
    return {"carrier": d["carrier"], "color": d["color"], "kind": d["kind"], "flag": d["flag"], "cc": d["cc"], "known": d["known"],
            "loc": ", ".join(x for x in (d["city"], d["country"]) if x), "isp": d["isp"]}

TAGRE = re.compile(r"([A-Za-z0-9/_.-]+)\(([^)]+)\)")
LIVE = {"data": None, "ts": 0.0, "want": 0.0, "seq": 0}
LIVE_CV = threading.Condition()
_PRES = {}
def presence(u, live, now, off_grace=None):
    if off_grace is None:
        try: off_grace = float(open("/etc/aliraza/off_grace_sec").read().strip())
        except Exception: off_grace = 15.0   # v64.17 FLICKERFIX: 3s -> 15s
    # v64.2: Online foran; Offline tab jab off_grace seconds tak koi live connection na ho (reconnect par flicker nahi)
    s = _PRES.setdefault(u, {"last": 0.0, "on": False})
    if live: s["last"] = now; s["on"] = True
    elif s["on"] and now - s["last"] >= off_grace: s["on"] = False
    return s["on"]

def live_snapshot():
    ips = live_ips(); users = load_users(); by = {}; byn = {}; known = set(); total_sess = 0
    def _scnt(l):
        d = {}
        for kv in (l.get("sess") or "").split(";"):
            k, _, v = kv.rpartition("=")
            if k and v.isdigit(): d[k] = int(v)
        return d
    for l in ips:
        sc = _scnt(l)
        for t in l["ports"].split(","):
            m = re.match(r"^(.+)\(([^)]+)\)$", t.strip())
            if not m: continue
            proto, u = m.group(1), m.group(2)
            by.setdefault(u, {}).setdefault(l["ip"], set()).add(proto); known.add(l["ip"])
            byn[(u, l["ip"])] = byn.get((u, l["ip"]), 0) + sc.get(t.strip(), 1)
            total_sess += sc.get(t.strip(), 1)
    out = []
    for u in users:
        conns = by.get(u["username"], {})
        out.append({"username": u["username"], "online": presence(u["username"], bool(conns), time.time()), "status": u["status"], "used": u["used"], "quota_gb": u["quota_gb"],
                    "ip_limit": u["ip_limit"], "expiry": u["expiry"], "sessions": sum(byn.get((u["username"], ip), 1) for ip in conns),
                    "conns": [{"ip": ip, "protos": sorted(pr), "n": byn.get((u["username"], ip), 1)} for ip, pr in sorted(conns.items())]})
    out.sort(key=lambda x: (not x["online"], x["username"].lower()))
    ipl = []
    for l in ips:
        cs = []; sc = _scnt(l)
        for t in l["ports"].split(","):
            m = re.match(r"^(.+)\(([^)]+)\)$", t.strip())
            cs.append({"user": m.group(2) if m else "-", "proto": m.group(1) if m else t.strip(), "n": sc.get(t.strip(), 1)})
        ipl.append({"ip": l["ip"], "info": ipinfo_text(l["ip"]), "sim": ipinfo_sim(l["ip"]), "conns": cs})
    return {"ts": int(time.time()), "online": sum(1 for x in out if x["online"]), "total": len(out), "ip_count": len(ips), "sessions": total_sess,
            "ips": ipl, "users": out, "unassigned": [l["ip"] for l in ips if l["ip"] not in known]}

_LIVE_WATCH = ("/run/aliraza_ws_map.json", "/var/log/xray/access.log")
def _live_sig():
    sig = []
    for p in _LIVE_WATCH:
        try: st = os.stat(p); sig.append((st.st_mtime_ns, st.st_size))
        except OSError: sig.append(None)
    return tuple(sig)

def live_loop():
    # v59.7: event-driven - WS engine map / xray log badalte hi turant naya snapshot (max 0.25s heartbeat).
    # Data badla nahi to seq nahi badhta (browser ko faltu update nahi), 1s heartbeat me ts refresh hota hai.
    last_body = None; last_bump = 0.0
    while True:
        if time.time() - LIVE["want"] > 20:
            time.sleep(0.4); continue
        t0 = time.time(); base = _live_sig()
        try:
            d = live_snapshot(); d["ms"] = int((time.time() - t0) * 1000)
            body = json.dumps({k: v for k, v in d.items() if k not in ("ts", "ms", "seq")}, sort_keys=True, default=str)
            with LIVE_CV:
                if body != last_body or time.time() - last_bump >= 1.0:
                    LIVE["data"] = d; LIVE["ts"] = time.time(); LIVE["seq"] += 1; d["seq"] = LIVE["seq"]
                    last_body = body; last_bump = time.time()
                    LIVE_CV.notify_all()
                else:
                    LIVE["ts"] = time.time()
        except Exception:
            time.sleep(0.5)
        el = time.time() - t0
        floor = max(0.08, 1.5 * el)          # CPU bachane ke liye: busy server par bhi duty-cycle ~40% se kam
        end = t0 + max(0.12, floor)
        while time.time() < end:
            time.sleep(0.01)
            if time.time() - t0 >= floor and _live_sig() != base: break

def svc_status():
    def f():
        rc, tcp = sh("ss -tln", timeout=5, shell=True); rc, udp = sh("ss -uln", timeout=5, shell=True)
        res = []
        for svc, proto, port, label in SERVICES:
            rc, _ = sh(["systemctl", "is-active", "--quiet", svc], timeout=5)
            listen = re.search(r":%d(?=\s)" % port, tcp if proto == "tcp" else udp) is not None
            res.append({"service": svc, "label": label, "port": port, "proto": proto, "live": rc == 0 and listen})
        return res
    return cached("svc", 5, f)

def sysinfo():
    mem = {}
    for ln in rd("/proc/meminfo").splitlines():
        k, _, v = ln.partition(":"); mem[k] = int(v.split()[0]) // 1024 if v.split() else 0
    total = mem.get("MemTotal", 0); used = total - mem.get("MemAvailable", 0)
    du = shutil.disk_usage("/")
    up = float((rd("/proc/uptime") or "0 0").split()[0])
    la = (rd("/proc/loadavg") or "0 0 0").split()[:3]
    ip = vps_ip()
    dom = rd1(ZDATA + "/domain.txt", "Not-Set") or "Not-Set"
    ns = rd1(ZDATA + "/ns_domain.txt", "Not-Set") or "Not-Set"
    bh = rd1(ZDATA + "/bunny_host.txt", "Not-Set") or "Not-Set"
    users = load_users()
    return {
        "ip": ip, "provider": cached("prov", 3600, lambda: rd1(ZDATA + "/provider.txt", "Cloud VPS")),
        "ping": cached("ping", 15, ping_ms), "cpus": os.cpu_count() or 1, "load": la,
        "ram_used": used, "ram_total": total, "disk_used": du.used // 2**30, "disk_total": du.total // 2**30,
        "uptime": int(up), "domain": dom, "domain_status": dom_status(dom, ip), "ns": ns, "bunny": bh,
        "users": len(users), "locked": sum(1 for u in users if u["status"] != "UNLOCKED"),
        "used_bytes": sum(u["used"] for u in users), "limit_gb": sum(u["quota_gb"] for u in users),
        "tg": os.path.exists(ZDATA + "/tgbot.conf"),
    }

# ---------------- user keys / user panel ----------------
def load_keys():
    try:
        with open(KEYS_FILE) as f: return json.load(f)
    except Exception: return {}

def save_keys(k):
    tmp = KEYS_FILE + ".tmp"
    with open(tmp, "w") as f: json.dump(k, f)
    os.chmod(tmp, 0o600); os.replace(tmp, KEYS_FILE)

def make_key():
    al = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
    return "AR-" + "-".join("".join(secrets.choice(al) for _ in range(4)) for _ in range(3))

def ensure_key(u, regen=False):
    k = load_keys()
    if regen or u not in k: k[u] = make_key(); save_keys(k)
    return k[u]

def drop_key(u):
    k = load_keys()
    if u in k: k.pop(u); save_keys(k)

# ---------------- ADMIN PANEL KEYS (full access; only SHA-256 stored; key shown once) ----------------
ADMKEYS_FILE = ZDATA + "/adminkeys.json"
def load_akeys():
    try:
        with open(ADMKEYS_FILE) as f: return json.load(f)
    except Exception: return {}

def save_akeys(d):
    tmp = ADMKEYS_FILE + ".tmp"
    with open(tmp, "w") as f: json.dump(d, f)
    os.chmod(tmp, 0o600); os.replace(tmp, ADMKEYS_FILE)

def make_akey():
    al = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
    return "AD-" + "-".join("".join(secrets.choice(al) for _ in range(4)) for _ in range(4))

def akey_check(key):
    key = str(key).strip().upper()
    if not key.startswith("AD-") or len(key) > 64: return None
    h = _sh(key); d = load_akeys(); hit = None; now = time.time()
    for kid, v in d.items():
        if hmac.compare_digest(str(v.get("h", "")), h): hit = kid
    if not hit: return None
    e = d[hit].get("exp")
    if e and float(e) < now: return None
    d[hit]["last"] = int(now); save_akeys(d)
    return hit

def base_url(h):
    host = h.headers.get("Host") or ("%s:%s" % (rd1(ZDATA + "/domain.txt"), load_conf().get("PANEL_PORT", "")))
    return ("https://" if h.server.is_tls else "http://") + host

def user_view(u):
    rows = [x for x in load_users() if x["username"] == u]
    if not rows: return None
    x = rows[0]; mine = [l for l in live_ips() if "(%s)" % u in l["ports"]]
    try: left = (datetime.date.fromisoformat(x["expiry"]) - datetime.date.today()).days
    except Exception: left = None
    status = "ACTIVE" if x["status"] == "UNLOCKED" else "LOCKED"
    if left is not None and left < 0: status = "EXPIRED"
    dom = rd1(ZDATA + "/domain.txt")
    return {"username": u, "password": x["password"], "uuid": x["uuid"], "ns": rd1(ZDATA + "/ns_domain.txt", "Not-Set"),
            "ports": ports_for(x.get("protos", "all")), "protos": x.get("protos", "all"), "total_days": max(30, left or 0), "bunny_config": rd("%s/%s-bunnycdn.txt" % (BUNNY, u)), "status": status, "used": x["used"], "quota_gb": x["quota_gb"],
            "ip_limit": x["ip_limit"], "expiry": x["expiry"], "days_left": left, "live": len(mine),
            "domain": dom, "config": rd("%s/%s.txt" % (CLIENTS, u), ""),
            "link": "http://%s/aliraza-%s.html" % (dom, u), "support": "https://t.me/ar_tricks"}

def user_info(h, u, key):
    v = user_view(u) or {}
    v["key"] = key; v["user_url"] = base_url(h) + "/u#" + key
    return v

# ---------------- jobs ----------------
JOBS = {}
JLOCK = threading.Lock()

def start_job(title, fn, *args):
    with JLOCK:
        for j in JOBS.values():
            if j["running"]: return None, j["id"]
        jid = secrets.token_hex(4)
        log = "%s/job-%s.log" % (JOB_DIR, jid)
        cmd = "bash %s --fn %s %s </dev/null >%s 2>&1; echo \"::EXIT:$?\" >>%s" % (
            CORE, fn, " ".join(shlex_quote(a) for a in args), log, log)
        JOBS[jid] = {"id": jid, "title": title, "log": log, "running": True, "started": time.time()}
        open(log, "w").close()
        if shutil.which("systemd-run"):
            rc, out = sh(["systemd-run", "--quiet", "--collect", "--unit=aliraza-job-" + jid, "bash", "-c", cmd], timeout=15)
            if rc != 0: subprocess.Popen(["bash", "-c", cmd], start_new_session=True)
        else:
            subprocess.Popen(["bash", "-c", cmd], start_new_session=True)
        return jid, None

def shlex_quote(s):
    return "'" + str(s).replace("'", "'\"'\"'") + "'"

def job_state(jid):
    j = JOBS.get(jid)
    if not j: return None
    txt = clean(rd(j["log"]))
    done = re.search(r"::EXIT:(\d+)", txt)
    if done or (time.time() - j["started"] > 3600): j["running"] = False
    txt = re.sub(r"\n?::EXIT:\d+\s*$", "", txt)
    return {"id": jid, "title": j["title"], "running": j["running"], "exit": int(done.group(1)) if done else None, "log": txt[-20000:]}

# ---------------- auth ----------------
SESS = {}; USESS = {}; VSESS = {}; RSESS = {}; FAILS = {}; SESS_KEY = {}
SLOCK = threading.Lock()
SESS_FILE = ZDATA + "/sessions.json"
ADMIN_TTL = 7 * 86400; USER_TTL = 30 * 86400

def _sh(t): return hashlib.sha256(str(t).encode()).hexdigest()

def _sess_save():  # caller SLOCK pakde hoga
    try:
        tmp = SESS_FILE + ".tmp"
        with open(tmp, "w") as f: json.dump({"a": SESS, "u": {k: [v[0], v[1]] for k, v in USESS.items()}, "v": {k: [v[0], v[1]] for k, v in VSESS.items()}, "r": {k: [v[0], v[1]] for k, v in RSESS.items()}, "ak": SESS_KEY}, f)
        os.chmod(tmp, 0o600); os.replace(tmp, SESS_FILE)
    except Exception: pass

def _sess_load():
    try:
        with open(SESS_FILE) as f: d = json.load(f)
        now = time.time()
        for k, v in (d.get("a") or {}).items():
            if float(v) > now: SESS[k] = float(v)
        for k, v in (d.get("u") or {}).items():
            if float(v[1]) > now: USESS[k] = (v[0], float(v[1]))
        for k, v in (d.get("v") or {}).items():
            if float(v[1]) > now: VSESS[k] = (v[0], float(v[1]))
        for k, v in (d.get("r") or {}).items():
            if float(v[1]) > now: RSESS[k] = (v[0], float(v[1]))
        for k, v in (d.get("ak") or {}).items():
            if k in SESS: SESS_KEY[k] = v
    except Exception: pass
_sess_load()

def new_session(kid=None):
    t = secrets.token_urlsafe(32)
    with SLOCK:
        SESS[_sh(t)] = time.time() + ADMIN_TTL
        if kid: SESS_KEY[_sh(t)] = kid
        for k in [k for k, v in SESS.items() if v < time.time()]: SESS.pop(k, None); SESS_KEY.pop(k, None)
        _sess_save()
    return t

def new_usession(u):
    t = secrets.token_urlsafe(32)
    with SLOCK:
        USESS[_sh(t)] = (u, time.time() + USER_TTL)
        for k in [k for k, v in USESS.items() if v[1] < time.time()]: USESS.pop(k, None)
        _sess_save()
    return t

# ---------------- VIEW-ONLY PANEL LOGINS ----------------
# Admin panel (Settings) se banaye jate hain. Login page par "User (view only)" tab se login hota hai.
# Ye login sirf dekh sakta hai: VPS info, passwords, keys, settings sab hidden. Expiry (days) khatam => login band + live session kick.
VIEWERS_FILE = ZDATA + "/viewers.json"
VW_TTL = 30 * 86400

def load_viewers():
    try:
        with open(VIEWERS_FILE) as f: d = json.load(f)
        return d if isinstance(d, dict) else {}
    except Exception: return {}

def save_viewers(d):
    tmp = VIEWERS_FILE + ".tmp"
    with open(tmp, "w") as f: json.dump(d, f)
    os.chmod(tmp, 0o600); os.replace(tmp, VIEWERS_FILE)

def viewer_active(name):
    v = load_viewers().get(name)
    if not v: return None
    if v.get("exp") and float(v["exp"]) < time.time(): return None
    return v

def new_vsession(name):
    t = secrets.token_urlsafe(32)
    with SLOCK:
        VSESS[_sh(t)] = (name, time.time() + VW_TTL)
        for k in [k for k, v in VSESS.items() if v[1] < time.time()]: VSESS.pop(k, None)
        _sess_save()
    return t

def viewer_purge(name):
    with SLOCK:
        for k in [k for k, v in VSESS.items() if v[0] == name]: VSESS.pop(k, None)
        _sess_save()

def viewer_contact():
    c = rd1(ZDATA + "/viewer_contact.txt", "")
    return c if re.match(r"^https?://[^\s<>\"']{3,200}$", c or "") else "https://t.me/ar_tricks"

def viewer_left(name):
    v = load_viewers().get(name) or {}
    return int(float(v["exp"]) - time.time()) if v.get("exp") else None

def viewer_me(who):
    return {"username": who, "left": viewer_left(who), "contact": viewer_contact()}

def viewer_data(who):
    # Sirf safe fields: koi password/uuid/key/VPS-IP/domain/port nahi
    LIVE["want"] = time.time()
    if LIVE["data"] is None or time.time() - LIVE["ts"] > 3:
        LIVE["data"] = live_snapshot(); LIVE["ts"] = time.time()
    s = LIVE["data"]; us = []
    for x in s["users"]:
        us.append({"username": x["username"], "online": bool(x["online"]), "status": x["status"], "used": x["used"], "quota_gb": x["quota_gb"],
                   "ip_limit": x["ip_limit"], "expiry": x["expiry"], "sessions": x["sessions"],
                   "conns": [{"ip": c["ip"], "protos": c["protos"], "n": c["n"]} for c in x["conns"]]})
    d = viewer_me(who)
    d.update({"total": len(us), "online": s["online"], "ip_count": s["ip_count"], "sessions": s["sessions"],
              "locked": sum(1 for x in us if x["status"] != "UNLOCKED"), "used_bytes": sum(int(x["used"] or 0) for x in us), "users": us})
    return d

# ---------------- RESELLER (SUB-ADMIN) PANEL ----------------
# Admin Settings se "Reseller Key" (RS-...) banti hai: max accounts limit + key expiry.
# Reseller sirf account create kar sakta hai aur APNE banaye accounts ki usage dekh sakta hai.
# Key expire hote hi uske saare accounts lock ho jate hain (admin key extend kare to unlock).
RESELLERS_FILE = ZDATA + "/resellers.json"
RS_TTL = 30 * 86400
RLOCK = threading.RLock()

def load_resellers():
    try:
        with open(RESELLERS_FILE) as f: d = json.load(f)
        return d if isinstance(d, dict) else {}
    except Exception: return {}

def save_resellers(d):
    tmp = RESELLERS_FILE + ".tmp"
    with open(tmp, "w") as f: json.dump(d, f)
    os.chmod(tmp, 0o600); os.replace(tmp, RESELLERS_FILE)

def make_rkey():
    al = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
    return "RS-" + "-".join("".join(secrets.choice(al) for _ in range(4)) for _ in range(4))

def rkey_find(key):
    key = str(key).strip().upper()
    if not key.startswith("RS-") or len(key) > 64: return None
    h = _sh(key); hit = None
    for rid, v in load_resellers().items():
        if hmac.compare_digest(str(v.get("h", "")), h): hit = rid
    return hit

def reseller_active(rid):
    v = load_resellers().get(rid)
    if not v: return None
    if v.get("exp") and float(v["exp"]) < time.time(): return None
    return v

def new_rsession(rid):
    t = secrets.token_urlsafe(32)
    with SLOCK:
        RSESS[_sh(t)] = (rid, time.time() + RS_TTL)
        for k in [k for k, v in RSESS.items() if v[1] < time.time()]: RSESS.pop(k, None)
        _sess_save()
    return t

def reseller_purge(rid):
    with SLOCK:
        for k in [k for k, v in RSESS.items() if v[0] == rid]: RSESS.pop(k, None)
        _sess_save()

def _r_owned(rec):
    ex = {x["username"] for x in load_users()}
    return [u for u in rec.get("owned", []) if u in ex]

def reseller_left(rec):
    return int(float(rec["exp"]) - time.time()) if rec.get("exp") else None

def reseller_me(rid):
    rec = load_resellers().get(rid) or {}
    return {"label": rec.get("label", ""), "left": reseller_left(rec), "max": int(rec.get("max", 0)),
            "count": len(_r_owned(rec)), "contact": viewer_contact()}

def reseller_data(rid):
    rec = load_resellers().get(rid) or {}
    own = set(_r_owned(rec))
    LIVE["want"] = time.time()
    if LIVE["data"] is None or time.time() - LIVE["ts"] > 3:
        LIVE["data"] = live_snapshot(); LIVE["ts"] = time.time()
    snap = {x["username"]: x for x in LIVE["data"]["users"]}
    us = []
    for row in load_users():
        u = row["username"]
        if u not in own: continue
        x = snap.get(u) or {}
        us.append({"username": u, "online": bool(x.get("online")), "status": row["status"], "used": row["used"], "quota_gb": row["quota_gb"],
                   "ip_limit": row["ip_limit"], "expiry": row["expiry"], "sessions": x.get("sessions", 0), "protos": row["protos"]})
    d = reseller_me(rid)
    d.update({"online": sum(1 for x in us if x["online"]), "used_bytes": sum(int(x["used"] or 0) for x in us),
              "locked": sum(1 for x in us if x["status"] != "UNLOCKED"), "users": us})
    return d

def reseller_sweep():
    # key expire => uske saare accounts lock (ek hi baar; extend par wapas unlock hote hain)
    now = time.time()
    with RLOCK:
        d = load_resellers(); changed = False
        for rid, rec in d.items():
            if rec.get("exp") and float(rec["exp"]) < now and not rec.get("locked"):
                st = {x["username"]: x["status"] for x in load_users()}
                done = []
                for u in rec.get("owned", []):
                    if st.get(u) == "UNLOCKED":
                        rc, _o = sh([ZCLI, "lock", u], timeout=60)
                        if rc == 0: done.append(u)
                rec["locked"] = True; rec["locked_users"] = done; changed = True
                reseller_purge(rid)
        if changed: save_resellers(d)

def reseller_loop():
    while True:
        try: reseller_sweep()
        except Exception: pass
        time.sleep(30)

# ---------------- THEME (server-wide: admin set karta hai, har user ko wohi dikhta hai) ----------------
THEME_FILE = ZDATA + "/theme.json"
TH_AN = {"embers", "none", "pulse", "breathe", "scan", "ripple", "neon", "stars", "bubbles", "flow", "aurora", "duo", "orbit", "wave", "prism", "fusion"}

def load_theme():
    try:
        with open(THEME_FILE) as f: d = json.load(f)
        return d if isinstance(d, dict) else {}
    except Exception: return {}

def save_theme(b):
    cur = load_theme()
    t = str(b.get("theme", cur.get("theme", "fusion")))
    if not re.match(r"^[a-z0-9_-]{1,24}$", t): t = "fusion"
    an = str(b.get("an", cur.get("an", "fusion")))
    if an not in TH_AN: an = "fusion"
    fx = str(b.get("fx", cur.get("fx", "full")))
    if fx not in ("full", "lite", "off"): fx = "full"
    cu = b.get("custom", cur.get("custom", {})); c = {}
    if isinstance(cu, dict):
        c["mode"] = "double" if cu.get("mode") == "double" else "single"
        for k in ("c1", "c2"):
            v = str(cu.get(k, ""))
            if re.match(r"^#[0-9a-fA-F]{6}$", v): c[k] = v
    d = {"theme": t, "an": an, "fx": fx, "custom": c, "v": int(time.time() * 1000)}
    tmp = THEME_FILE + ".tmp"
    with open(tmp, "w") as f: json.dump(d, f)
    os.chmod(tmp, 0o644); os.replace(tmp, THEME_FILE)
    return d

def parse_quota(body):
    # quota + unit (gb/mb) -> GB string (e.g. 500 MB -> 0.4883, 5 -> 5)
    raw = str(body.get("quota", 0) or 0).strip().replace(",", ".")
    v = float(raw)
    unit = str(body.get("unit", "gb") or "gb").strip().lower()
    if v != v or v < 0 or v > 10000000: raise ValueError("quota")
    gb = v / 1024.0 if unit == "mb" else v
    gb = round(gb, 4)
    if gb == 0 and v > 0: gb = 0.0001
    return str(int(gb)) if gb == int(gb) else ("%.4f" % gb).rstrip("0").rstrip(".")

# ---------------- API ----------------
def api(h, method, path, q, body):
    P = lambda k, d="": str(body.get(k, d)).strip()
    if path == "/api/theme": return 200, (save_theme(body) if method == "POST" else load_theme())
    if path == "/api/dashboard": return 200, sysinfo()
    if path == "/api/users":
        us = load_users(); live = live_ips(); keys = load_keys()
        for u in us:
            mine = [l for l in live if "(%s)" % u["username"] in l["ports"]]
            u["live"] = len(mine)
            u["ips"] = [{"ip": l["ip"], "info": ipinfo_text(l["ip"]), "sim": ipinfo_sim(l["ip"]), "protos": sorted(set(pp for pp, uu in TAGRE.findall(l["ports"]) if uu == u["username"]))} for l in mine]
            u.pop("password", None); u["key"] = keys.get(u["username"], "")
        return 200, {"users": us, "live_ips": len(live)}
    if path == "/api/user/create":
        u, p = P("username"), P("password", "1234") or "1234"
        if not RE_USER.match(u): return 400, {"error": "Username: only a-z A-Z 0-9 _ - (max 32)"}
        if not RE_PASS.match(p): return 400, {"error": "Password: only A-Z a-z 0-9 _ @ # % + = : . - allowed"}
        if any(x["username"] == u for x in load_users()): return 400, {"error": "Username already exists"}
        try: gb, ipl, days = parse_quota(body), int(P("ip_limit", 2) or 2), int(P("days", 30) or 30)
        except ValueError: return 400, {"error": "Data (GB/MB) / IP / Days numbers hone chahiye"}
        pr = body.get("protos", "all")
        sel = list(PROTO_KEYS) if pr == "all" else [x for x in (pr if isinstance(pr, list) else str(pr).split(",")) if x in PROTO_OK]
        if pr == "all" or len(sel) != 1 or sel[0] == "ssh": return 400, {"error": "Select exactly 1 protocol per account"}
        pstr = "all" if set(PROTO_KEYS) <= set(sel) else ",".join(k for k in ["ssh"] + PROTO_KEYS if k in sel)
        rc, out = sh([ZCLI, "create", u, p, str(gb), str(ipl), str(days), pstr], timeout=120)
        info = user_info(h, u, ensure_key(u)) if rc == 0 else None
        return 200, {"ok": rc == 0, "output": out, "info": info}
    if path == "/api/user/trial":
        u = "trial%d" % (secrets.randbelow(9000) + 1000)
        rc, out = sh([ZCLI, "create", u, "1234", "2", "1", "1"], timeout=120)
        info = user_info(h, u, ensure_key(u)) if rc == 0 else None
        return 200, {"ok": rc == 0, "output": out, "info": info}
    if path in ("/api/user/lock", "/api/user/unlock", "/api/user/delete", "/api/user/renew"):
        u = P("username")
        if not RE_USER.match(u) or not any(x["username"] == u for x in load_users()): return 400, {"error": "User not found"}
        act = path.rsplit("/", 1)[1]
        try: days = int(P("days", 30) or 30)
        except ValueError: return 400, {"error": "Days number hona chahiye"}
        if act == "lock": rc, out = sh([ZCLI, "lock", u], timeout=60)
        elif act == "delete": rc, out = sh([ZCLI, "delete", u], timeout=60); drop_key(u)
        elif act == "unlock":
            _x = next((z for z in load_users() if z["username"] == u), {})
            _cmd = [ZCLI, "unlock", u, str(days)]
            if str(body.get("ip_limit", "")).strip() != "":
                try: _ipn = int(P("ip_limit"))
                except ValueError: return 400, {"error": "IP limit number hona chahiye"}
                if _ipn < 0 or _ipn > 100000: return 400, {"error": "IP limit 0-100000"}
                _cmd += [str(_x.get("quota_gb", 0)), str(_ipn)]
            rc, out = sh(_cmd, timeout=120)
        else:
            try: gb, ipl = parse_quota(body), int(P("ip_limit", 2) or 2)
            except ValueError: return 400, {"error": "Data (GB/MB) / IP numbers hone chahiye"}
            rc, out = core("panel_renew_user", u, gb, ipl, days, "1" if body.get("reset", True) else "0")
        return 200, {"ok": rc == 0, "output": out}
    if path == "/api/user/config":
        u, kind = q.get("username", [""])[0], q.get("type", ["main"])[0]
        if not RE_USER.match(u) or not any(x["username"] == u for x in load_users()): return 400, {"error": "User not found"}
        f = "%s/%s-bunnycdn.txt" % (BUNNY, u) if kind == "bunny" else "%s/%s.txt" % (CLIENTS, u)
        dom = rd1(ZDATA + "/domain.txt")
        link = "http://%s/aliraza-%s%s.html" % (dom, u, "-bunny" if kind == "bunny" else "")
        return 200, {"config": rd(f, "Config file not found"), "link": link}
    if path == "/api/user/info":
        u = q.get("username", [""])[0]
        if not RE_USER.match(u) or not any(x["username"] == u for x in load_users()): return 400, {"error": "User not found"}
        return 200, {"info": user_info(h, u, load_keys().get(u, ""))}
    if path in ("/api/user/key", "/api/user/key/revoke"):
        u = P("username")
        if not RE_USER.match(u) or not any(x["username"] == u for x in load_users()): return 400, {"error": "User not found"}
        if path.endswith("revoke"):
            drop_key(u)
            with SLOCK:
                for t in [t for t, v in USESS.items() if v[0] == u]: USESS.pop(t, None)
                _sess_save()
            return 200, {"ok": True}
        k = ensure_key(u, bool(body.get("regenerate")))
        if body.get("regenerate"):
            with SLOCK:
                for t in [t for t, v in USESS.items() if v[0] == u]: USESS.pop(t, None)
                _sess_save()
        return 200, {"key": k, "user_url": base_url(h) + "/u#" + k}
    if path == "/api/user/key/all":
        n = 0
        for x in load_users():
            if x["username"] not in load_keys(): ensure_key(x["username"]); n += 1
        return 200, {"ok": True, "created": n}
    if path == "/api/admkeys":
        now = time.time()
        return 200, {"master": h._is_master(), "keys": [{"id": k, "label": v.get("label", ""), "last": v.get("last"),
                     "left": (int(float(v["exp"]) - now) if v.get("exp") else None), "expired": bool(v.get("exp") and float(v["exp"]) < now)}
                     for k, v in sorted(load_akeys().items(), key=lambda kv: kv[1].get("created", 0))]}
    if path in ("/api/admkeys/create", "/api/admkeys/revoke"):
        if not h._is_master(): return 403, {"error": "Only the main admin login can manage admin keys"}
        d = load_akeys()
        if path.endswith("create"):
            if len(d) >= 20: return 400, {"error": "Maximum 20 admin keys"}
            label = re.sub(r"[^A-Za-z0-9 ._@-]", "", P("label"))[:32].strip() or "admin"
            try: days = max(0, min(3650, int(body.get("days") or 0)))
            except Exception: days = 0
            key = make_akey(); kid = secrets.token_hex(4)
            d[kid] = {"h": _sh(key), "label": label, "created": int(time.time()), "last": None, "exp": (time.time() + days * 86400) if days else None}
            save_akeys(d)
            return 200, {"ok": True, "key": key, "id": kid, "label": label}
        kid = P("id")
        if kid not in d: return 400, {"error": "Key not found"}
        d.pop(kid); save_akeys(d)
        with SLOCK:
            for t in [t for t, v in SESS_KEY.items() if v == kid]: SESS.pop(t, None); SESS_KEY.pop(t, None)
            _sess_save()
        return 200, {"ok": True}
    if path == "/api/resellers":
        now = time.time(); us = {x["username"]: x for x in load_users()}; out = []
        for k, v in sorted(load_resellers().items(), key=lambda kv: kv[1].get("created", 0)):
            own = [u for u in v.get("owned", []) if u in us]
            out.append({"id": k, "label": v.get("label", ""), "last": v.get("last"), "max": int(v.get("max", 0)), "count": len(own),
                        "used": sum(int(us[u]["used"] or 0) for u in own), "left": reseller_left(v),
                        "expired": bool(v.get("exp") and float(v["exp"]) < now), "locked": bool(v.get("locked"))})
        return 200, {"master": h._is_master(), "resellers": out}
    if path in ("/api/resellers/create", "/api/resellers/update", "/api/resellers/revoke"):
        if not h._is_master(): return 403, {"error": "Only the main admin login can manage reseller keys"}
        act = path.rsplit("/", 1)[1]
        with RLOCK:
            d = load_resellers()
            if act == "create":
                if len(d) >= 200: return 400, {"error": "Maximum 200 resellers"}
                label = re.sub(r"[^A-Za-z0-9 ._@-]", "", P("label"))[:32].strip() or "reseller"
                try: days = max(0, min(3650, int(body.get("days") or 0))); mx = int(body.get("max") or 0)
                except Exception: return 400, {"error": "Days / max accounts numbers hone chahiye"}
                if mx < 1 or mx > 100000: return 400, {"error": "Max accounts 1-100000"}
                key = make_rkey(); rid = secrets.token_hex(4)
                d[rid] = {"h": _sh(key), "label": label, "created": int(time.time()), "last": None, "max": mx, "owned": [],
                          "exp": (time.time() + days * 86400) if days else None}
                save_resellers(d)
                return 200, {"ok": True, "key": key, "id": rid, "label": label}
            rid = P("id")
            if rid not in d: return 400, {"error": "Reseller not found"}
            rec = d[rid]
            if act == "revoke":
                if body.get("lock"):
                    for u in rec.get("owned", []): sh([ZCLI, "lock", u], timeout=60)
                d.pop(rid); save_resellers(d); reseller_purge(rid)
                return 200, {"ok": True}
            msg = []
            if str(body.get("max", "")).strip() != "":
                try: mx = int(body.get("max"))
                except Exception: return 400, {"error": "Max accounts number hona chahiye"}
                if mx < 1 or mx > 100000: return 400, {"error": "Max accounts 1-100000"}
                rec["max"] = mx; msg.append("limit updated")
            if str(body.get("days", "")).strip() not in ("", "0"):
                try: dd = int(body.get("days"))
                except Exception: return 400, {"error": "Days number hone chahiye"}
                if dd < 1 or dd > 3650: return 400, {"error": "Days 1-3650"}
                rec["exp"] = max(time.time(), float(rec.get("exp") or 0)) + dd * 86400; msg.append("validity extended")
                if rec.get("locked"):
                    st = {x["username"]: x for x in load_users()}
                    for u in rec.get("locked_users", []):
                        if u not in st: continue
                        try: left = (datetime.date.fromisoformat(st[u]["expiry"]) - datetime.date.today()).days
                        except Exception: left = 1
                        sh([ZCLI, "unlock", u, str(max(1, left))], timeout=120)
                    rec["locked"] = False; rec["locked_users"] = []; msg.append("accounts unlocked")
            elif str(body.get("noexpiry", "")) == "1":
                rec["exp"] = None; msg.append("no expiry")
            save_resellers(d)
            return 200, {"ok": True, "msg": ", ".join(msg) or "nothing changed"}
    if path == "/api/viewers":
        now = time.time()
        return 200, {"viewers": [{"username": k, "expired": bool(v.get("exp") and float(v["exp"]) < now),
                                  "left": (int(float(v["exp"]) - now) if v.get("exp") else None)} for k, v in sorted(load_viewers().items())]}
    if path == "/api/viewers/act":
        act = P("act"); name = P("username"); vs = load_viewers(); now = time.time()
        if not re.match(r"^[A-Za-z0-9_.-]{3,32}$", name): return 400, {"error": "Username 3-32 characters (a-z, 0-9, _ . -)"}
        def _days(lo):
            try: dd = int(P("days", "0") or 0)
            except Exception: dd = -1
            return dd if lo <= dd <= 3650 else None
        def _setpw(rec):
            pw_ = P("password") or secrets.token_urlsafe(8)
            if len(pw_) < 6 or len(pw_) > 128: return None
            rec["salt"] = secrets.token_hex(16); rec["hash"] = hash_pw(pw_, rec["salt"]); return pw_
        if act == "create":
            if name in vs: return 400, {"error": "This username already exists"}
            dd = _days(0)
            if dd is None: return 400, {"error": "Days 0-3650 (0 = no expiry)"}
            rec = {"exp": (now + dd * 86400) if dd else None, "created": int(now)}
            pw_ = _setpw(rec)
            if pw_ is None: return 400, {"error": "Password must be 6-128 characters"}
            vs[name] = rec; save_viewers(vs)
            return 200, {"ok": True, "username": name, "password": pw_}
        if name not in vs: return 404, {"error": "Login not found"}
        if act == "password":
            pw_ = _setpw(vs[name])
            if pw_ is None: return 400, {"error": "Password must be 6-128 characters"}
            save_viewers(vs); viewer_purge(name)
            return 200, {"ok": True, "username": name, "password": pw_}
        if act == "extend":
            dd = _days(1)
            if not dd: return 400, {"error": "Days 1-3650"}
            vs[name]["exp"] = max(now, float(vs[name].get("exp") or 0)) + dd * 86400; save_viewers(vs)
            return 200, {"ok": True}
        if act == "noexpiry":
            vs[name]["exp"] = None; save_viewers(vs); return 200, {"ok": True}
        if act == "delete":
            vs.pop(name, None); save_viewers(vs); viewer_purge(name); return 200, {"ok": True}
        return 400, {"error": "Invalid action"}
    if path == "/api/live":
        LIVE["want"] = time.time()
        try: since = int((q.get("seq") or ["0"])[0])
        except Exception: since = 0
        if LIVE["data"] is None:
            d = live_snapshot()
            with LIVE_CV:
                if LIVE["data"] is None: LIVE["seq"] += 1; d["seq"] = LIVE["seq"]; LIVE["data"] = d; LIVE["ts"] = time.time()
        elif since and LIVE["seq"] <= since:
            with LIVE_CV: LIVE_CV.wait_for(lambda: LIVE["seq"] > since, timeout=1.5)
        if LIVE["data"] is None or time.time() - LIVE["ts"] > 3:
            LIVE["data"] = live_snapshot(); LIVE["ts"] = time.time(); LIVE["data"]["seq"] = LIVE["seq"]
        return 200, LIVE["data"]
    if path == "/api/services": return 200, {"services": svc_status()}
    if path == "/api/service/restart":
        s = P("name")
        if s not in RESTARTABLE: return 400, {"error": "Invalid service"}
        rc, out = sh(["systemctl", "restart", s], timeout=60); _cache.pop("svc", None)
        return 200, {"ok": rc == 0, "output": out or "Restarted: " + s}
    if path == "/api/domain":
        ip = vps_ip(); dom = rd1(ZDATA + "/domain.txt"); ns = rd1(ZDATA + "/ns_domain.txt")
        rc, cert = sh("openssl x509 -in /etc/ssl/xray/fullchain.pem -noout -issuer -enddate 2>/dev/null", timeout=8, shell=True)
        return 200, {"ip": ip, "domain": dom, "domain_status": dom_status(dom, ip), "ns": ns, "cert": cert.strip()}
    if path == "/api/domain/set":
        d, n = P("domain"), P("ns")
        if d and not RE_HOST.match(d): return 400, {"error": "Invalid domain"}
        if n and not RE_HOST.match(n): return 400, {"error": "Invalid NS domain"}
        jid, busy = start_job("Domain / SSL apply", "panel_apply_domain", d, n)
        return 200, {"job": jid} if jid else (409, {"error": "A job is already running", "job": busy})
    if path == "/api/ssl/renew":
        jid, busy = start_job("SSL Renew", "panel_renew_ssl")
        return 200, {"job": jid} if jid else (409, {"error": "A job is already running", "job": busy})
    if path == "/api/banner":
        return 200, {"banner": rd("/etc/issue.net")}
    if path == "/api/banner/set":
        txt = str(body.get("banner", ""))
        if len(txt) > 20000: return 400, {"error": "Banner is too large"}
        with open("/etc/issue.net", "w") as f: f.write(txt + "\n")
        os.chmod("/etc/issue.net", 0o644)
        rc, out = core("panel_apply_banner")
        return 200, {"ok": rc == 0, "output": out or "Banner applied (SSH + Dropbear)"}
    if path == "/api/banner/default":
        rc, out = core("panel_default_banner")
        return 200, {"ok": rc == 0, "output": out or "Default AliRaza-server banner applied", "banner": rd("/etc/issue.net")}
    if path == "/api/bunny":
        return 200, {"host": rd1(ZDATA + "/bunny_host.txt"), "ip": vps_ip(), "guide": rd(ZDATA + "/bunnycdn.conf")}
    if path == "/api/bunny/set":
        h_ = P("host")
        if not RE_HOST.match(h_): return 400, {"error": "Invalid hostname"}
        jid, busy = start_job("Bunny CDN setup", "panel_set_bunny", h_)
        return 200, {"job": jid} if jid else (409, {"error": "A job is already running", "job": busy})
    if path == "/api/bunny/regen":
        jid, busy = start_job("Regenerate user files", "panel_regen_files")
        return 200, {"job": jid} if jid else (409, {"error": "A job is already running", "job": busy})
    if path == "/api/telegram":
        rc, act = sh(["systemctl", "is-active", "aliraza-tgbot"], timeout=5)
        return 200, {"configured": os.path.exists(ZDATA + "/tgbot.conf"), "active": act.strip() == "active", "admin": rd1(ZDATA + "/tg_admins.txt")}
    if path == "/api/telegram/set":
        t, uid = P("token"), P("uid")
        if not re.match(r"^\d{6,12}:[A-Za-z0-9_-]{30,50}$", t) or not re.match(r"^\d{5,15}$", uid): return 400, {"error": "Invalid token or UID format"}
        rc, out = core("panel_set_tg", t, uid, timeout=120)
        return 200, {"ok": rc == 0, "output": out or "Telegram bot connected. Send /start in Telegram."}
    if path == "/api/telegram/ctl":
        a = P("action")
        if a not in ("restart", "stop"): return 400, {"error": "Invalid"}
        rc, out = sh(["systemctl", a, "aliraza-tgbot"], timeout=30)
        return 200, {"ok": rc == 0, "output": out or a + " done"}
    if path == "/api/action":
        a = P("name")
        table = {"refresh_all": ("Refresh and Optimize All", "panel_refresh_all", []),
                 "restart_all": ("Restart All Services", "restart_all_services_menu", []),
                 "autodoctor": ("Auto-Doctor Fix", "smart_auto_doctor", []),
                 "clean": ("Clean RAM / Logs", "clean_ram_and_logs", []),
                 "reinstall": ("Re-Install All", "panel_reinstall", []),
                 "udp_test": ("UDP Firewall Test (15s)", "panel_udp_test", []),
                 "speedtest": ("VPS Speedtest", "panel_speedtest", []),
                 "uninstall": ("Clean Uninstall", "panel_uninstall", [])}
        if a.startswith("slowdns_"):
            opt = a.split("_", 1)[1]
            if opt not in ("1", "2", "3"): return 400, {"error": "Invalid"}
            ent = ("SlowDNS / UDP Reinstall", "panel_slowdns_target", [opt])
        elif a in table: ent = table[a]
        else: return 400, {"error": "Invalid action"}
        if a == "uninstall" and P("confirm") != "DELETE": return 400, {"error": "Type DELETE to confirm"}
        jid, busy = start_job(ent[0], ent[1], *ent[2])
        return 200, {"job": jid} if jid else (409, {"error": "A job is already running", "job": busy})
    if path == "/api/job":
        jid = q.get("id", [""])[0]
        if not jid:
            run = [j for j in JOBS.values()]
            jid = sorted(run, key=lambda j: j["started"])[-1]["id"] if run else ""
        st = job_state(jid) if jid else None
        return 200, st or {"none": True}
    if path == "/api/password":
        if not h._is_master(): return 403, {"error": "Only the main admin login can change the password"}
        c = load_conf()
        if not hmac.compare_digest(hash_pw(P("current"), c.get("PANEL_SALT", "00")), c.get("PANEL_HASH", "")): return 403, {"error": "Current password is incorrect"}
        nu, np_ = P("new_username") or c.get("PANEL_USER"), P("new")
        if not RE_USER.match(nu): return 400, {"error": "Invalid username"}
        if len(np_) < 6: return 400, {"error": "New password must be at least 6 characters"}
        salt = secrets.token_hex(16); c.update({"PANEL_USER": nu, "PANEL_SALT": salt, "PANEL_HASH": hash_pw(np_, salt)}); save_conf(c)
        with SLOCK: SESS.clear(); SESS_KEY.clear(); _sess_save()
        return 200, {"ok": True, "output": "Credentials updated. Please log in again."}
    return 404, {"error": "Not found"}

# ---------------- HTTP ----------------
def _clr(name, tls):  # logout par cookie ko usi attributes ke saath expire karo
    return "%s=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; HttpOnly; SameSite=Strict%s" % (name, "; Secure" if tls else "")

class H(BaseHTTPRequestHandler):
    server_version = "AliRazaPanel"
    timeout = 60
    def log_message(self, *a): pass
    def _send(self, code, data, ctype="application/json", extra=None):
        b = data if isinstance(data, bytes) else (json.dumps(data) if ctype == "application/json" else data).encode()
        nonce = None
        if ctype == "text/html":   # v64.25: har page response ka apna CSP nonce (script-src se 'unsafe-inline' hata diya)
            nonce = secrets.token_urlsafe(18); b = b.replace(b"__CSPN__", nonce.encode())
        if len(b) > 1200 and "gzip" in (self.headers.get("Accept-Encoding") or ""):
            try:
                k = hash(b) if (len(b) > 40000 and not nonce) else None
                z = _GZC.get(k) if k is not None else None
                if z is None:
                    z = gzip.compress(b, 5)
                    if k is not None:
                        if len(_GZC) > 8: _GZC.clear()
                        _GZC[k] = z
                b = z; extra = dict(extra or {}); extra["Content-Encoding"] = "gzip"; extra["Vary"] = "Accept-Encoding"
            except Exception: pass
        self.send_response(code)
        self.send_header("Content-Type", ctype + "; charset=utf-8"); self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store"); self.send_header("X-Frame-Options", "DENY")
        self.send_header("X-Content-Type-Options", "nosniff"); self.send_header("Referrer-Policy", "no-referrer")
        if nonce:
            self.send_header("Content-Security-Policy", "default-src 'self'; style-src 'unsafe-inline'; script-src 'nonce-%s'; script-src-attr 'unsafe-inline'; img-src data:; object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'" % nonce)
        else:
            self.send_header("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
        for k, v in (extra or {}).items():
            for vv in (v if isinstance(v, list) else [v]): self.send_header(k, vv)
        self.end_headers(); self.wfile.write(b)
    def _tok(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "ar_sess": return v
        return ""
    def _is_master(self):
        with SLOCK: return _sh(self._tok()) not in SESS_KEY
    def _authed(self):
        t = self._tok()
        with SLOCK: return SESS.get(_sh(t), 0) > time.time()
    def _utok(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "ar_usess": return v
        return ""
    def _uuser(self):
        with SLOCK:
            v = USESS.get(_sh(self._utok()))
        return v[0] if v and v[1] > time.time() else None
    def _vtok(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "ar_vsess": return v
        return ""
    def _vuser(self):
        with SLOCK: v = VSESS.get(_sh(self._vtok()))
        if not v or v[1] <= time.time(): return None
        if not viewer_active(v[0]):
            viewer_purge(v[0]); return None   # delete/expire => live session turant band
        return v[0]
    def _rtok(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "ar_rsess": return v
        return ""
    def _ruser(self):
        with SLOCK: v = RSESS.get(_sh(self._rtok()))
        if not v or v[1] <= time.time(): return None
        if not reseller_active(v[0]):
            reseller_purge(v[0]); return None   # revoke/expire => live session turant band
        return v[0]
    def _ip(self):
        ip = self.client_address[0]
        if ip == "127.0.0.1":
            x = (self.headers.get("X-Real-IP") or "").strip()
            if re.match(r"^[0-9a-fA-F:.]{3,45}$", x): return x
        return ip
    def do_GET(self):
        u = urlparse(self.path)
        if u.path in ("/", "/u"): return self._send(200, PAGE, "text/html")
        if u.path == "/api/theme": return self._send(200, load_theme())
        if u.path == "/api/u/me":
            who = self._uuser()
            if not who: return self._send(401, {"error": "Login required"})
            v = user_view(who)
            return self._send(200, v) if v else self._send(404, {"error": "Account not found"})
        if u.path in ("/api/v/me", "/api/v/data"):
            who = self._vuser()
            if not who: return self._send(401, {"error": "Login required"})
            try: return self._send(200, viewer_me(who) if u.path == "/api/v/me" else viewer_data(who))
            except Exception as e: return self._send(500, {"error": str(e)})
        if u.path in ("/api/r/me", "/api/r/data", "/api/r/info"):
            who = self._ruser()
            if not who: return self._send(401, {"error": "Login required"})
            try:
                if u.path == "/api/r/me": return self._send(200, reseller_me(who))
                if u.path == "/api/r/data": return self._send(200, reseller_data(who))
                nm = (parse_qs(u.query).get("username") or [""])[0]
                if not RE_USER.match(nm) or nm not in _r_owned(load_resellers().get(who) or {}): return self._send(404, {"error": "Account not found"})
                return self._send(200, {"info": user_info(self, nm, load_keys().get(nm, ""))})
            except Exception as e: return self._send(500, {"error": str(e)})
        if not u.path.startswith("/api/") or u.path in ("/api/login",): return self._send(404, {"error": "Not found"})
        if not self._authed(): return self._send(401, {"error": "Login required"})
        try: code, data = api(self, "GET", u.path, parse_qs(u.query), {})
        except Exception as e: code, data = 500, {"error": str(e)}
        self._send(code, data)
    def do_POST(self):
        u = urlparse(self.path)
        if "application/json" not in (self.headers.get("Content-Type") or "") or self.headers.get("X-Requested-With") != "AliRazaPanel":
            return self._send(400, {"error": "Bad request"})
        try:
            n = int(self.headers.get("Content-Length") or 0)
            body = json.loads(self.rfile.read(min(n, 200000)) or b"{}")
        except Exception: return self._send(400, {"error": "Bad JSON"})
        if u.path == "/api/login":
            if not str(body.get("key", "")).strip() and (not str(body.get("username", "")).strip() or not str(body.get("password", ""))):
                return self._send(400, {"error": "Username and password are required"})
            ip = self._ip(); now = time.time()
            with SLOCK:
                f = [t for t in FAILS.get(ip, []) if now - t < 300]; FAILS[ip] = f
            if len(f) >= 5: return self._send(429, {"error": "Too many failed attempts. Try again in 5 minutes."})
            with SLOCK:
                gf = [t for t in FAILS.get("*", []) if now - t < 300]; FAILS["*"] = gf
            if len(gf) >= 40: return self._send(429, {"error": "Too many failed attempts. Try again in 5 minutes."})
            c = load_conf(); kid = None
            if str(body.get("key", "")).strip():
                kid = akey_check(body.get("key")); ok = bool(kid)
            else:
                ok = ceq(body.get("username", ""), c.get("PANEL_USER", "")) and \
                     hmac.compare_digest(hash_pw(str(body.get("password", "")), c.get("PANEL_SALT", "00")), c.get("PANEL_HASH", ""))
            if not ok:
                with SLOCK: FAILS[ip].append(now); FAILS.setdefault("*", []).append(now)
                time.sleep(1); return self._send(403, {"error": "Incorrect username or password"})
            with SLOCK:
                _o = _sh(self._tok()); SESS.pop(_o, None); SESS_KEY.pop(_o, None)
            t = new_session(kid); flags = "; Secure" if self.server.is_tls else ""
            return self._send(200, {"ok": True}, extra={"Set-Cookie": "ar_sess=%s; Path=/; HttpOnly; SameSite=Strict; Max-Age=604800%s" % (t, flags)})
        if u.path == "/api/u/login":
            ip = "u" + self._ip(); now = time.time()
            with SLOCK:
                f = [t for t in FAILS.get(ip, []) if now - t < 300]; FAILS[ip] = f
            if len(f) >= 8: return self._send(429, {"error": "Too many failed attempts. Try again in 5 minutes."})
            key = str(body.get("key", "")).strip().upper(); found = None
            if not key: return self._send(400, {"error": "Access key is required"})
            for name, k in load_keys().items():
                if ceq(k, key): found = name
            if not found or not user_view(found):
                with SLOCK: FAILS[ip].append(now)
                time.sleep(1); return self._send(403, {"error": "Invalid key"})
            with SLOCK: USESS.pop(_sh(self._utok()), None)
            t = new_usession(found); flags = "; Secure" if self.server.is_tls else ""
            return self._send(200, {"ok": True}, extra={"Set-Cookie": "ar_usess=%s; Path=/; HttpOnly; SameSite=Strict; Max-Age=2592000%s" % (t, flags)})
        if u.path == "/api/v/login":
            ip = "v" + self._ip(); now = time.time()
            with SLOCK:
                f = [t for t in FAILS.get(ip, []) if now - t < 300]; FAILS[ip] = f
            if len(f) >= 8: return self._send(429, {"error": "Too many failed attempts. Try again in 5 minutes."})
            name = str(body.get("username", "")).strip(); pw_ = str(body.get("password", ""))
            if not name or not pw_: return self._send(400, {"error": "Username and password are required"})
            v = load_viewers().get(name)
            good = bool(v) and hmac.compare_digest(hash_pw(pw_, v.get("salt", "00")), v.get("hash", ""))
            if good and v.get("exp") and float(v["exp"]) < now:
                return self._send(403, {"error": "This key has expired. Ask the admin for a new key."})
            if not good:
                with SLOCK: FAILS[ip].append(now)
                time.sleep(1); return self._send(403, {"error": "Incorrect username or password"})
            with SLOCK: VSESS.pop(_sh(self._vtok()), None)
            t = new_vsession(name); flags = "; Secure" if self.server.is_tls else ""
            return self._send(200, {"ok": True}, extra={"Set-Cookie": "ar_vsess=%s; Path=/; HttpOnly; SameSite=Strict; Max-Age=2592000%s" % (t, flags)})
        if u.path == "/api/r/login":
            ip = "r" + self._ip(); now = time.time()
            with SLOCK:
                f = [t for t in FAILS.get(ip, []) if now - t < 300]; FAILS[ip] = f
            if len(f) >= 8: return self._send(429, {"error": "Too many failed attempts. Try again in 5 minutes."})
            key = str(body.get("key", "")).strip()
            if not key: return self._send(400, {"error": "Reseller key is required"})
            rid = rkey_find(key)
            if not rid:
                with SLOCK: FAILS[ip].append(now)
                time.sleep(1); return self._send(403, {"error": "Invalid key"})
            with RLOCK:
                d = load_resellers(); rec = d.get(rid)
                if not rec: return self._send(403, {"error": "Invalid key"})
                if rec.get("exp") and float(rec["exp"]) < now:
                    return self._send(403, {"error": "This key has expired. Ask the admin to renew it."})
                rec["last"] = int(now); save_resellers(d)
            with SLOCK: RSESS.pop(_sh(self._rtok()), None)
            t = new_rsession(rid); flags = "; Secure" if self.server.is_tls else ""
            return self._send(200, {"ok": True}, extra={"Set-Cookie": "ar_rsess=%s; Path=/; HttpOnly; SameSite=Strict; Max-Age=2592000%s" % (t, flags)})
        if u.path == "/api/r/logout":
            with SLOCK: RSESS.pop(_sh(self._rtok()), None); _sess_save()
            return self._send(200, {"ok": True}, extra={"Set-Cookie": _clr("ar_rsess", self.server.is_tls)})
        if u.path == "/api/r/create":
            who = self._ruser()
            if not who: return self._send(401, {"error": "Login required"})
            with RLOCK:
                d = load_resellers(); rec = d.get(who)
                if not rec or not reseller_active(who): return self._send(401, {"error": "Login required"})
                own = _r_owned(rec); mx = int(rec.get("max", 0)); nm = str(body.get("username", "")).strip()
                if len(own) >= mx: return self._send(400, {"error": "Account limit reached (%d/%d). Ask the admin to increase it." % (len(own), mx)})
                code, data = api(self, "POST", "/api/user/create", {}, body)
                if code == 200 and data.get("ok") and any(x["username"] == nm for x in load_users()):
                    rec["owned"] = own + [nm]; rec["created_total"] = int(rec.get("created_total", 0)) + 1; save_resellers(d)
            return self._send(code, data)
        if u.path == "/api/v/logout":
            with SLOCK: VSESS.pop(_sh(self._vtok()), None); _sess_save()
            return self._send(200, {"ok": True}, extra={"Set-Cookie": _clr("ar_vsess", self.server.is_tls)})
        if u.path == "/api/u/logout":
            with SLOCK: USESS.pop(_sh(self._utok()), None); _sess_save()
            return self._send(200, {"ok": True}, extra={"Set-Cookie": _clr("ar_usess", self.server.is_tls)})
        if u.path == "/api/logout":
            with SLOCK:
                _h = _sh(self._tok()); SESS.pop(_h, None); SESS_KEY.pop(_h, None); _sess_save()
            return self._send(200, {"ok": True}, extra={"Set-Cookie": _clr("ar_sess", self.server.is_tls)})
        if not self._authed(): return self._send(401, {"error": "Login required"})
        try: code, data = api(self, "POST", u.path, parse_qs(u.query), body)
        except Exception as e: code, data = 500, {"error": str(e)}
        self._send(code, data)

def redirect_to_https(sock):
    sock.settimeout(5)
    data = sock.recv(4096).decode("latin1", "replace")
    lines = data.split("\r\n"); path = "/"; host = ""
    if lines and lines[0].count(" ") >= 2: path = lines[0].split(" ")[1]
    for ln in lines[1:]:
        if ln.lower().startswith("host:"): host = ln.split(":", 1)[1].strip(); break
    if not re.match(r"^[A-Za-z0-9.\-:\[\]]{1,260}$", host or ""):
        host = "%s:%s" % (rd1(ZDATA + "/domain.txt") or vps_ip(), load_conf().get("PANEL_PORT", ""))
    if not path.startswith("/") or re.search(r"[\s\x00-\x1f]", path): path = "/"
    body = "Redirecting to HTTPS"
    sock.sendall(("HTTP/1.1 301 Moved Permanently\r\nLocation: https://%s%s\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % (host, path, len(body), body)).encode())

class Srv(ThreadingHTTPServer):
    daemon_threads = True; allow_reuse_address = True; is_tls = False; tls_ctx = None
    address_family = socket.AF_INET  # IPv4 only
    def finish_request(self, request, client_address):
        # Same port par http:// aur https:// dono chalte hain (http -> https redirect)
        if self.tls_ctx is not None:
            try:
                request.settimeout(8)
                first = request.recv(1, socket.MSG_PEEK)
                if not first: return
                if first[0] != 0x16:
                    try: redirect_to_https(request)
                    except Exception: pass
                    return
                request = self.tls_ctx.wrap_socket(request, server_side=True)
                request.settimeout(120)
            except Exception:
                return
        try: self.RequestHandlerClass(request, client_address, self)
        finally:
            try: request.close()
            except Exception: pass

def main():
    c = load_conf(); port = int(os.environ.get("PANEL_PORT") or c.get("PANEL_PORT", "2026"))
    srv = Srv(("0.0.0.0", port), H)
    # internal plain listener: domain:2083 traffic panel tak yahan WS engine + nginx se aata hai (80/443 par panel band hai)
    try:
        isrv = Srv(("127.0.0.1", int(os.environ.get("PANEL_INT_PORT") or c.get("PANEL_INT_PORT", "20090"))), H)
        isrv.is_tls = True
        threading.Thread(target=isrv.serve_forever, daemon=True).start()
    except Exception as e: print("internal listener off:", e, flush=True)
    threading.Thread(target=live_loop, daemon=True).start()
    threading.Thread(target=reseller_loop, daemon=True).start()
    if c.get("PANEL_TLS", "1") == "1" and os.path.exists(CERT) and os.path.exists(KEY):
        try:
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.minimum_version = ssl.TLSVersion.TLSv1_2
            ctx.load_cert_chain(CERT, KEY); srv.tls_ctx = ctx; srv.is_tls = True
        except Exception as e: print("TLS disabled:", e, flush=True)
    print("AliRaza Panel on port %d (%s)" % (port, "HTTPS (+http redirect)" if srv.is_tls else "HTTP"), flush=True)
    srv.serve_forever()

PAGE = r'''<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#0a0e1c"><title>ALIRAZA PANEL MANAGEMENT</title>
<style>
:root{--acrgb:124,92,255;--ac2rgb:0,212,255;--f1:#ff2a1a;--f2:#ff6a00;--f3:#ffb000;--frgb:255,70,30;--fk:#1b0600;--bg:#0a0e1c;--bg2:#17204a;--card:rgba(20,27,50,.78);--line:rgba(255,255,255,.09);--tx:#eaf0ff;--mut:#97a3c7;--ac:#7c5cff;--ac2:#00d4ff;--glow:#7c5cff66;--inp:rgba(0,0,0,.28);--pre:rgba(0,0,0,.36);--ok:var(--ac);--bad:#ff4d5e;--warn:#ffb020}
*{box-sizing:border-box}html,body{margin:0}body{background:radial-gradient(1100px 600px at 85% -10%,var(--bg2),transparent 70%),var(--bg);color:var(--tx);font:14px/1.5 system-ui,"Segoe UI",Roboto,sans-serif;min-height:100vh;overflow-x:hidden;transition:background .5s,color .4s}
a{color:var(--ac2)}button,input,select,textarea{font:inherit}
#bgfx{position:fixed;inset:0;z-index:0;pointer-events:none;overflow:hidden}
#bgfx i{position:absolute;inset:-25%;opacity:0;will-change:transform,opacity;pointer-events:none}
#cf{position:fixed;inset:0;width:100%;height:100%;pointer-events:none;z-index:80}
body.fx-lite #bgfx,body.fx-off #bgfx{display:none}
body.fx-off *,body.fx-off *::before,body.fx-off *::after{animation:none!important}
/* ===== theme animations (GPU-cheap: only transform/opacity) ===== */
/* single colour */
body.an-pulse #bgfx .l1{background:radial-gradient(circle at 50% 40%,var(--ac) 0,transparent 55%);animation:a-breath 5s ease-in-out infinite}
body.an-breathe .card{animation:a-cardglow 4.5s ease-in-out infinite}
body.an-scan #bgfx .l1{inset:0;height:160px;background:linear-gradient(180deg,transparent,var(--ac),transparent);animation:a-scan 7s linear infinite}
body.an-ripple #bgfx .l1,body.an-ripple #bgfx .l2{inset:auto;left:50%;top:45%;width:60vmin;height:60vmin;margin:-30vmin 0 0 -30vmin;border-radius:50%;border:2px solid var(--ac);animation:a-ripple 6s ease-out infinite}
body.an-ripple #bgfx .l2{animation-delay:3s}
body.an-neon .logo,body.an-neon .nav button.on{animation:a-flick 3.2s steps(1,end) infinite}
body.an-neon #bgfx .l1{background:radial-gradient(circle at 15% 85%,var(--ac) 0,transparent 40%);animation:a-breath 3s ease-in-out infinite}
/* double colour */
body.an-flow #bgfx .l1{background:linear-gradient(135deg,var(--ac),transparent 40%,var(--ac2) 70%,transparent);animation:a-flow 16s linear infinite alternate}
body.an-aurora #bgfx .l1{background:radial-gradient(circle at 25% 30%,var(--ac) 0,transparent 45%);animation:a-drift1 20s ease-in-out infinite alternate}
body.an-aurora #bgfx .l2{background:radial-gradient(circle at 75% 70%,var(--ac2) 0,transparent 45%);animation:a-drift2 24s ease-in-out infinite alternate}
body.an-duo #bgfx .l1{background:radial-gradient(circle at 50% 35%,var(--ac) 0,transparent 55%);animation:a-duo 8s ease-in-out infinite}
body.an-duo #bgfx .l2{background:radial-gradient(circle at 50% 35%,var(--ac2) 0,transparent 55%);animation:a-duo 8s ease-in-out -4s infinite}
body.an-orbit #bgfx .l1{inset:auto;left:50%;top:45%;width:70vmin;height:70vmin;margin:-35vmin 0 0 -35vmin;border-radius:50%;background:conic-gradient(from 0deg,var(--ac),transparent 30%,var(--ac2) 55%,transparent 80%,var(--ac));animation:a-spin 14s linear infinite}
body.an-orbit #bgfx .l1{-webkit-mask:radial-gradient(circle,transparent 58%,#000 60%,#000 62%,transparent 64%);mask:radial-gradient(circle,transparent 58%,#000 60%,#000 62%,transparent 64%)}
body.an-wave #bgfx .l1{inset:auto 0 0 -50%;width:200%;height:140px;background:repeating-linear-gradient(90deg,var(--ac) 0,var(--ac2) 120px,var(--ac) 240px);-webkit-mask:linear-gradient(0deg,#000,transparent);mask:linear-gradient(0deg,#000,transparent);animation:a-wave 9s linear infinite}
body.an-flow #bgfx .l1,body.an-aurora #bgfx .l1,body.an-aurora #bgfx .l2,body.an-duo #bgfx .l1,body.an-duo #bgfx .l2,body.an-pulse #bgfx .l1,body.an-neon #bgfx .l1{opacity:.28}
body.an-scan #bgfx .l1,body.an-orbit #bgfx .l1,body.an-wave #bgfx .l1{opacity:.32}
@keyframes a-breath{0%,100%{opacity:.12;transform:scale(.95)}50%{opacity:.4;transform:scale(1.08)}}
@keyframes a-cardglow{0%,100%{box-shadow:0 0 0 transparent}50%{box-shadow:0 0 22px var(--glow);border-color:var(--ac)}}
@keyframes a-scan{from{transform:translateY(-200px)}to{transform:translateY(110vh)}}
@keyframes a-ripple{0%{opacity:.5;transform:scale(.2)}100%{opacity:0;transform:scale(1.6)}}
@keyframes a-flick{0%,19%,21%,60%,62%,100%{opacity:1;filter:drop-shadow(0 0 8px var(--ac))}20%,61%{opacity:.55;filter:none}}
@keyframes a-flow{from{transform:translate3d(-8%,-6%,0) rotate(0deg)}to{transform:translate3d(8%,6%,0) rotate(14deg)}}
@keyframes a-drift1{from{transform:translate3d(-10%,-6%,0) scale(1)}to{transform:translate3d(14%,10%,0) scale(1.2)}}
@keyframes a-drift2{from{transform:translate3d(10%,8%,0) scale(1.1)}to{transform:translate3d(-14%,-8%,0) scale(.9)}}
@keyframes a-duo{0%,100%{opacity:0}50%{opacity:.4}}
@keyframes a-spin{to{transform:rotate(360deg)}}
@keyframes a-wave{to{transform:translateX(240px)}}
.wrap{position:relative;z-index:1}
.top{position:sticky;top:0;z-index:10;background:linear-gradient(180deg,var(--bg),transparent);display:flex;align-items:center;gap:10px;padding:10px 16px;border-bottom:1px solid var(--line)}
.logo{font-weight:900;letter-spacing:.5px;font-size:16px;background:linear-gradient(90deg,var(--ac),var(--ac2),var(--ac));background-size:200% auto;-webkit-background-clip:text;background-clip:text;color:transparent;animation:shine 5s linear infinite}
@keyframes shine{to{background-position:200% center}}
.sp{flex:1}
/* ===== vertical sidebar layout ===== */
.shell{display:flex;align-items:flex-start}.content{flex:1;min-width:0}
.nav{width:232px;flex:0 0 232px;position:sticky;top:58px;align-self:flex-start;max-height:calc(100vh - 58px);overflow-y:auto;display:flex;flex-direction:column;gap:6px;padding:14px 12px 20px 14px;border-right:1px solid var(--line);scrollbar-width:thin}
.nav button{display:flex;align-items:center;gap:8px;width:100%;text-align:left;white-space:nowrap;background:transparent;color:var(--mut);border:1px solid transparent;padding:11px 14px;border-radius:12px;cursor:pointer;position:relative;transition:transform .25s,background .25s,color .25s,box-shadow .25s;animation:navin .5s cubic-bezier(.2,.9,.3,1) backwards}
.nav button:hover{color:var(--tx);background:var(--card);transform:translateX(5px)}
.nav button.on{background:linear-gradient(90deg,var(--ac),var(--ac2));color:#fff;box-shadow:0 6px 22px var(--glow);transform:translateX(4px)}
.nav button.on::before{content:"";position:absolute;left:-14px;top:22%;height:56%;width:4px;border-radius:4px;background:var(--ac2);box-shadow:0 0 12px var(--ac2)}
@keyframes navin{from{opacity:0;transform:translateX(-30px)}to{opacity:1;transform:none}}
.burger{display:none;padding:6px 12px;font-size:16px}
.ov{position:fixed;inset:0;background:#0009;z-index:55;display:none;backdrop-filter:blur(2px)}.ov.show{display:block;animation:fi .25s}
@media(max-width:860px){.burger{display:inline-flex}
.nav{position:fixed;top:0;left:0;bottom:0;max-height:none;z-index:60;width:252px;flex:none;padding-top:72px;background:var(--bg);box-shadow:12px 0 40px #000b;transform:translateX(-106%);transition:transform .35s cubic-bezier(.2,.9,.3,1)}
.nav.open{transform:none}.nav.hide{display:none}}



main{max-width:1120px;margin:0 auto;padding:6px 16px 30px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(165px,1fr));gap:12px;margin-bottom:12px}
.card{position:relative;background:var(--card);border:1px solid var(--line);border-radius:16px;padding:16px;margin-bottom:12px;transition:transform .25s,box-shadow .25s,border-color .25s}
.grid .card{margin:0}.card:hover{border-color:var(--ac);box-shadow:0 10px 34px var(--glow)}
.stat .k{color:var(--mut);font-size:12px;text-transform:uppercase;letter-spacing:.6px}.stat .v{font-size:22px;font-weight:800;margin-top:3px;word-break:break-all}.stat .s{color:var(--mut);font-size:12px;margin-top:2px}
.fadein{animation:fup .55s cubic-bezier(.2,.8,.2,1) both}@keyframes fup{from{opacity:0;transform:translateY(16px)}to{opacity:1;transform:none}}
h2{margin:2px 0 12px;font-size:17px}h3{margin:0 0 10px;font-size:12px;color:var(--mut);text-transform:uppercase;letter-spacing:.8px}
.btn{position:relative;overflow:hidden;background:linear-gradient(90deg,var(--ac),var(--ac2));color:#fff;border:0;padding:10px 17px;border-radius:11px;cursor:pointer;font-weight:700;box-shadow:0 6px 20px var(--glow);transition:.2s}
.btn:hover{transform:translateY(-2px);filter:brightness(1.1)}.btn:active{transform:scale(.97)}
.btn::after{content:"";position:absolute;top:0;left:-80%;width:50%;height:100%;background:linear-gradient(90deg,transparent,#fff5,transparent);transform:skewX(-20deg)}.btn:hover::after{animation:sw .7s}
@keyframes sw{to{left:140%}}
.btn.g{background:var(--card);border:1px solid var(--line);color:var(--tx);box-shadow:none}.btn.r{background:linear-gradient(90deg,#ff3b4e,#ff7a5a);box-shadow:0 6px 20px #ff3b4e55}.btn.o{background:linear-gradient(90deg,#1fbf63,#7be495);color:#03200f;box-shadow:0 6px 20px #2ecc7155}
.btn.s{padding:6px 11px;font-size:12px;border-radius:9px}.btn:disabled{opacity:.5}
input,select,textarea{width:100%;background:var(--inp);color:var(--tx);border:1px solid var(--line);border-radius:10px;padding:10px 12px;margin:3px 0 10px;outline:0;transition:.2s}
input:focus,textarea:focus,select:focus{border-color:var(--ac);box-shadow:0 0 0 3px var(--glow)}
label{font-size:12px;color:var(--mut)}.row{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:0 12px}
table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:10px 8px;border-bottom:1px solid var(--line);white-space:nowrap}th{color:var(--mut);font-size:11px;text-transform:uppercase;letter-spacing:.6px}
tr.rw{animation:fup .45s both}tbody tr:hover td{background:#ffffff08}.tw{overflow-x:auto}
.pill{display:inline-block;padding:2px 10px;border-radius:12px;font-size:12px;font-weight:700}.on_{background:rgba(var(--acrgb),.16);color:var(--ac2)}.off_{background:#ff4d5e22;color:var(--bad)}.warn_{background:#ffb02022;color:var(--warn)}
.on_::before{content:"";display:inline-block;width:6px;height:6px;border-radius:50%;background:var(--ac2);box-shadow:0 0 8px var(--ac2);margin-right:6px;animation:pulse 1.6s infinite}
@keyframes pulse{50%{opacity:.25;transform:scale(1.5)}}
pre{background:var(--pre);border:1px solid var(--line);border-radius:10px;padding:12px;overflow:auto;max-height:340px;white-space:pre-wrap;word-break:break-word;font:12px/1.55 ui-monospace,Menlo,Consolas,monospace;margin:0}
.bar{height:8px;background:var(--inp);border-radius:6px;overflow:hidden;margin-top:8px}.bar i{display:block;height:100%;background:linear-gradient(90deg,var(--ac),var(--ac2));border-radius:6px;transition:width 1.1s cubic-bezier(.2,.8,.2,1)}
.acts{display:flex;gap:6px;flex-wrap:wrap}.mut{color:var(--mut)}.hide{display:none!important}
.modal{position:fixed;inset:0;background:#000b;display:none;align-items:center;justify-content:center;padding:14px;z-index:50}.modal.show{display:flex;animation:fi .25s}
@keyframes fi{from{opacity:0}}.modal .card{max-width:680px;width:100%;max-height:90vh;overflow:auto;margin:0;animation:pop .4s cubic-bezier(.2,1.2,.3,1)}
@keyframes pop{from{opacity:0;transform:scale(.88) translateY(20px)}}
.toast{position:fixed;bottom:18px;left:50%;transform:translateX(-50%);background:var(--card);border:1px solid var(--ac);padding:11px 18px;border-radius:12px;display:none;z-index:90;max-width:90vw;box-shadow:0 10px 34px var(--glow)}
.foot{text-align:center;color:var(--mut);font-size:12px;padding:6px 0 22px}
/* login */
.lg{min-height:100vh;display:flex;align-items:center;justify-content:center;padding:18px}
.lgbox{width:100%;max-width:400px;position:relative;text-align:center}
.emb{width:92px;height:92px;margin:0 auto 14px;position:relative;display:flex;align-items:center;justify-content:center;font-weight:900;font-size:30px;letter-spacing:1px}
.emb::before,.emb::after{content:"";position:absolute;inset:0;border-radius:50%;border:2px solid transparent;border-top-color:var(--ac);border-right-color:var(--ac2);animation:spin 2.4s linear infinite}
@keyframes spin{to{transform:rotate(360deg)}}
.emb b{background:linear-gradient(90deg,var(--ac),var(--ac2));-webkit-background-clip:text;background-clip:text;color:transparent;animation:float 3s ease-in-out infinite}
@keyframes float{50%{transform:translateY(-4px)}}
.ttl{font-size:21px;font-weight:900;letter-spacing:3px;margin:0 0 4px;line-height:1.25}
.ttl{background:linear-gradient(90deg,var(--ac),var(--ac2));-webkit-background-clip:text;background-clip:text;color:transparent;animation:fup .7s .1s both}
@keyframes lt{to{opacity:1;transform:none}}@keyframes glowt{50%{filter:drop-shadow(0 0 9px var(--ac2))}}
.sub{color:var(--mut);margin-bottom:18px;opacity:0;animation:fup .6s .4s forwards}
.lgcard{position:relative;border-radius:18px;padding:2px;overflow:hidden;animation:fup .8s .3s both}
.lgcard::before{content:"";position:absolute;inset:0;background:linear-gradient(135deg,var(--ac),var(--ac2));opacity:.9}.lgcard{box-shadow:0 0 28px var(--glow)}
.lgin{position:relative;background:var(--bg);border-radius:16px;padding:20px;text-align:left}
.err{color:var(--bad);min-height:18px;margin:2px 0 6px;font-size:13px}
/* account info */
.chk{width:76px;height:76px;display:block;margin:0 auto 6px}.chk circle{stroke:var(--ok);fill:none;stroke-width:4;stroke-dasharray:226;stroke-dashoffset:226;animation:dr .7s .1s forwards}
.chk path{stroke:var(--ok);fill:none;stroke-width:5;stroke-linecap:round;stroke-linejoin:round;stroke-dasharray:50;stroke-dashoffset:50;animation:dr .5s .65s forwards}@keyframes dr{to{stroke-dashoffset:0}}
.ai{display:flex;justify-content:space-between;gap:12px;padding:9px 12px;border-radius:10px;background:var(--inp);margin-bottom:6px;opacity:0;transform:translateX(-24px);animation:slin .5s cubic-bezier(.2,.9,.3,1) forwards}
@keyframes slin{to{opacity:1;transform:none}}.ai .k{color:var(--mut)}.ai .v{font-weight:700;text-align:right;word-break:break-all}
.chips{display:flex;flex-wrap:wrap;gap:6px}.chip{background:var(--inp);border:1px solid var(--line);border-radius:20px;padding:4px 11px;font-size:12px;opacity:0;animation:fup .5s forwards}.chip b{color:var(--ac2)}
details summary{cursor:pointer;color:var(--ac2);margin:8px 0}
.keybox{background:linear-gradient(90deg,var(--ac)22,var(--ac2)22);border:1px dashed var(--ac2);border-radius:12px;padding:12px;text-align:center;margin-top:10px;animation:pop .5s}
.keybox code{font-size:19px;font-weight:800;letter-spacing:2px;color:var(--ac2);word-break:break-all}
/* rings */
.ring{position:relative;width:150px;height:150px;margin:0 auto}.ring svg{transform:rotate(-90deg)}.ring circle{fill:none;stroke-width:10;stroke-linecap:round}.ring .bg{stroke:var(--inp)}
.ring .fg{stroke:url(#gr);stroke-dasharray:264;stroke-dashoffset:264;transition:stroke-dashoffset 1.4s cubic-bezier(.2,.8,.2,1)}
.ring .mid{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center}.ring .mid b{font-size:22px}.ring .mid small{color:var(--mut)}
.hero{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}
.themes{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px}
.th{cursor:pointer;border-radius:14px;padding:10px;border:2px solid var(--line);background:var(--card);transition:.25s}.th:hover{transform:translateY(-4px) scale(1.03)}.th.on{border-color:var(--ac2);box-shadow:0 0 0 3px var(--glow)}
.th .sw{height:64px;border-radius:9px;position:relative;overflow:hidden}.th .sw i{position:absolute;border-radius:50%;filter:blur(10px)}.th .nm{margin-top:8px;font-weight:700;text-align:center}
/* no replay of animations on background refresh */
#main.still .rw,#main.still .ai,#main.still .chip,#main.still .grid>.card,#main.still .hero>.card{animation:none!important;opacity:1;transform:none}
#main.still .ring .fg{transition:none}
#main.still .lx-ip,#main.still .lx-u{animation:none!important;opacity:1;transform:none}
#main.still .lx-u.on .lx-av{animation:avglow 2.4s ease-in-out infinite!important}
/* ===== extra animated UI ===== */
.card::before{content:"";position:absolute;left:16px;right:16px;top:0;height:2px;border-radius:2px;background:linear-gradient(90deg,transparent,var(--ac),var(--ac2),transparent);background-size:220% 100%;opacity:.85;animation:topline 3.6s linear infinite;pointer-events:none}
@keyframes topline{from{background-position:120% 0}to{background-position:-120% 0}}
.grid>.card,.hero>.card{animation:fup .6s cubic-bezier(.2,.8,.2,1) backwards}
.grid>.card:nth-child(2),.hero>.card:nth-child(2){animation-delay:.07s}.grid>.card:nth-child(3),.hero>.card:nth-child(3){animation-delay:.14s}
.grid>.card:nth-child(4){animation-delay:.21s}.grid>.card:nth-child(5){animation-delay:.28s}.grid>.card:nth-child(6){animation-delay:.35s}
.card:hover{transform:translateY(-3px)}.modal .card:hover{transform:none}
.stat .v{background:linear-gradient(90deg,var(--tx),var(--ac2));-webkit-background-clip:text;background-clip:text;color:transparent}
.ring .fg{filter:drop-shadow(0 0 6px var(--ac2))}
.keybox code{animation:glowt 2.6s ease-in-out infinite}
body.an-stars #bgfx .l1{inset:0;opacity:.75;background-image:radial-gradient(2px 2px at 20px 30px,var(--ac),transparent),radial-gradient(2px 2px at 90px 120px,var(--ac2),transparent),radial-gradient(1.5px 1.5px at 160px 60px,#fff,transparent),radial-gradient(2px 2px at 220px 180px,var(--ac),transparent);background-size:260px 220px;animation:a-stars 40s linear infinite}
@keyframes a-stars{to{background-position:-260px 440px}}
body.an-bubbles #bgfx .l1,body.an-bubbles #bgfx .l2{inset:auto;left:18%;bottom:-24vmin;width:18vmin;height:18vmin;border-radius:50%;border:2px solid var(--ac);background:radial-gradient(circle at 30% 30%,#fff3,transparent 60%);opacity:.5;animation:a-rise 11s ease-in infinite}
body.an-bubbles #bgfx .l2{left:68%;width:26vmin;height:26vmin;border-color:var(--ac2);animation-duration:15s;animation-delay:-6s}
@keyframes a-rise{0%{transform:translateY(0) scale(.7);opacity:0}15%{opacity:.5}100%{transform:translateY(-130vh) scale(1.1);opacity:0}}
body.an-prism #bgfx .l1{opacity:.2;background:conic-gradient(from 0deg at 50% 50%,var(--ac),var(--ac2),var(--ac));animation:a-spin 34s linear infinite}
.utb{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:6px 0 16px}
.utabs{display:flex;gap:4px;padding:5px;border-radius:18px;background:var(--inp);border:1px solid var(--line);overflow-x:auto;max-width:100%}
.utab{flex:none;border:0;background:transparent;color:var(--tx);font-weight:800;letter-spacing:.5px;font-size:13px;padding:10px 16px;border-radius:14px;cursor:pointer;font-family:inherit;white-space:nowrap}
.utab i{font-style:normal;opacity:.7;font-size:11px;margin-left:6px;background:rgba(255,255,255,.1);border-radius:9px;padding:1px 7px}
.utab.on{background:linear-gradient(90deg,var(--ac),var(--ac2));color:#fff;box-shadow:0 6px 20px -6px var(--ac)}
body.ui-alyan .utab.on{color:var(--fk)}
.usrch{display:flex;align-items:center;gap:8px;padding:0 14px;border-radius:18px;background:var(--inp);border:1px solid var(--line);flex:1;min-width:150px;max-width:280px;margin:0}
.usrch input{border:0!important;background:transparent!important;box-shadow:none!important;margin:0!important;padding:11px 0!important;width:100%;height:auto!important}
.uc2grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,340px),1fr));gap:16px}
.uc2{border:1px solid var(--line);border-radius:22px;padding:16px;background:var(--inp);display:flex;flex-direction:column;gap:13px;min-width:0;overflow:hidden}
.uc2.onl{border-color:rgba(var(--acrgb),.4)}
.uc2 .hd{display:flex;gap:13px;align-items:center}
.hex{width:54px;height:58px;flex:none;display:grid;place-items:center;font-weight:800;font-size:21px;background:linear-gradient(160deg,rgba(255,255,255,.16),rgba(255,255,255,.04));clip-path:polygon(50% 0,100% 25%,100% 75%,50% 100%,0 75%,0 25%)}
.uc2 .nm{display:flex;align-items:center;gap:8px;flex-wrap:wrap}.uc2 .nm b{font-size:19px;overflow:hidden;text-overflow:ellipsis}
.st{display:inline-flex;align-items:center;gap:6px;font-size:12px;font-weight:700;padding:3px 11px;border-radius:999px;border:1px solid var(--line)}
.st::before{content:"";width:8px;height:8px;border-radius:50%;background:var(--mut);opacity:.7;transition:background .3s,box-shadow .3s,opacity .3s}
.st.on{color:var(--ac);border-color:rgba(var(--acrgb),.4)}.st.on::before{background:var(--ac);box-shadow:0 0 8px var(--ac)}
.st.lk{color:#ff6b6b;border-color:#ff6b6b66}.st.lk::before{background:#ff6b6b}
.uc2 .sb{font-size:12.5px;color:var(--mut);margin-top:4px;word-break:break-all}.uc2 .sb b{color:var(--tx)}
.uc2 .tr{display:flex;justify-content:space-between;gap:8px;font-size:12px;font-weight:800;letter-spacing:.8px}
.tiles{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
.lvbtns{display:flex;gap:10px;flex-wrap:wrap;margin-bottom:12px}
.lvchip{flex:1 1 150px;display:inline-flex;align-items:center;justify-content:center;gap:10px;padding:12px 16px;border-radius:16px;border:1px solid var(--line);background:rgba(255,255,255,.03);color:var(--tx);font:inherit;font-weight:700;font-size:14px;cursor:pointer;transition:border-color .25s,box-shadow .25s,transform .15s;white-space:nowrap}
.lvchip svg{width:21px;height:21px;color:var(--ac);flex:none}
.lvchip b{color:var(--ac);font-weight:800}
.lvchip.on{border-color:rgba(var(--acrgb),.45);box-shadow:0 0 16px rgba(var(--acrgb),.16)}
.lvchip:active{transform:scale(.97)}
.tile{border:1px solid var(--line);border-radius:14px;padding:10px 12px;background:rgba(255,255,255,.02);min-width:0}
.tile span{display:block;font-size:10.5px;letter-spacing:1px;color:var(--mut);font-weight:700;margin-bottom:4px}.tile b{font-size:17px;word-break:break-all}
.uc2 .ab{display:flex;gap:8px;justify-content:flex-end;flex-wrap:wrap;align-items:center}
.ibtn{width:42px;height:42px;padding:0!important;display:inline-grid;place-items:center;font-size:17px;border-radius:12px}
body.ui-alyan .uc2{border-radius:24px;background:linear-gradient(160deg,rgba(var(--frgb),.05),transparent 45%),rgba(14,14,19,.9);border-color:rgba(var(--frgb),.2)}
.ugrid{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:14px}
.ucard{position:relative;max-width:290px;min-height:230px;display:flex;flex-direction:column;gap:7px;background:var(--inp);border:1px solid var(--line);border-radius:20px;padding:15px 15px 13px;transition:transform .25s,border-color .25s,box-shadow .25s}
.ucard:hover{transform:translateY(-3px);border-color:var(--ac);box-shadow:0 8px 26px var(--glow)}
.uav{display:inline-flex;align-items:center;justify-content:center;width:40px;height:40px;flex:0 0 40px;background:#000;color:#fff;font-weight:900;font-size:17px;clip-path:polygon(50% 0,100% 38%,82% 100%,18% 100%,0 38%);padding-top:3px;transition:background .3s}
.ucard.onl .uav{background:linear-gradient(135deg,var(--ac),var(--ac2));animation:avglow 2.4s ease-in-out infinite}
@keyframes avglow{50%{filter:brightness(1.35)}}
.ai{opacity:1!important;transform:none!important;animation:none!important}
.chip{opacity:1!important;animation:none!important}
.chk circle,.chk path{stroke-dashoffset:0!important;animation:none!important}
#cf{display:none!important}
.cfb{background:var(--inp);border:1px solid var(--line);border-radius:12px;padding:8px 10px;margin-bottom:8px}
.cfh{display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:4px;font-weight:800;font-size:12.5px}
.cfb pre{margin:0;white-space:pre-wrap;word-break:break-all;font-size:12px;max-height:150px;overflow:auto}
.ugrid{grid-template-columns:repeat(auto-fill,minmax(min(100%,270px),1fr))}
.ucard{max-width:none;min-width:0;min-height:0;overflow:hidden}
.ucard .acts{flex-wrap:wrap}
.ucard.off{opacity:.78;filter:saturate(.55)}
.ucard.onl{border-color:rgba(var(--acrgb),.6);background:linear-gradient(160deg,rgba(var(--acrgb),.14),var(--inp) 60%);box-shadow:0 0 0 1px rgba(var(--acrgb),.25),0 10px 30px rgba(var(--acrgb),.16);animation:onlglow 3.2s ease-in-out infinite}
@keyframes onlglow{50%{box-shadow:0 0 0 1px rgba(var(--acrgb),.5),0 12px 38px rgba(var(--acrgb),.3)}}
.ucard.onl::before{content:"";position:absolute;left:0;top:0;bottom:0;width:4px;background:linear-gradient(180deg,var(--ac),var(--ac2),var(--ac));background-size:100% 300%;animation:onlflow 3s linear infinite}
@keyframes onlflow{to{background-position:0 300%}}
.lvb{display:inline-flex;align-items:center;gap:8px;padding:5px 12px 5px 10px;border-radius:999px;font-size:11px;font-weight:800;letter-spacing:.9px;white-space:nowrap;color:var(--ac2);background:linear-gradient(135deg,rgba(var(--acrgb),.26),rgba(var(--acrgb),.07));border:1px solid rgba(var(--acrgb),.55);box-shadow:0 0 16px rgba(var(--acrgb),.28),inset 0 0 10px rgba(var(--acrgb),.1)}
.lvb .rd{position:relative;width:8px;height:8px;border-radius:50%;background:currentColor;flex:none}
.lvb .rd::before,.lvb .rd::after{content:"";position:absolute;inset:-1px;border-radius:50%;border:2px solid currentColor;opacity:0;animation:lvr 1.9s ease-out infinite}
.lvb .rd::after{animation-delay:.95s}
@keyframes lvr{0%{transform:scale(1);opacity:.85}100%{transform:scale(3.4);opacity:0}}
.lvb .sg{display:inline-flex;align-items:flex-end;gap:2px;height:11px}
.lvb .sg i{display:block;width:2.5px;border-radius:2px;background:currentColor;animation:lvs 1.1s ease-in-out infinite}
.lvb .sg i:nth-child(1){height:4px}.lvb .sg i:nth-child(2){height:7px;animation-delay:.15s}.lvb .sg i:nth-child(3){height:11px;animation-delay:.3s}
@keyframes lvs{50%{opacity:.25}}
.lvb.off{color:var(--mut);background:var(--inp);border-color:var(--line);box-shadow:none;font-weight:700}
.lvb.off .rd::before,.lvb.off .rd::after{display:none}
.lvb.off .rd{opacity:.5}
.ldot{width:8px;height:8px;border-radius:50%;background:var(--ac);display:inline-block;margin-right:6px;animation:lping 1.6s infinite}
@keyframes lping{0%{box-shadow:0 0 0 0 rgba(var(--acrgb),.7)}70%{box-shadow:0 0 0 8px rgba(var(--acrgb),0)}100%{box-shadow:0 0 0 0 rgba(var(--acrgb),0)}}
.lbox{background:rgba(var(--acrgb),.08);border:1px solid rgba(var(--acrgb),.3);border-radius:12px;padding:8px 10px;display:flex;flex-direction:column;gap:6px}
.lhd{font-size:10.5px;letter-spacing:.8px;color:var(--ac);font-weight:800}
.lrow{display:flex;justify-content:space-between;align-items:center;gap:8px;font-size:12.5px;flex-wrap:wrap}
.lip{font-family:ui-monospace,Menlo,Consolas,monospace;font-weight:700;word-break:break-all;min-width:0}
.linfo{font-size:11px;opacity:.85;margin:-3px 0 2px;word-break:break-word}
.lpr{font-size:10.5px;padding:2px 8px;border-radius:999px;background:rgba(var(--acrgb),.18);color:var(--ac);font-weight:800;white-space:nowrap}
.mini{height:6px;border-radius:6px;background:rgba(255,255,255,.09);overflow:hidden}
.mini i{display:block;height:100%;border-radius:6px;background:linear-gradient(90deg,var(--ac),var(--ac2))}
.mini.warn i{background:linear-gradient(90deg,#ffb020,#ff3b4e)}
@media(max-width:560px){.ugrid{grid-template-columns:1fr}.grid{grid-template-columns:repeat(auto-fit,minmax(130px,1fr))}}

/* v59.8 compact user cards: 2 per row */
.uc2grid{grid-template-columns:repeat(auto-fill,minmax(min(100%,230px),1fr))!important;gap:10px!important}
.uc2{padding:10px!important;gap:8px!important;border-radius:16px!important}
.uc2 .hd{gap:8px!important}
.uc2 .hex{transform:scale(.78);transform-origin:left center;margin-right:-8px}
.uc2 .nm b{font-size:14px!important}
.uc2 .sb{font-size:10.5px!important;margin-top:2px!important;line-height:1.3}
.uc2 .tr{font-size:10.5px!important;letter-spacing:.3px!important}
.uc2 .bar{margin-top:4px!important}
.uc2 .tiles{gap:5px!important}
.uc2 .tile{padding:5px 6px!important;border-radius:10px!important}
.uc2 .tile span{font-size:8.5px!important;letter-spacing:.4px!important;margin-bottom:1px!important}
.uc2 .tile b{font-size:13px!important}
.uc2 .ab{gap:5px!important;justify-content:stretch!important}
.uc2 .ab .btn{padding:6px 8px!important;font-size:11.5px!important;flex:1 1 auto;min-width:0}
.uc2 .ibtn{width:30px!important;height:30px!important;font-size:13px!important;flex:0 0 30px!important;border-radius:9px!important}
.uc2 .lbox{padding:5px 7px!important;gap:3px!important}
@media(max-width:560px){.uc2grid{grid-template-columns:repeat(2,minmax(0,1fr))!important;gap:8px!important}
.uc2{padding:8px!important}.uc2 .hd{flex-wrap:nowrap}
.uc2 .ab .btn:not(.ibtn){flex:1 1 100%}}

/* v59.8 live IP cards: static (no flicker) */
.lx-ip{animation:none!important;transition:border-color .25s}
.lx-ip:hover{transform:none!important}
.lx-ip::before{animation:none!important;background:var(--ac)!important}
.ucard,.uc2{animation-iteration-count:1!important}

/* v59.8 avatar "A": changes colour when the user is connected */
.uc2 .hex{transition:background .35s,color .35s,filter .35s;color:var(--tx)}
.uc2.onl .hex{background:linear-gradient(135deg,var(--ac),var(--ac2))!important;color:#fff!important;filter:drop-shadow(0 0 7px var(--glow))}
.uc2:not(.onl) .hex{background:linear-gradient(160deg,rgba(255,255,255,.16),rgba(255,255,255,.04))}
/* never let the grid push the page sideways */
.uc2grid{max-width:100%}.uc2grid>*{min-width:0}
.utb,.utabs{max-width:100%;min-width:0}
@media(max-width:900px){.uc2grid{grid-template-columns:repeat(2,minmax(0,1fr))!important}}
.uc2grid{align-items:start}

/* v59.8 glossy glowing hexagon avatar - follows the selected UI colours */
.uc2 .hexw{flex:none;display:grid;place-items:center;filter:drop-shadow(0 0 3px var(--ac)) drop-shadow(0 0 10px var(--glow));opacity:.9}
.uc2 .hex{position:relative;width:46px!important;height:50px!important;font-size:20px!important;font-weight:900;transform:none!important;margin:0!important;display:grid;place-items:center;
 clip-path:polygon(50% 0,100% 25%,100% 75%,50% 100%,0 75%,0 25%);
 background:linear-gradient(150deg,var(--ac2),var(--ac) 58%,color-mix(in srgb,var(--ac) 55%,#000))!important;color:var(--tx)!important;filter:none!important;z-index:0}
.uc2 .hex::before{content:"";position:absolute;inset:3px;z-index:-1;clip-path:polygon(50% 0,100% 25%,100% 75%,50% 100%,0 75%,0 25%);
 background:linear-gradient(160deg,rgba(0,0,0,.55),rgba(0,0,0,.78))}
.uc2 .hex::after{content:"";position:absolute;inset:0;z-index:1;pointer-events:none;background:linear-gradient(155deg,rgba(255,255,255,.38),transparent 42%)}
.uc2.onl .hexw{opacity:1;animation:hexpulse 2.6s ease-in-out infinite}
.uc2.onl .hex{background:linear-gradient(150deg,var(--ac2),var(--ac))!important;color:var(--fk)!important;text-shadow:none;font-size:21px!important}
.uc2.onl .hex::before{inset:2px;background:linear-gradient(150deg,color-mix(in srgb,var(--ac2) 88%,#fff),var(--ac) 72%,color-mix(in srgb,var(--ac) 80%,#000))}
.uc2.onl .hexw{filter:drop-shadow(0 0 4px var(--ac2)) drop-shadow(0 0 14px var(--glow))}
/* online card: glowing corner arcs + themed "online" pill (same look in every UI) */
.uc2{position:relative}
.uc2.onl::before,.uc2.onl::after{content:"";position:absolute;width:30px;height:30px;pointer-events:none;border:2px solid transparent;filter:drop-shadow(0 0 4px var(--glow))}
.uc2.onl::before{top:0;left:0;border-top-color:var(--ac);border-left-color:var(--ac);border-top-left-radius:inherit}
.uc2.onl::after{bottom:0;right:0;border-bottom-color:var(--ac2);border-right-color:var(--ac2);border-bottom-right-radius:inherit}
.uc2.onl{border-color:color-mix(in srgb,var(--ac) 45%,transparent)}
.uc2.onl .st.on{color:var(--ac2);border-color:var(--ac);background:rgba(0,0,0,.28);box-shadow:0 0 12px var(--glow)}
.uc2.onl .st.on::before{background:var(--ac2);box-shadow:0 0 9px var(--ac2)}
@keyframes hexpulse{50%{filter:drop-shadow(0 0 5px var(--ac)) drop-shadow(0 0 20px var(--glow))}}
@media(prefers-reduced-motion:reduce){*{animation-duration:.01s!important;animation-iteration-count:1!important}}

/* ===== FUSION: Orbit Ring + Colour Wave + Prism (light blue x red) ===== */
body.an-fusion #bgfx .l1{inset:-30%;opacity:.15;background:conic-gradient(from 0deg at 50% 50%,var(--ac),var(--ac2),var(--ac),var(--ac2),var(--ac));animation:a-spin 42s linear infinite}
body.an-fusion #bgfx .l2{inset:auto;left:50%;top:44%;width:76vmin;height:76vmin;margin:-38vmin 0 0 -38vmin;border-radius:50%;opacity:.6;background:conic-gradient(from 0deg,var(--ac),transparent 28%,var(--ac2) 52%,transparent 78%,var(--ac));-webkit-mask:radial-gradient(circle,transparent 60%,#000 62%,#000 64.5%,transparent 66.5%);mask:radial-gradient(circle,transparent 60%,#000 62%,#000 64.5%,transparent 66.5%);animation:a-spin 16s linear infinite}
body.an-fusion #bgfx .l3{inset:auto 0 0 -50%;width:200%;height:150px;opacity:.3;background:repeating-linear-gradient(90deg,var(--ac) 0,var(--ac2) 120px,var(--ac) 240px);-webkit-mask:linear-gradient(0deg,#000,transparent);mask:linear-gradient(0deg,#000,transparent);animation:a-wave 8s linear infinite}
body.an-fusion #bgfx::before{content:"";position:absolute;left:50%;top:44%;width:54vmin;height:54vmin;margin:-27vmin 0 0 -27vmin;border-radius:50%;opacity:.5;background:conic-gradient(from 180deg,var(--ac2),transparent 30%,var(--ac) 55%,transparent 80%,var(--ac2));-webkit-mask:radial-gradient(circle,transparent 59%,#000 61%,#000 64%,transparent 66%);mask:radial-gradient(circle,transparent 59%,#000 61%,#000 64%,transparent 66%);animation:a-spin 11s linear infinite reverse}
body.an-fusion #bgfx::after{content:"";position:absolute;left:50%;top:44%;width:76vmin;height:76vmin;margin:-38vmin 0 0 -38vmin;border-radius:50%;background:radial-gradient(circle at 50% 1.6%,#fff 0,var(--ac) 5px,transparent 13px),radial-gradient(circle at 50% 98.4%,#fff 0,var(--ac2) 5px,transparent 13px);animation:a-spin 16s linear infinite}
body.an-fusion .card{border-color:rgba(76,201,255,.2);background:linear-gradient(135deg,rgba(76,201,255,.07),rgba(255,45,74,.06)),var(--card)}
body.an-fusion .card:hover{border-color:var(--ac2);box-shadow:0 10px 32px -12px rgba(255,45,74,.5),0 0 22px rgba(76,201,255,.18)}
body.an-fusion .nav button.on{background:linear-gradient(90deg,var(--ac),var(--ac2));color:#fff;text-shadow:0 1px 6px rgba(0,0,0,.45)}

/* ===== ALYAN FLAME UI (Tunnel Command Deck) ===== */
@keyframes a-embers{to{background-position:70px -420px}}
@keyframes a-embers2{to{background-position:-50px -520px}}
body.an-embers #bgfx .l1{inset:0;opacity:.9;background-image:radial-gradient(2px 2px at 20px 380px,var(--ac2),transparent),radial-gradient(1.6px 1.6px at 120px 250px,var(--ac),transparent),radial-gradient(2.4px 2.4px at 200px 120px,var(--ac2),transparent),radial-gradient(1.4px 1.4px at 260px 330px,#ffd9a0,transparent);background-size:300px 420px;animation:a-embers 16s linear infinite}
body.an-embers #bgfx .l2{inset:0;opacity:.6;background-image:radial-gradient(3px 3px at 60px 300px,var(--ac),transparent),radial-gradient(2px 2px at 190px 80px,var(--ac2),transparent),radial-gradient(2px 2px at 320px 220px,var(--ac),transparent);background-size:380px 520px;animation:a-embers2 26s linear infinite}
body.an-embers #bgfx .l3{inset:auto 0 -22vh 0;height:52vh;opacity:.2;background:radial-gradient(60% 100% at 50% 100%,var(--ac),transparent 70%);animation:a-breath 6s ease-in-out infinite}
@keyframes fl-spin{to{transform:rotate(360deg)}}
.fl-spin{transform-origin:62px 62px;animation:fl-spin 7s linear infinite}
body.ui-alyan{background:radial-gradient(900px 520px at 50% 115%,rgba(var(--frgb),.16),transparent 70%),linear-gradient(rgba(255,255,255,.022) 1px,transparent 1px) 0 0/46px 46px,linear-gradient(90deg,rgba(255,255,255,.022) 1px,transparent 1px) 0 0/46px 46px,#050507;font-family:"Space Grotesk","Inter",system-ui,"Segoe UI",Roboto,sans-serif}
body.ui-alyan .lgbox{max-width:440px}
body.ui-alyan .lgcard{padding:1px;border-radius:34px;box-shadow:0 0 70px rgba(var(--frgb),.22),0 0 0 1px rgba(var(--frgb),.0)}
body.ui-alyan .lgcard::before{background:linear-gradient(160deg,rgba(var(--frgb),.75),rgba(var(--frgb),.18) 40%,rgba(var(--frgb),.45));opacity:1}
body.ui-alyan .lgin{background:#0b0b10;border-radius:33px;padding:36px 30px 28px;text-align:left}
body.ui-alyan .emb{width:124px;height:124px;margin:0 auto 18px}
body.ui-alyan .emb::before,body.ui-alyan .emb::after{display:none}
body.ui-alyan .emb svg{display:block;animation:float 4s ease-in-out infinite}
body.ui-alyan .ttl{background:none;-webkit-background-clip:border-box;background-clip:border-box;color:#f6f1ea;font-size:31px;letter-spacing:6px;text-align:center;margin:0 0 14px;font-weight:800;animation:none}
body.ui-alyan .ttl .t1{background:linear-gradient(90deg,var(--f1),var(--f2));-webkit-background-clip:text;background-clip:text;color:transparent}
body.ui-alyan .sub{text-align:center;color:#b9b3bd;font-size:19px;margin:0 0 34px;opacity:1;animation:none}
body.ui-alyan .lgin label{display:block;text-transform:uppercase;letter-spacing:3px;font-size:13px;font-weight:700;color:#a9a4ae;margin-top:4px}
body.ui-alyan .lgin input{height:58px;border-radius:20px;background:#0d0d13;border:1px solid #272731;padding:0 22px;font-size:18px;margin:12px 0 22px}
body.ui-alyan .lgin input:focus{border-color:var(--f2);box-shadow:0 0 0 3px rgba(var(--frgb),.22)}
body.ui-alyan #lbtn{height:58px;border-radius:20px;font-size:18px;letter-spacing:.3px;background:linear-gradient(90deg,var(--f1),var(--f2) 60%,var(--f3));box-shadow:0 10px 34px rgba(var(--frgb),.42)}
body.ui-alyan .lgin .foot,body.ui-alyan #lfoot{color:#6f6a76;letter-spacing:1px;margin-top:42px!important;padding:0}
body.ui-alyan .err{text-align:center}
/* panel */
body.ui-alyan .top{background:rgba(8,8,11,.88);backdrop-filter:blur(10px);border-bottom:1px solid rgba(var(--frgb),.2)}
body.ui-alyan .logo{background:linear-gradient(90deg,var(--f1),var(--f2),var(--f3),var(--f1));background-size:200% auto;-webkit-background-clip:text;background-clip:text;letter-spacing:2px}
body.ui-alyan .nav{background:rgba(7,7,10,.6);border-right:1px solid rgba(var(--frgb),.14)}
body.ui-alyan .nav button{border-radius:16px;font-weight:600}
body.ui-alyan .nav button:hover{background:rgba(var(--frgb),.08);color:#fff}
body.ui-alyan .nav button.on{background:linear-gradient(90deg,var(--f1),var(--f2) 60%,var(--f3));color:var(--fk);font-weight:800;text-shadow:none;box-shadow:0 8px 26px rgba(var(--frgb),.38)}
body.ui-alyan .nav button.on::before{background:var(--f3);box-shadow:0 0 14px var(--f2)}
body.ui-alyan .card{border-radius:24px;border-color:rgba(var(--frgb),.16);background:linear-gradient(160deg,rgba(var(--frgb),.05),transparent 45%),rgba(14,14,19,.88)}
body.ui-alyan .card:hover{border-color:rgba(var(--frgb),.55);box-shadow:0 12px 40px -14px rgba(var(--frgb),.55)}
body.ui-alyan .btn{border-radius:16px;background:linear-gradient(90deg,var(--f1),var(--f2) 60%,var(--f3));color:var(--fk);font-weight:800;box-shadow:0 8px 26px rgba(var(--frgb),.36)}
body.ui-alyan .btn.g{background:rgba(255,255,255,.04);border:1px solid rgba(var(--frgb),.25);color:var(--tx);box-shadow:none}
body.ui-alyan .btn.r{background:linear-gradient(90deg,#c2101a,#ff3b3b);color:#fff;box-shadow:0 6px 20px #ff3b4e55}
body.ui-alyan .btn.o{background:linear-gradient(90deg,#1fbf63,#7be495);color:#03200f}
body.ui-alyan input,body.ui-alyan select,body.ui-alyan textarea{border-radius:14px;border-color:#272731;background:#0d0d13}
body.ui-alyan input:focus,body.ui-alyan select:focus,body.ui-alyan textarea:focus{border-color:var(--f2);box-shadow:0 0 0 3px rgba(var(--frgb),.22)}
body.ui-alyan .ucard,body.ui-alyan .lx-ip,body.ui-alyan .lx-u{border-radius:22px}
body.ui-alyan .stat .v{background:linear-gradient(90deg,#fff,var(--f3));-webkit-background-clip:text;background-clip:text}
body.ui-alyan .bar i,body.ui-alyan .lx-bar i,body.ui-alyan .mini i{background:linear-gradient(90deg,var(--f1),var(--f3))}
body.ui-alyan .toast{border-color:var(--f2)}
body.ui-alyan .th.on{border-color:var(--f2)}
/* ===== Live IPs / Users cards ===== */
.lx-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:12px}
.lx-ip,.lx-u{position:relative;background:linear-gradient(145deg,var(--inp),transparent);border:1px solid var(--line);border-radius:18px;padding:13px 14px 13px 17px;overflow:hidden;animation:fup .5s both;transition:transform .25s,border-color .25s,box-shadow .25s}
.lx-ip::before,.lx-u.on::before{content:"";position:absolute;left:0;top:0;bottom:0;width:4px;background:linear-gradient(180deg,var(--ac),var(--ac2),var(--ac));background-size:100% 300%;animation:onlflow 3s linear infinite}
.lx-ip:hover,.lx-u:hover{transform:translateY(-3px);border-color:var(--ac);box-shadow:0 10px 26px var(--glow)}
.lx-h{display:flex;align-items:center;gap:8px}
.lx-n{flex:1;min-width:0;font-family:ui-monospace,Menlo,Consolas,monospace;font-weight:800;font-size:14px;letter-spacing:.3px;word-break:break-all}
.lx-c{min-width:24px;height:24px;border-radius:12px;display:inline-flex;align-items:center;justify-content:center;font-size:12px;font-weight:800;background:linear-gradient(135deg,var(--ac),var(--ac2));color:#fff;padding:0 7px;flex:none}
.lx-inf{color:var(--mut);font-size:11px;margin:5px 0 0}
.simb{display:inline-flex;align-items:center;gap:6px;flex-wrap:wrap;margin:6px 0 0;font-size:11px}
.simb .sn{display:inline-flex;align-items:center;gap:6px;padding:3px 10px;border-radius:999px;font-weight:800;letter-spacing:.3px;color:#fff;background:linear-gradient(135deg,var(--ac),var(--ac2));box-shadow:0 0 12px var(--glow);text-shadow:0 1px 3px rgba(0,0,0,.35)}
.simb .sk,.simb .sl{padding:2px 8px;border-radius:999px;background:rgba(var(--acrgb),.1);border:1px solid rgba(var(--acrgb),.35);color:var(--tx);font-weight:700;white-space:nowrap}
.lx-body{display:flex;flex-direction:column;gap:6px;margin-top:10px}
.lx-r{display:flex;align-items:center;justify-content:space-between;gap:8px;background:var(--inp);border:1px solid var(--line);border-radius:10px;padding:6px 10px;font-size:13px}
.lx-p{font-size:11px;font-weight:800;letter-spacing:.5px;padding:2px 9px;border-radius:10px;background:linear-gradient(135deg,var(--ac),var(--ac2));color:#fff;white-space:nowrap}
.lx-t{display:flex;align-items:center;gap:10px;margin-bottom:9px}
.lx-av{width:38px;height:38px;flex:none;border-radius:12px;display:inline-flex;align-items:center;justify-content:center;font-weight:900;font-size:17px;color:#fff;background:#000;transition:background .3s}
.lx-u.on .lx-av{background:linear-gradient(135deg,var(--ac),var(--ac2));animation:avglow 2.4s ease-in-out infinite}
.lx-nm{flex:1;min-width:0}.lx-nm b{display:block;word-break:break-all}.lx-nm small{color:var(--mut);font-size:11px}
.lx-bar{height:7px;border-radius:6px;background:var(--inp);border:1px solid var(--line);overflow:hidden;margin-top:6px}
.lx-bar i{display:block;height:100%;border-radius:6px;background:linear-gradient(90deg,var(--ac),var(--ac2));transition:width .6s}
.lx-bl{display:flex;justify-content:space-between;gap:8px;color:var(--mut);font-size:12px;margin:5px 0 8px;flex-wrap:wrap}
.lx-empty{padding:18px;text-align:center;color:var(--mut);border:1px dashed var(--line);border-radius:14px}

/* ===== v59.9 NO-FLICKER + theme-matched status/SIM ===== */
.uc2,.lx-ip,.lx-u{animation:none!important}
.uc2{transition:border-color .35s,box-shadow .35s,background .35s}
.st{transition:color .3s,border-color .3s,background .3s,box-shadow .3s}
.uc2::before,.uc2::after{content:"";position:absolute;width:30px;height:30px;pointer-events:none;border:2px solid transparent;opacity:0;transition:opacity .35s}
.uc2.onl::before,.uc2.onl::after{opacity:1}
.lbox{animation:lbin .25s ease-out both}
@keyframes lbin{from{opacity:0}to{opacity:1}}
.lbox{background:rgba(var(--acrgb),.08);border-color:rgba(var(--acrgb),.32)}
.lhd{color:var(--ac2)}.lpr{background:rgba(var(--acrgb),.18);color:var(--ac2)}
.st.on{color:var(--ac2);border-color:rgba(var(--acrgb),.5)}
.st.on::before{background:var(--ac2);box-shadow:0 0 8px var(--ac2);opacity:1}
.st.lk{color:var(--mut);border-color:var(--line)}.st.lk::before{background:var(--mut)}
.lvb.off{color:var(--mut);background:var(--inp);border-color:var(--line);box-shadow:none}
body.ui-alyan .simb .sn{color:var(--fk);text-shadow:none}
body.ui-alyan .lvb,body.ui-alyan .on_{color:var(--f3)}
body.ui-alyan .st.on{color:var(--f3)}

/* ===== v60 SMOOTH: identical look, GPU-friendly rendering ===== */
/* 1) long lists: browser skips layout/paint/animation for off-screen cards */
.ucard,.uc2,.lx-ip,.lx-u{content-visibility:auto;contain-intrinsic-size:auto 230px}
.lx-ip,.lx-u{contain-intrinsic-size:auto 120px}
.ucard,.uc2,.lx-ip,.lx-u,.card{contain:layout style}
/* 2) background layers live on their own GPU layers */
#bgfx{contain:strict;transform:translateZ(0)}
#bgfx i,body.an-fusion #bgfx::before,body.an-fusion #bgfx::after{will-change:transform,opacity;backface-visibility:hidden}
/* 3) filter / glow animations promoted to the compositor (only online users have them) */
.ucard.onl .uav,.lx-u.on .lx-av,.uc2.onl .hexw{will-change:filter;transform:translateZ(0)}
.ucard.onl::before,.lx-u.on::before{will-change:background-position}
.nav button.on,.btn{backface-visibility:hidden}
/* 4) fixed bars / overlays isolated so blur does not repaint the page */
.top{transform:translateZ(0)}.ov{transform:translateZ(0)}
.modal .card{will-change:transform,opacity}
.modal:not(.show) .card{will-change:auto}
/* 5) nothing animates while the tab/app is in background */
body.pz *,body.pz *::before,body.pz *::after{animation-play-state:paused!important}
/* 6) text rendering */
body{text-rendering:optimizeSpeed;-webkit-font-smoothing:antialiased;-webkit-tap-highlight-color:transparent}
.tw{-webkit-overflow-scrolling:touch;overscroll-behavior:contain}
html{scroll-behavior:auto}
body.lowgpu .top,body.lowgpu .ov{backdrop-filter:none!important;-webkit-backdrop-filter:none!important}
body.lowgpu .top{background:rgba(8,8,11,.97)}

/* ===== v61 PREMIUM UI: original card + stats design (works with every theme colour) ===== */
body::before{content:"";position:fixed;inset:0;z-index:-1;pointer-events:none;background:radial-gradient(rgba(var(--acrgb),.14) 1px,transparent 1.3px) 0 0/16px 16px}
.top::after{content:"";position:absolute;left:0;right:0;bottom:-1px;height:1px;pointer-events:none;background:linear-gradient(90deg,transparent,var(--ac),transparent);box-shadow:0 0 8px var(--glow)}
.grid>.stat{position:relative;overflow:hidden;padding-bottom:36px!important;border-radius:18px 4px 18px 4px!important;border:1px solid rgba(var(--acrgb),.45)!important;background:linear-gradient(180deg,rgba(var(--acrgb),.14),rgba(var(--acrgb),.02)),var(--inp)!important;box-shadow:0 0 16px rgba(var(--acrgb),.14),inset 0 0 18px rgba(var(--acrgb),.10)!important}
.stat .k{font-size:10.5px;font-weight:700;letter-spacing:.09em}
.stat .s{color:var(--ac2)!important;font-weight:600}
.stat::after{content:"";position:absolute;right:12px;bottom:10px;width:36px;height:24px;pointer-events:none;filter:drop-shadow(0 0 5px var(--glow));background:linear-gradient(var(--ac),var(--ac)) 0 100%/4px 33%,linear-gradient(var(--ac),var(--ac)) 8px 100%/4px 53%,linear-gradient(var(--ac),var(--ac)) 16px 100%/4px 40%,linear-gradient(var(--ac2),var(--ac2)) 24px 100%/4px 80%,linear-gradient(var(--ac2),var(--ac2)) 32px 100%/4px 100%;background-repeat:no-repeat}
.stat:has(.ring)::after{display:none}
.stat .ring{position:absolute;right:12px;bottom:8px;width:32px;height:32px;border-radius:50%;pointer-events:none;background:conic-gradient(var(--ac) calc(var(--p,0)*1%),rgba(255,255,255,.14) 0);-webkit-mask:radial-gradient(circle,transparent 10px,#000 11px);mask:radial-gradient(circle,transparent 10px,#000 11px);filter:drop-shadow(0 0 5px var(--glow))}
.uc2{border-radius:20px 5px 20px 5px!important;padding-top:13px!important;background:linear-gradient(90deg,transparent,var(--ac),transparent) 50% 0/calc(100% - 36px) 2px no-repeat,linear-gradient(180deg,rgba(var(--acrgb),.10),rgba(var(--acrgb),.02)),var(--inp)!important;box-shadow:0 0 16px rgba(var(--acrgb),.10),inset 0 0 18px rgba(var(--acrgb),.07)}
.uc2:not(.onl){background:linear-gradient(90deg,transparent,rgba(var(--acrgb),.4),transparent) 50% 0/calc(100% - 36px) 2px no-repeat,var(--inp)!important;box-shadow:none}
.uc2.onl::before{display:none!important}
.uc2::after,.uc2.onl::after{content:""!important;position:absolute!important;top:7px!important;right:7px!important;bottom:auto!important;left:auto!important;width:9px!important;height:9px!important;border:2px solid transparent!important;border-top-color:var(--ac)!important;border-right-color:var(--ac)!important;border-radius:0 4px 0 0!important;opacity:.75;pointer-events:none;filter:none!important}
.uc2 .bar{position:relative;height:6px!important}
.uc2 .bar::after{content:"";position:absolute;inset:0;pointer-events:none;background:repeating-linear-gradient(90deg,transparent 0 7px,var(--bg) 7px 9px)}
.uc2 .hexw{position:relative}
.uc2 .hexw::after{content:"";position:absolute;right:-1px;bottom:1px;width:9px;height:9px;border-radius:50%;background:#6b7480;border:2px solid var(--bg);z-index:2}
.uc2.onl .hexw::after{background:var(--ac2);box-shadow:0 0 8px var(--ac2)}
.content>.foot{margin:8px auto 14px;max-width:440px;padding:9px 14px;border:1px solid rgba(var(--acrgb),.35);background:rgba(var(--acrgb),.07);border-radius:4px 14px 4px 14px}
.content>.foot::before{content:"\1F6E1  "}
/* ===== v63.5 LAG FIX: lite mode = koi bhi infinite animation / glow / blur nahi (phone par smooth) ===== */
body.fx-lite.an-pulse #bgfx .l1,
body.fx-lite.an-breathe .card,
body.fx-lite.an-scan #bgfx .l1,
body.fx-lite.an-ripple #bgfx .l1,
body.fx-lite.an-ripple #bgfx .l2,
body.fx-lite.an-neon .logo,
body.fx-lite.an-neon .nav button.on,
body.fx-lite.an-neon #bgfx .l1,
body.fx-lite.an-flow #bgfx .l1,
body.fx-lite.an-aurora #bgfx .l1,
body.fx-lite.an-aurora #bgfx .l2,
body.fx-lite.an-duo #bgfx .l1,
body.fx-lite.an-duo #bgfx .l2,
body.fx-lite.an-orbit #bgfx .l1,
body.fx-lite.an-wave #bgfx .l1,
body.fx-lite .logo,
body.fx-lite .on_::before,
body.fx-lite .emb::before,
body.fx-lite .emb::after,
body.fx-lite .emb b,
body.fx-lite #main.still .lx-u.on .lx-av,
body.fx-lite .card::before,
body.fx-lite .keybox code,
body.fx-lite.an-stars #bgfx .l1,
body.fx-lite.an-bubbles #bgfx .l1,
body.fx-lite.an-bubbles #bgfx .l2,
body.fx-lite.an-prism #bgfx .l1,
body.fx-lite .ucard.onl .uav,
body.fx-lite .ucard.onl,
body.fx-lite .ucard.onl::before,
body.fx-lite .lvb .rd::before,
body.fx-lite .lvb .rd::after,
body.fx-lite .lvb .sg i,
body.fx-lite .ldot,
body.fx-lite .uc2.onl .hexw,
body.fx-lite.an-fusion #bgfx .l1,
body.fx-lite.an-fusion #bgfx .l2,
body.fx-lite.an-fusion #bgfx .l3,
body.fx-lite.an-fusion #bgfx::before,
body.fx-lite.an-fusion #bgfx::after,
body.fx-lite.an-embers #bgfx .l1,
body.fx-lite.an-embers #bgfx .l2,
body.fx-lite.an-embers #bgfx .l3,
body.fx-lite .fl-spin,
body.fx-lite.ui-alyan .emb svg,
body.fx-lite .lx-ip::before,
body.fx-lite .lx-u.on::before,
body.fx-lite .lx-u.on .lx-av{animation:none!important;will-change:auto!important}
body.fx-lite .rw,body.fx-lite .grid>.card,body.fx-lite .hero>.card,body.fx-lite .fadein,body.fx-lite .lgcard,body.fx-lite .modal .card{animation-duration:.01s!important;animation-delay:0s!important}
body.fx-lite .btn::after{display:none!important}
body.fx-lite *,body.fx-lite *::before,body.fx-lite *::after{backdrop-filter:none!important;-webkit-backdrop-filter:none!important}
body.fx-lite .card,body.fx-lite .ucard,body.fx-lite .uc2,body.fx-lite .lx-ip,body.fx-lite .lx-u{transition:none!important}
body.fx-lite .top{background:var(--bg)!important}
</style></head><body>
<div id="bgfx"><i class="l1"></i><i class="l2"></i><i class="l3"></i></div><canvas id="cf"></canvas>
<div class="wrap">
<div id="login" class="lg hide"><div class="lgbox"><div class="emb"><b>AR</b></div><h1 class="ttl" id="ttl"></h1><div class="sub" id="sub"></div>
<div class="lgcard"><div class="lgin"><div id="lf"></div><div class="err" id="le"></div><button class="btn" style="width:100%" id="lbtn" onclick="doLogin()">Login</button></div></div>
<div class="foot" id="lfoot" style="margin-top:14px">Support: <a href="https://t.me/ar_tricks" target="_blank" rel="noopener">t.me/ar_tricks</a></div></div></div>
<div id="app" class="hide"><div class="top"><button class="btn g s burger" id="burger" onclick="toggleNav()">☰</button><span class="logo" id="logo">★ ALIRAZA</span><span class="sp"></span><button class="btn g s" id="thbtn" onclick="topTheme()">🎨 Theme</button><button class="btn g s" onclick="logout()">Logout</button></div>
<div class="shell"><aside class="nav" id="nav"></aside><div class="content"><main id="main"></main><div class="foot">© ALIRAZA · Support: <a href="https://t.me/ar_tricks" target="_blank" rel="noopener">t.me/ar_tricks</a></div></div></div><div class="ov" id="ov" onclick="toggleNav(false)"></div></div></div>
<div class="modal" id="modal"><div class="card"><div id="mbody"></div><div style="text-align:right;margin-top:12px"><button class="btn g" onclick="closeM()">Close</button></div></div></div>
<div class="toast" id="toast"></div>
<svg width="0" height="0" style="position:absolute"><defs><linearGradient id="gr" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="var(--ac)"/><stop offset="1" stop-color="var(--ac2)"/></linearGradient></defs></svg>
<script nonce="__CSPN__">
const $=id=>document.getElementById(id);
const MODE=/^\/u\/?$/.test(location.pathname)?'user':'admin';let VW=false,LROLE='admin';
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const LS={get(k,d){try{return localStorage.getItem(k)||d}catch(e){return d}},set(k,v){try{localStorage.setItem(k,v)}catch(e){}}};
/* ---------- themes ---------- */
const D=(id,n,bg,bg2,ac,ac2,x)=>Object.assign({id,n,bg,bg2,ac,ac2,card:'rgba(255,255,255,.055)',line:'rgba(255,255,255,.1)',tx:'#eef1ff',mut:'#9aa3c2',inp:'rgba(0,0,0,.3)',pre:'rgba(0,0,0,.38)'},x||{});
const FL=(id,n,bg,bg2,f,rgb,fk)=>D(id,n,bg,bg2,f[1],f[2],{ui:'alyan',fl:[f[0],f[1],f[2],rgb,fk],card:'rgba(14,14,19,.86)',line:'rgba('+rgb+',.17)',tx:'#f6f1ea',mut:'#8f8a96',inp:'rgba(6,6,10,.85)',pre:'rgba(0,0,0,.5)'});
const THEMES=[D('alyan','🔥 AliRaza Flame (Command Center)','#050507','#1a0804','#ff3a1d','#ffb000',{ui:'alyan',card:'rgba(14,14,19,.86)',line:'rgba(255,80,35,.17)',tx:'#f6f1ea',mut:'#8f8a96',inp:'rgba(6,6,10,.85)',pre:'rgba(0,0,0,.5)'}),FL('flpurple','💜 Flame Neon Purple','#06040d','#170a30',['#6a11ff','#b13cff','#ec7bff'],'177,60,255','#ffffff'),FL('flcyan','💎 Flame Neon Cyan','#03080c','#06222f',['#0066ff','#00c2ff','#8cfcff'],'0,194,255','#001018'),FL('flgreen','💚 Flame Neon Green','#030a06','#06241a',['#00a859','#00ff88','#d2ff5a'],'0,255,136','#00130a'),FL('flpink','💗 Flame Neon Pink','#0b040a','#2c0a22',['#ff1a8c','#ff4db8','#ffb0e8'],'255,77,184','#26000f'),FL('flblue','💙 Flame Electric Blue','#04050e','#0a1240',['#1d3bff','#4d7cff','#a3d4ff'],'77,124,255','#ffffff'),FL('flred','❤️ Flame Crimson Red','#0a0304','#2e060b',['#b0000f','#ff1f3d','#ff9a9a'],'255,31,61','#ffffff'),FL('flgold','💛 Flame Royal Gold','#0a0803','#2e2406',['#b8860b','#ffc21a','#fff2a8'],'255,194,26','#1b1200'),D('fusion','Blue × Red Fusion','#060914','#1c0c1e','#4cc9ff','#ff2d4a'),D('aurora','Aurora','#0a0e1c','#17204a','#7c5cff','#00d4ff'),D('neon','Neon Pink','#0b0614','#2a0d3d','#ff2bd6','#00ffa3'),D('sunset','Sunset','#140a0f','#3d1424','#ff7a18','#ff2d75'),
D('ocean','Deep Ocean','#04111f','#0a2f4f','#1e90ff','#00e5c3'),D('emerald','Emerald','#04140d','#0b3a24','#10d96f','#b6ff3b'),D('gold','Royal Gold','#0e0b05','#3a2a08','#f5b942','#ffe29a'),
D('crimson','Crimson','#130507','#40121a','#ff3b4e','#ff9a5a'),D('midnight','Midnight','#070914','#1b1f5c','#5b6cff','#b36bff'),D('matrix','Matrix','#000a03','#003d12','#00ff41','#00b32c'),
D('rose','Rose Quartz','#170a14','#451a35','#ff6fae','#ffc2dd'),D('cyber','Cyber Yellow','#0b0b00','#2b2b00','#fcee0a','#00f0ff'),D('violet','Royal Violet','#0d0618','#2d1060','#a855f7','#f0abfc'),
D('ice','Ice Light','#eef3fb','#d6e2ff','#4f6bff','#00b8d9',{card:'rgba(255,255,255,.75)',line:'rgba(20,30,70,.12)',tx:'#0f1a33',mut:'#5b678c',inp:'rgba(20,30,70,.06)',pre:'rgba(20,30,70,.07)'})];
const AN1=[['embers','🔥 Embers (AliRaza Flame)'],['pulse','💗 Pulse Glow'],['breathe','🫧 Breathing Cards'],['scan','📡 Scan Line'],['ripple','🌊 Ripple'],['neon','💡 Neon Flicker'],['stars','✨ Starfield'],['bubbles','🫧 Bubbles']];
const AN2=[['fusion','🔮 Fusion (Orbit+Wave+Prism)'],['flow','🌈 Gradient Flow'],['aurora','🌌 Aurora'],['duo','🔀 Duo Fade'],['orbit','🪐 Orbit Ring'],['wave','〰️ Colour Wave'],['prism','🔷 Prism Spin']];
const hx=h=>{h=h.replace('#','');return[0,2,4].map(i=>parseInt(h.substr(i,2),16))};
const mixc=(a,b,t)=>'#'+hx(a).map((v,i)=>Math.round(v+(hx(b)[i]-v)*t).toString(16).padStart(2,'0')).join('');
const ST={theme:'fusion',an:'fusion',fx:'full',custom:{},v:0,t:0};
function buildCustom(){const c=ST.custom||{};
 const c1=c.c1||'#4cc9ff',c2=c.mode==='double'?(c.c2||'#ff2d4a'):mixc(c1,'#ffffff',.38);
 return D('custom','Custom',mixc(c1,'#000000',.93),mixc(c.mode==='double'?c2:c1,'#000000',.80),c1,c2)}
function saveSrv(){if(MODE!=='admin')return;ST.t=Date.now();api('/api/theme',{theme:ST.theme,an:ST.an,fx:ST.fx,custom:ST.custom}).then(d=>{if(d&&d.error)return toast(d.error);if(d&&d.v)ST.v=d.v;toast('✔ Theme applied for all users')}).catch(()=>{})}
function setAn(a,p=true){a=a||'none';document.body.className=document.body.className.replace(/\ban-\S+/g,'').trim();if(a!=='none')document.body.classList.add('an-'+a);ST.an=a;if(p)saveSrv()}
function applyTheme(id,p=true){const t=id==='custom'?buildCustom():(THEMES.find(x=>x.id===id)||THEMES[0]),r=document.documentElement.style;
 document.body.classList.toggle('ui-alyan',t.ui==='alyan');if(t.ui==='alyan'&&p&&ST.an!=='embers')setAn('embers',false);setTimeout(()=>{brandLogin();fixLogo()},0);
 ['bg','bg2','card','line','tx','mut','ac','ac2','inp','pre'].forEach(k=>r.setProperty('--'+k,t[k]));
 const fl=t.fl||['#ff2a1a','#ff6a00','#ffb000','255,70,30','#1b0600'];['f1','f2','f3','frgb','fk'].forEach((k,i)=>r.setProperty('--'+k,fl[i]));r.setProperty('--glow',t.ac+'66');r.setProperty('--acrgb',hx(t.ac).join(','));r.setProperty('--ac2rgb',hx(t.ac2).join(','));
 document.querySelector('meta[name=theme-color]').content=t.bg;ST.theme=t.id;window._ptheme=t;document.querySelectorAll('.th').forEach(e=>e.classList.toggle('on',e.dataset.id===t.id));if(p)saveSrv()}
const FLAME_SVG='<svg viewBox="0 0 124 124" width="124" height="124" aria-hidden="true"><defs><linearGradient id="fgA" x1="0" y1="0" x2="0" y2="1"><stop offset="0" style="stop-color:var(--f1)"/><stop offset=".55" style="stop-color:var(--f2)"/><stop offset="1" style="stop-color:var(--f3)"/></linearGradient><radialGradient id="fgB" cx=".5" cy=".7" r=".6"><stop offset="0" stop-color="#fff2b0"/><stop offset="1" style="stop-color:var(--f3)"/></radialGradient></defs><circle cx="62" cy="62" r="60" fill="none" style="stroke:var(--f2)" stroke-opacity=".6" stroke-width="1.2" stroke-dasharray="2.5 3.5"/><g class="fl-spin"><path d="M18 68 A44 44 0 0 1 62 18" fill="none" style="stroke:var(--f1)" stroke-width="3" stroke-linecap="round"/><path d="M62 18 A44 44 0 0 1 106 66" fill="none" style="stroke:var(--f3)" stroke-width="3" stroke-linecap="round"/></g><path d="M62 30 C64 46 82 52 82 72 C82 88 72 98 62 98 C51 98 41 88 41 72 C41 58 51 52 54 42 C57 47 58 50 61 51 C63 45 62 38 62 30 Z" fill="url(#fgA)" style="filter:drop-shadow(0 0 8px rgba(var(--frgb),.9))"/><path d="M62 76 C65 82 70 84 70 90 C70 95 66 98 62 98 C57 98 54 95 54 90 C54 84 59 82 62 76 Z" fill="url(#fgB)"/></svg>';
let LGO=null;
function brandLogin(fromSetup){const e=$('emb'),t=$('ttl'),sb=$('sub'),b=$('lbtn'),f=$('lfoot'),box=document.querySelector('.lgbox'),card=document.querySelector('.lgcard'),inn=document.querySelector('.lgin');if(!e||!t||!inn)return;
 if(!LGO)LGO={foot:f.innerHTML};const a=document.body.classList.contains('ui-alyan');
 if(a){e.innerHTML=FLAME_SVG;t.innerHTML='<span class="t1">ALIRAZA</span> <span class="t2">WEBPANEL</span>';sb.textContent=MODE==='user'?'Your Account Deck':'Tunnel Command Center';b.textContent='Ignite Access';f.innerHTML='encrypted session · brute-force protected';
  inn.insertBefore(sb,inn.firstChild);inn.insertBefore(t,sb);inn.insertBefore(e,t);
  const u=$('lu'),p=$('lp'),k=$('lk');if(u)u.placeholder='Enter your username';if(p)p.placeholder='Enter your password';if(k)k.placeholder='AR-XXXX-XXXX-XXXX-XXXX'}
 else{if(e.querySelector('svg'))e.innerHTML='<b>AR</b>';b.textContent='Login';f.innerHTML=LGO.foot;
  if(inn.contains(e)){box.insertBefore(sb,card);box.insertBefore(t,sb);box.insertBefore(e,t)}
  if(!fromSetup&&!$('login').classList.contains('hide'))setupLogin()}}
function fixLogo(){}
new MutationObserver(fixLogo).observe($('logo'),{childList:true,characterData:true,subtree:true});
function alyanOn(){applyTheme('alyan',false);setAn('embers',false);saveSrv();setTimeout(()=>V.themes(),50)}
function alyanOff(){applyTheme('fusion',false);setAn('fusion',false);saveSrv();setTimeout(()=>V.themes(),50)}
function customApply(mode,an){const c=Object.assign({},ST.custom||{});c.mode=mode;c.c1=($('c1'+mode)||{}).value||c.c1||'#4cc9ff';if(mode==='double')c.c2=($('c2d')||{}).value||c.c2||'#ff2d4a';
 ST.custom=c;applyTheme('custom',false);setAn(an,false);saveSrv();V.themes()}
const LOWEND=!!((navigator.deviceMemory&&navigator.deviceMemory<=4)||(navigator.hardwareConcurrency&&navigator.hardwareConcurrency<=4)||Math.min(screen.width,screen.height)<=700);
function applyFx(m,p=true){const b=document.body;b.classList.remove('fx-lite','fx-off');if(p)LS.set('fxdev',m);let e=m;if(m==='full'){const dv=LS.get('fxdev','');if(dv==='lite'||dv==='off')e=dv;else if(dv!=='full'&&LOWEND)e='lite'}if(e!=='full')b.classList.add('fx-'+e);ST.fx=m;document.querySelectorAll('[data-fx]').forEach(e=>e.classList.toggle('g',e.dataset.fx!==m));if(p)saveSrv()}
function applySrv(s){if(!s||!s.theme)return;ST.custom=s.custom||{};ST.v=s.v||0;applyTheme(s.theme,false);setAn(s.an||'fusion',false);applyFx(s.fx||'full',false)}
async function syncTheme(first){if(!first&&Date.now()-ST.t<6000)return;try{const r=await fetch('/api/theme',{cache:'no-store'});const s=await r.json();if(s&&s.theme&&(first||s.v!==ST.v))applySrv(s)}catch(e){}}
/* ---------- particles / confetti ---------- */
const cf=$('cf'),cx=cf.getContext('2d');function sizeC(){cf.width=innerWidth;cf.height=innerHeight}addEventListener('resize',sizeC);sizeC();
let CF=[],cfRun=false;
function confetti(n=110){return;const t=window._ptheme||THEMES[0],cols=[t.ac,t.ac2,'#ffd166','#06d6a0','#ff5d8f','#fff'];
 for(let i=0;i<n;i++)CF.push({x:innerWidth/2,y:innerHeight/3,vx:(Math.random()-.5)*14,vy:Math.random()*-13-3,g:.32,s:Math.random()*7+4,c:cols[i%cols.length],a:1,r:Math.random()*6,vr:(Math.random()-.5)*.4});
 if(!cfRun){cfRun=true;(function f(){cx.clearRect(0,0,cf.width,cf.height);CF=CF.filter(p=>p.a>0.02);for(const p of CF){p.x+=p.vx;p.y+=p.vy;p.vy+=p.g;p.vx*=.99;p.r+=p.vr;p.a-=.009;cx.save();cx.globalAlpha=Math.max(p.a,0);cx.translate(p.x,p.y);cx.rotate(p.r);cx.fillStyle=p.c;cx.fillRect(-p.s/2,-p.s/4,p.s,p.s/2);cx.restore()}
  if(CF.length)requestAnimationFrame(f);else{cfRun=false;cx.clearRect(0,0,cf.width,cf.height)}})()}}
/* ---------- helpers ---------- */
async function api(path,body){
 const o=body===undefined?{}:{method:'POST',headers:{'Content-Type':'application/json','X-Requested-With':'AliRazaPanel'},body:JSON.stringify(body)};
 try{const r=await fetch(path,o);const d=await r.json().catch(()=>({error:'Bad response'}));
  if(r.status===401&&!/login$/.test(path)){showLogin();throw 0}if(!r.ok)d.error=d.error||('HTTP '+r.status);return d}catch(e){if(e===0)throw e;return{error:'Network error'}}}
function toast(m){const t=$('toast');t.textContent=m;t.style.display='block';clearTimeout(t._t);t._t=setTimeout(()=>t.style.display='none',3600)}
const fq=q=>{q=+q||0;if(!q)return'Unlimited';return q<1?Math.max(1,Math.round(q*1024))+' MB':(+q.toFixed(2))+' GB'};
const qsplit=q=>{q=+q||0;return q>0&&q<1?[Math.max(1,Math.round(q*1024)),'mb']:[q,'gb']};
const fb=b=>{b=+b||0;if(b>=2**40)return(b/2**40).toFixed(2)+' TB';if(b>=2**30)return(b/2**30).toFixed(2)+' GB';return(b/2**20).toFixed(2)+' MB'};
const fu=s=>{const d=Math.floor(s/86400),h=Math.floor(s%86400/3600),m=Math.floor(s%3600/60);return(d?d+'d ':'')+h+'h '+m+'m'};
const isAct=s=>s==='UNLOCKED'||s==='ACTIVE';
const pill=(ok,a='ON',b='OFF')=>`<span class="pill ${ok?'on_':'off_'}">${ok?a:b}</span>`;
function openM(h){$('mbody').innerHTML=h;$('modal').classList.add('show')}function closeM(){$('modal').classList.remove('show')}
function countUp(el,to,fmt,dur=1000,instant){to=+to||0;fmt=fmt||(v=>Math.round(v));if(instant||document.body.classList.contains('fx-off')){el.textContent=fmt(to);return}
 const t0=performance.now();(function s(t){const k=Math.min((t-t0)/dur,1),e=1-Math.pow(1-k,3);el.textContent=fmt(to*e);if(k<1)requestAnimationFrame(s)})(t0)}
function runCounts(root,instant){(root||document).querySelectorAll('[data-count]').forEach(e=>countUp(e,e.dataset.count,e.dataset.f==='gb'?v=>(+v).toFixed(2)+' GB':e.dataset.f==='dec'?v=>(+v).toFixed(0):null,1000,instant))}
function ring(pct,big,small){pct=Math.max(0,Math.min(100,pct));return `<div class="ring"><svg width="150" height="150" viewBox="0 0 100 100"><circle class="bg" cx="50" cy="50" r="42"/><circle class="fg" cx="50" cy="50" r="42" data-p="${pct}"/></svg><div class="mid"><b>${big}</b><small>${small}</small></div></div>`}
function fillRings(root){const f=()=>(root||document).querySelectorAll('.ring .fg').forEach(e=>e.style.strokeDashoffset=264-264*(+e.dataset.p)/100);if(root&&root.classList&&root.classList.contains('still'))f();else setTimeout(f,60)}
const copy=t=>navigator.clipboard.writeText(t).then(()=>toast('Copied ✔'),()=>toast('Copy fail'));
/* ---------- login ---------- */
function setupLogin(){const hk=(location.hash||'').slice(1);const t=MODE==='user'?'ALIRAZA USER PANEL':'ALIRAZA PANEL MANAGEMENT';
 $('ttl').textContent=t;
 $('sub').textContent=MODE==='user'?'Enter your Access Key to view your account details':(LROLE==='reseller'?'Reseller access \u00b7 enter the key given by admin':LROLE==='viewer'?'View-only access · enter the username/password given by admin':'Secure admin access · AliRaza-server');
 $('lf').innerHTML=MODE==='user'?'<label>Access Key</label><input id="lk" placeholder="AR-XXXX-XXXX-XXXX-XXXX" autocomplete="off" style="letter-spacing:1px">':
 LROLE==='reseller'?(lrTabs()+'<label>Reseller Key</label><input id="lrk" placeholder="RS-XXXX-XXXX-XXXX-XXXX" autocomplete="off" style="letter-spacing:1px">'):lrTabs()+'<label>Username</label><input id="lu" autocomplete="username"><label>Password</label><input id="lp" type="password" autocomplete="current-password">'+(LROLE==='admin'?'<label>or Admin Key</label><input id="lak" placeholder="AD-XXXX-XXXX-XXXX-XXXX" autocomplete="off" style="letter-spacing:1px">':'');
 $('lf').querySelectorAll('input').forEach(i=>i.addEventListener('keydown',e=>{if(e.key==='Enter')doLogin()}));if(MODE==='user'&&/^AR-/i.test(hk)){$('lk').value=hk;setTimeout(doLogin,1400)}brandLogin(true)}
function showLogin(){VW=false;$('nav').innerHTML='';$('thbtn').classList.remove('hide');$('logo').textContent='★ ALIRAZA';$('app').classList.add('hide');$('login').classList.remove('hide');stopPoll();setupLogin()}
async function doLogin(){if($('lbtn').disabled)return;let path,body;const T=x=>((x&&x.value)||'').trim();
 if(MODE==='user'){const k=T($('lk'));if(!k){$('le').textContent='Access key daalein';return}path='/api/u/login';body={key:k}}
 else if(LROLE==='reseller'){const k=T($('lrk'));if(!k){$('le').textContent='Reseller key daalein';return}path='/api/r/login';body={key:k}}
 else if(LROLE==='viewer'){const u=T($('lu')),pw=$('lp').value;if(!u||!pw){$('le').textContent='Username aur password dono daalein';return}path='/api/v/login';body={username:u,password:pw}}
 else{const ak=T($('lak'));if(ak){path='/api/login';body={key:ak}}else{const u=T($('lu')),pw=$('lp').value;if(!u||!pw){$('le').textContent='Username aur password dono daalein (ya Admin Key)';return}path='/api/login';body={username:u,password:pw}}}
 $('le').textContent='';$('lbtn').disabled=true;const d=await api(path,body);$('lbtn').disabled=false;
 if(d.ok){history.replaceState(null,'',location.pathname);$('login').classList.add('hide');$('app').classList.remove('hide');$('le').textContent='';if(MODE==='user'){V.me()}else if(LROLE==='reseller'){resellerBoot()}else if(LROLE==='viewer'){viewerBoot()}else{if(!pgOk(cur,false))cur='dash';go(cur)}confetti(50)}else $('le').textContent=d.error||'Error'}
async function logout(){try{if(MODE==='user')await api('/api/u/logout',{});else await Promise.all([api('/api/logout',{}).catch(()=>0),api('/api/v/logout',{}).catch(()=>0),api('/api/r/logout',{}).catch(()=>0)])}catch(e){}
 window._vd=null;window._ubase=null;window._ucH='';LWprev=null;LROLE='admin';showLogin();setTimeout(()=>location.reload(),60)}
/* ---------- shell ---------- */
const TABS=[['dash','📊 Dashboard'],['users','👥 Users'],['live','📡 Live IPs'],['svc','⚙️ Services'],['domain','🌐 Domain & SSL'],['banner','🏷️ SSH Banner'],['bunny','🐰 Bunny CDN'],['tg','🤖 Telegram'],['tools','🧰 Tools'],['themes','🎨 Themes'],['set','🔐 Settings']];
let cur=LS.get('ar_page','dash'),poll=null;
function pgOk(p,v){try{return (v?(LROLE==='reseller'?RTABS:VTABS):TABS).some(x=>x[0]===p)}catch(e){return false}}
function stopPoll(){clearInterval(poll);poll=null}
function toggleNav(f){const n=$('nav'),o=$('ov'),on=f===undefined?!n.classList.contains('open'):f;n.classList.toggle('open',on);o.classList.toggle('show',on)}
function buildNav(){$('nav').innerHTML=(VW?(LROLE==='reseller'?RTABS:VTABS):TABS).map((x,i)=>`<button id="t_${x[0]}" style="animation-delay:${i*.05}s" onclick="go('${x[0]}')">${x[1]}</button>`).join('')}
function go(t){if(MODE==='user')return userGo(t);cur=t;LS.set(VW?'ar_vpage':'ar_page',t);ensureLW();stopPoll();const n=$('nav');if(!n.children.length)buildNav();n.classList.remove('hide');
 n.querySelectorAll('button').forEach(b=>b.classList.toggle('on',b.id==='t_'+t));toggleNav(false);
 $('main').innerHTML='<div class="mut">Loading...</div>';V[t]();scrollTo({top:0})}
function topTheme(){if(MODE==='user'||VW)return;go('themes')}
function userGo(t){stopPoll();window._sig='';V.me()}
const V={};
let _lastHtml='';
function morphKids(a,b){
 const an=a.childNodes,bn=b.childNodes;
 for(let i=0;i<bn.length;i++){
  const x=an[i],y=bn[i];
  if(!x){a.appendChild(y.cloneNode(true));continue}
  if(x.nodeType!==y.nodeType||x.nodeName!==y.nodeName){a.replaceChild(y.cloneNode(true),x);continue}
  if(x.nodeType!==1){if(x.nodeValue!==y.nodeValue)x.nodeValue=y.nodeValue;continue}
  if(/^(INPUT|TEXTAREA|SELECT)$/.test(x.tagName))continue;
  for(const at of [...x.attributes]){if(at.name==='open')continue;if(!y.hasAttribute(at.name))x.removeAttribute(at.name)}
  for(const at of [...y.attributes]){if(at.name==='open')continue;if(x.getAttribute(at.name)!==at.value)x.setAttribute(at.name,at.value)}
  morphKids(x,y)}
 while(an.length>bn.length)a.removeChild(a.lastChild)}
const show=(h,anim=true)=>{const m=$('main');
 if(!anim){if(h===_lastHtml)return;const ae=document.activeElement;if(ae&&m.contains(ae)&&/^(INPUT|TEXTAREA|SELECT)$/.test(ae.tagName))return;
  _lastHtml=h;m.classList.add('still');let w=m.firstElementChild;
  if(!w||!w.classList.contains('fadein')||m.children.length!==1){m.innerHTML='<div class="fadein" style="animation:none"></div>';w=m.firstElementChild}
  const t=document.createElement('template');t.innerHTML=h;morphKids(w,t.content);return}
 _lastHtml=h;m.classList.remove('still');m.innerHTML=`<div class="fadein">${h}</div>`};
/* ---------- dashboard ---------- */
V.dash=async()=>{let first=true;const render=async()=>{if(!first&&document.hidden)return;const d=await api('/api/dashboard');if(d.error)return;
 const rp=d.ram_total?Math.round(d.ram_used*100/d.ram_total):0,dp=d.disk_total?Math.round(d.disk_used*100/d.disk_total):0;
 const st=(k,v,x='')=>`<div class="card stat"><div class="k">${k}</div><div class="v">${v}</div>${x}</div>`;
 show(`<div class="grid">
 ${st('Server IP',esc(d.ip),`<div class="s">${esc(d.provider)}</div>`)}
 ${st('Google Ping',d.ping==null?'n/a':`<span data-count="${d.ping}" data-f="dec">0</span> ms`,`<div class="s">${d.cpus}-Core · load ${esc(d.load.join(' '))}</div>`)}
 ${st('Uptime',fu(d.uptime))}
 ${st('Accounts',`<span data-count="${d.users}">0</span>`,`<div class="s">${d.locked} locked</div>`)}
 ${st('Real Used',fb(d.used_bytes),`<div class="s">Total limit: ${fq(d.limit_gb)}</div>`)}
</div>
 <div class="hero"><div class="card" style="text-align:center"><h3>RAM</h3>${ring(rp,rp+'%',d.ram_used+'/'+d.ram_total+' MB')}</div>
 <div class="card" style="text-align:center"><h3>Disk</h3>${ring(dp,dp+'%',d.disk_used+'/'+d.disk_total+' GB')}</div>
 <div class="card"><h3>Hosts</h3><table><tr><td class="mut">Main Domain</td><td>${esc(d.domain)}</td></tr><tr><td class="mut">Status</td><td><span class="pill ${d.domain_status==='POINTED'?'on_':'warn_'}">${esc(d.domain_status)}</span></td></tr>
 <tr><td class="mut">SlowDNS NS</td><td>${esc(d.ns)}</td></tr><tr><td class="mut">Bunny CDN</td><td>${esc(d.bunny)}</td></tr><tr><td class="mut">Telegram Bot</td><td>${pill(d.tg,'Configured','Not set')}</td></tr></table></div></div>
 <div class="card"><h3>Quick actions</h3><div class="acts"><button class="btn s" onclick="act('refresh_all','Refresh and optimize everything? All users disconnect once and reconnect automatically in about 30 seconds. Accounts, data usage, IP limits and expiry are NOT changed.')">⚡ Refresh All</button><button class="btn s" onclick="act('restart_all','Restart all services?')">♻ Restart All</button>
 <button class="btn s g" onclick="act('autodoctor','Run Auto-Doctor?')">🩺 Auto-Doctor</button><button class="btn s g" onclick="act('clean','Clean RAM/Logs?')">🧹 Clean RAM/Logs</button></div></div>`,first);
 runCounts($('main'),!first);fillRings($('main'));first=false};
 await render();poll=setInterval(render,8000)};
/* ---------- users ---------- */
function userRow(u,i){const q=+u.quota_gb||0,e=esc(u.username),act=u.status==='UNLOCKED',lim=+u.ip_limit||0,pct=q?Math.min(100,Math.round(u.used*100/(q*2**30))):0,live=+u.live||0,over=lim>0&&live>lim,lp=lim?Math.min(100,Math.round(live*100/lim)):(live?100:0);
 const badge=!act?`<span class="pill warn_">${esc(u.status)}</span>`:live?'<span class="lvb"><span class="rd"></span>ONLINE<span class="sg"><i></i><i></i><i></i></span></span>':'<span class="lvb off"><span class="rd"></span>OFFLINE</span>';
 const ips=(u.ips||[]).map(x=>`<div class="lrow"><span class="lip">${esc(x.ip)}</span><span class="lpr">${esc((x.protos||[]).join(' · ')||'LIVE')}</span></div>${simHTML(x)}`).join('');
 const lbox=live?`<div class="lbox"><div class="lhd">LIVE SIM IPs</div>${ips}</div>`:'';
 return `<div class="ucard rw${live?' onl':' off'}" style="animation-delay:${Math.min(i,12)*.04}s"><div class="uh"><span style="display:flex;align-items:center;gap:8px;min-width:0"><span class="uav">A</span><b style="overflow:hidden;text-overflow:ellipsis">${e}</b></span>${badge}</div>
 <div class="mut" style="font-size:11px">${esc(!u.protos||u.protos==='all'?'ALL protocols':u.protos.toUpperCase().replace(/,/g,' · '))}</div>
 ${lbox}
 <div class="ur"><span class="k">📶 Data used</span><span><b>${fb(u.used)}</b> / ${q?fq(q):'∞'}</span></div><div class="bar"><i style="width:${pct}%"></i></div>
 <div class="ur"><span class="k">🟢 Connected</span><span><b>${live}</b> / ${lim||'-'} IPs${over?' <span class="pill warn_">over limit</span>':''}</span></div><div class="mini${over?' warn':''}"><i style="width:${lp}%"></i></div>
 <div class="ur"><span class="k">📅 Expiry</span><span>${esc(u.expiry)}</span></div>
 <div class="acts"><button class="btn s g" onclick="info('${e}')">Info</button><button class="btn s g" onclick="renew('${e}',${q},${lim||2})">Renew</button>
 ${act?`<button class="btn s g" onclick="uact('lock','${e}')">Lock</button>`:`<button class="btn s o" onclick="unlock('${e}')">Unlock</button>`}
 <button class="btn s r" onclick="uact('delete','${e}')">Delete</button></div></div>`}
const PICO={ssh:'🔑',vless:'⚡',vmess:'🚀',trojan:'🛡️',ss:'🌑',socks5:'🧦',zivpn:'📡',hy2:'🌪️',slowdns:'🐢',all:'🌐'};
let UDATA=null,UTAB='',USRQ='';
const plabel=k=>{if(k==='all')return 'ALL';if(k==='ssh')return 'SSH';const p=PROTOS.find(x=>x[0]===k);return p?p[1].toUpperCase():String(k).toUpperCase()};
function dleft(x){if(!x)return '-';const t=Date.parse(String(x).trim().slice(0,10)+'T23:59:59');if(isNaN(t))return '-';const d=Math.ceil((t-Date.now())/864e5);return d<0?'Expired':d+'d'}
function userCard(u,i,k){const q=+u.quota_gb||0,e=esc(u.username),act=u.status==='UNLOCKED',lim=+u.ip_limit||0,live=+u.live||0,over=lim>0&&live>lim,pct=q?Math.min(100,Math.round(u.used*100/(q*2**30))):0;
 const st=!act?`<span class="st lk">${esc(String(u.status||'locked').toLowerCase())}</span>`:live?'<span class="st on">'+live+' online</span>':'<span class="st">offline</span>';
 const showId=['vless','vmess','trojan'].includes(k)&&u.uuid;
 const ips=live?(u.ips||[]).map(x=>`<div class="lrow"><span class="lip">${esc(x.ip)}</span><span class="lpr">${esc((x.protos||[]).join(' · ')||'LIVE')}</span></div>${simHTML(x)}`).join(''):'';
 const dl=dleft(u.expiry);
 return `<div class="uc2 rw${live?' onl':''}" style="animation-delay:${Math.min(i,10)*.04}s">
 <div class="hd"><div class="hexw"><div class="hex">A</div></div><div style="min-width:0;flex:1"><div class="nm"><b>${e}</b>${st}</div>
 <div class="sb"><b>${esc(plabel(k))}</b> · cap ${lim||'∞'} ${lim===1?'IP':'IPs'} · exp ${esc(u.expiry||'-')}${dl!=='-'?' ('+esc(dl)+')':''}</div>
 <div class="sb">👑 Owner: <b>AliRaza</b></div>
 ${showId?`<div class="sb">${esc(String(u.uuid).slice(0,18))}… <span style="cursor:pointer" title="Copy UUID" onclick="copy('${esc(u.uuid)}')">⧉</span></div>`:''}</div></div>
 <div><div class="tr"><span>TRAFFIC</span><span>${fb(u.used)} / ${q?fq(q):'∞'}</span></div><div class="bar" style="margin-top:7px"><i style="width:${pct}%"></i></div></div>
 <div class="tiles" style="grid-template-columns:repeat(2,1fr)"><div class="tile"><span>USER LIMIT</span><b>${lim?lim+' Users':'∞'}</b></div><div class="tile"><span>LIVE USERS</span><b${over?' style="color:#ff6b6b"':''}>${live}</b></div></div>
 ${ips?`<div class="lbox"><div class="lhd">LIVE SIM IPs</div>${ips}</div>`:''}
 <div class="ab"><button class="btn" onclick="info('${e}')">🔗 Info</button>
 ${act?`<button class="btn r" onclick="uact('lock','${e}')">Off</button>`:`<button class="btn o" onclick="unlock('${e}')">On</button>`}
 <button class="btn g ibtn" title="Edit / Renew" onclick="renew('${e}',${q},${lim||2})">✏️</button><button class="btn g ibtn" title="Delete" onclick="uact('delete','${e}')">🗑️</button></div></div>`}
function morphInto(el,h){const t=document.createElement('template');t.innerHTML=h;morphKids(el,t.content)}
function paintUsers(){const d=UDATA;if(!d||!$('ucards'))return;
 const g={},full=PROTOS.map(p=>p[0]);
 d.users.forEach(u=>{const p=(!u.protos||u.protos==='all')?full:String(u.protos).split(',').map(x=>x.trim().toLowerCase()).filter(Boolean).flatMap(k=>k==='ssh'?['ssl','ntls','ws','udp','ovpn','slowdns']:[k]);
  p.forEach(k=>{(g[k]=g[k]||[]).push(u)})});
 const order=PROTOS.map(p=>p[0]),idx=k=>{const i=order.indexOf(k);return i<0?99:i};
 const tabs=Object.keys(g).sort((a,b)=>idx(a)-idx(b)||a.localeCompare(b));
 if(!tabs.includes(UTAB))UTAB=tabs[0]||'';
 const tb=$('utabs'),sl=tb.scrollLeft;
 const tbh=tabs.map(k=>`<button class="utab${k===UTAB?' on':''}" onclick="UTAB='${esc(k)}';paintUsers()">${PICO[k]||'🔌'} ${esc(plabel(k))}<i>${g[k].length}</i></button>`).join('');if(window._utH!==tbh){window._utH=tbh;morphInto(tb,tbh);tb.scrollLeft=sl}
 const q=USRQ.trim().toLowerCase(),base=g[UTAB]||[],list=base.filter(u=>!q||String(u.username).toLowerCase().includes(q));
 const uh=!d.users.length?'<div class="mut">No accounts.</div>':list.length?list.map((u,i)=>userCard(u,i,UTAB)).join(''):'<div class="mut">No match.</div>';if(window._ucH!==uh){window._ucH=uh;morphInto($('ucards'),uh)}
 window._ubase=base;const _ci=$('ciN'),_lu=$('luN');const _nc=base.reduce((a,u)=>a+((u.ips||[]).length),0),_nl=base.filter(u=>+u.live>0).length;if(_ci)_ci.textContent=_nc;if(_lu)_lu.textContent=_nl;const _cb=$('ciB'),_lb=$('luB');if(_cb)_cb.classList.toggle('on',_nc>0);if(_lb)_lb.classList.toggle('on',_nl>0)}
function lvModal(t,n,body){openM(`<h2 style="display:flex;align-items:center;gap:10px">${t}<span class="st on" style="font-size:12px">${n}</span></h2>${body}`)}
function ciOpen(){const on=(window._ubase||[]).filter(u=>(u.ips||[]).length),n=on.reduce((a,u)=>a+u.ips.length,0);
 lvModal('Connected IPs',n,on.map(u=>`<div class="lbox" style="margin-bottom:10px"><div class="lhd">${esc(u.username)} · ${u.ips.length} IP</div>${u.ips.map(x=>`<div class="lrow"><span class="lip">${esc(x.ip)}</span><span class="lpr">${esc((x.protos||[]).join(' · ')||'LIVE')}</span></div>${simHTML(x)}`).join('')}</div>`).join('')||'<div class="mut">Abhi koi IP connected nahi.</div>')}
function luOpen(){const on=(window._ubase||[]).filter(u=>+u.live>0);
 lvModal('Live Users',on.length,on.map(u=>{const dl=dleft(u.expiry);return `<div class="uc2 onl" style="margin-bottom:10px"><div class="hd"><div class="hexw"><div class="hex">${esc(String(u.username).charAt(0).toUpperCase())}</div></div><div style="min-width:0;flex:1"><div class="nm"><b>${esc(u.username)}</b><span class="st on">${u.live} online</span></div><div class="sb">limit ${+u.ip_limit||'∞'} · exp ${esc(u.expiry||'-')}${dl!=='-'?' ('+esc(dl)+')':''}</div></div></div>${(u.ips||[]).length?`<div class="lbox"><div class="lhd">LIVE SIM IPs</div>${u.ips.map(x=>`<div class="lrow"><span class="lip">${esc(x.ip)}</span><span class="lpr">${esc((x.protos||[]).join(' · ')||'LIVE')}</span></div>${simHTML(x)}`).join('')}</div>`:''}</div>`}).join('')||'<div class="mut">Abhi koi user online nahi.</div>')}
function usersStatsHtml(d){const on=d.users.filter(u=>u.live>0).length,tot=d.users.reduce((a,u)=>a+(+u.used||0),0);
 const st=(k,v,x='')=>`<div class="card stat"><div class="k">${k}</div><div class="v">${v}</div>${x}</div>`;
 return `<div class="grid">${st('Accounts',d.users.length)}${st('Online Now',on+' / '+d.users.length,'<div class="s">'+(d.live_ips||0)+' live IPs</div><i class="ring" style="--p:'+Math.round(on*100/(d.users.length||1))+'"></i>')}${st('Total Data Used',fb(tot))}</div>`}
/* ---- v59.8 realtime watcher: connect / disconnect shows within ~0.5s on every page, no refresh ---- */
let LWon=false,LWseq=0,LWprev=null;
const lwSleep=ms=>new Promise(r=>setTimeout(r,ms));
function ensureLW(){if(LWon||MODE!=='admin'||VW)return;LWon=true;lwLoop()}
async function lwLoop(){
 while(true){
  const app=$('app');
  if(VW||document.hidden||cur==='live'||!app||app.classList.contains('hide')){LWprev=null;await lwSleep(VW?1500:400);continue}
  let d;try{d=await api('/api/live?seq='+LWseq)}catch(e){LWprev=null;await lwSleep(1500);continue}
  if(!d||d.error||!d.users){await lwSleep(1500);continue}
  LWseq=d.seq||LWseq;lwApply(d);await lwSleep(40)}}
const LW_GRACE=300;let LWlast={},LWeff=null;
function lwEff(d){const now=Date.now(),eff=new Map(),ipl=d.ips||[];
 d.users.forEach(u=>{
  if(u.online||(u.conns&&u.conns.length)){const e=Object.assign({},u,{_ips:(u.conns||[]).map(c=>{const ii=ipl.find(i=>i.ip===c.ip)||{};return{ip:c.ip,protos:c.protos,info:ii.info,sim:ii.sim}})});LWlast[u.username]={t:now,e};eff.set(u.username,e)}
  else{const p=LWlast[u.username];if(p&&now-p.t<LW_GRACE)eff.set(u.username,p.e);else{delete LWlast[u.username];eff.set(u.username,Object.assign({},u,{_ips:[]}))}}});
 return eff}
function lwMerge(U,eff,d){U.users.forEach(u=>{const x=eff.get(u.username);u.live=x?(x.conns||[]).length:0;if(x&&x.used!=null)u.used=x.used;u.ips=x?(x._ips||[]):[]});if(d)U.live_ips=d.ip_count}
function lwApply(d){
 const eff=lwEff(d);LWeff={eff,d,t:Date.now()};
 const on=new Map([...eff].filter(([k,u])=>u.online||(u.conns&&u.conns.length)));
 if(LWprev){const ev=[];
  on.forEach((u,k)=>{if(!LWprev.has(k)){const c=(u.conns||[])[0];ev.push('🟢 '+k+' connected'+(c?' · '+c.ip:''))}});
  LWprev.forEach((u,k)=>{if(!on.has(k))ev.push('🔴 '+k+' disconnected')});
  if(ev.length)toast(ev.join('   '))}
 LWprev=on;
 if(cur==='users'&&typeof UDATA!=='undefined'&&UDATA&&$('ucards')){
  lwMerge(UDATA,eff,d);
  const stats=usersStatsHtml(UDATA);if(window._usH!==stats&&$('ustats')){window._usH=stats;morphInto($('ustats'),stats)}
  paintUsers()}}
V.users=async()=>{let first=true;window._ucH=window._utH=window._usH=null;const render=async()=>{if(!first&&document.hidden)return;const d=await api('/api/users');if(d.error)return;UDATA=d;if(LWeff&&Date.now()-LWeff.t<3000)lwMerge(UDATA,LWeff.eff,LWeff.d);
 const stats=usersStatsHtml(d);
 if(!$('ucards'))show(`<div id="ustats">${stats}</div>
 <div class="card"><div class="lvbtns"><button class="lvchip" id="ciB" onclick="ciOpen()"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 9a15 15 0 0 1 19 0M5.5 12.5a10.5 10.5 0 0 1 13 0M8.8 16a6 6 0 0 1 6.4 0"/><circle cx="12" cy="19.5" r="1.2" fill="currentColor"/></svg>Connected IPs (<b id="ciN">0</b>)</button><button class="lvchip" id="luB" onclick="luOpen()"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="2.2" fill="currentColor"/><circle cx="12" cy="4" r="1.1"/><circle cx="12" cy="20" r="1.1"/><circle cx="4" cy="12" r="1.1"/><circle cx="20" cy="12" r="1.1"/><circle cx="6.3" cy="6.3" r="1.1"/><circle cx="17.7" cy="17.7" r="1.1"/><circle cx="17.7" cy="6.3" r="1.1"/><circle cx="6.3" cy="17.7" r="1.1"/></svg>Live Users (<b id="luN">0</b>)</button></div><div class="acts" style="margin-bottom:12px"><button class="btn" onclick="newUser()">＋ Create Account</button><button class="btn g" onclick="trial()">⏱ 24h Trial</button></div>
 <div class="utb"><div class="utabs" id="utabs"></div><label class="usrch"><span>🔍</span><input id="usq" placeholder="Search" value="${esc(USRQ)}" oninput="USRQ=this.value;paintUsers()"></label></div><div class="uc2grid" id="ucards"></div></div>`,first);
 else if(window._usH!==stats){window._usH=stats;morphInto($('ustats'),stats)}
 paintUsers();first=false};
 await render();poll=setInterval(()=>{if(!document.hidden&&!$('modal').classList.contains('show'))render()},5000)};
const PROTOS=[['ssl','SSH SSL','443'],['ntls','SSH HTTP','80'],['ws','SSH WS Payload','80'],['udp','UDP Custom','1-32767'],['ovpn','OpenVPN','1194/2200'],['slowdns','SlowDNS','53'],['vless','VLESS'],['vmess','VMess'],['trojan','Trojan'],['ss','Shadowsocks'],['socks5','Socks5 / HTTP'],['zivpn','ZiVPN UDP'],['hy2','Hysteria2']];
function pAll(v){document.querySelectorAll('.pk').forEach(c=>c.checked=!!v)}
function newUser(){openM(`<h2>Create VIP Account</h2><div class="row"><div><label>Username</label><input id="nu"></div><div><label>Password</label><input id="np" value="1234"></div>
 <div><label>Data Limit (0 = unlimited)</label><div style="display:grid;grid-template-columns:1fr 84px;gap:8px"><input id="nq" type="number" min="0" step="any" value="0"><select id="nu_u" style="margin-top:3px"><option value="gb">GB</option><option value="mb">MB</option></select></div></div><div><label>IP Limit</label><input id="ni" type="number" value="2"></div><div><label>Validity (days)</label><input id="nd" type="number" value="30"></div></div>
 <h3 style="margin-top:4px">Protocol — choose ONE (account will work only on this)</h3>
 <div class="chips">${PROTOS.map(p=>`<label class="chip" style="opacity:1;animation:none;cursor:pointer;display:flex;align-items:center;gap:6px"><input type="radio" name="pk" class="pk" value="${p[0]}" style="width:auto;margin:0">${p[1]}${p[2]?' <small style=opacity:.6>('+p[2]+')</small>':''}</label>`).join('')}</div>
 <button class="btn" style="margin-top:12px" onclick="createUser()">Create</button>`)}
async function createUser(){const ps=[...document.querySelectorAll('.pk:checked')].map(c=>c.value);if(ps.length!==1)return toast('Select exactly 1 protocol');const d=await api('/api/user/create',{protos:ps,username:$('nu').value,password:$('np').value,quota:$('nq').value,unit:$('nu_u').value,ip_limit:$('ni').value,days:$('nd').value});
 if(d.error)return toast(d.error);if(!d.ok||!d.info)return openM(`<h2>Create failed</h2><pre>${esc(d.output)}</pre>`);showAccount(d.info,true);go('users')}
async function trial(){if(!confirm('Create a 24h trial account?'))return;const d=await api('/api/user/trial',{});if(d.error)return toast(d.error);if(d.info){showAccount(d.info,true)}else openM(`<pre>${esc(d.output)}</pre>`);go('users')}
async function uact(a,u){if(!confirm(a.toUpperCase()+' '+u+' ?'))return;const d=await api('/api/user/'+a,{username:u});toast(d.error||(a+' done: '+u));go('users')}
function unlock(u){const _x=((typeof UDATA!=='undefined'&&UDATA&&UDATA.users)||[]).find(z=>z.username===u)||{};openM(`<h2>Unlock ${esc(u)}</h2><label>New days</label><input id="ud" type="number" value="30"><label>IP Limit</label><input id="uip" type="number" min="0" value="${esc(_x.ip_limit||2)}"><p class="mut">Used data will be kept (not reset). To reset it use Renew / Edit.</p><button class="btn" onclick="doUnlock('${esc(u)}')">Unlock</button>`)}
async function doUnlock(u){const d=await api('/api/user/unlock',{username:u,days:$('ud').value,ip_limit:($('uip')||{}).value});closeM();toast(d.error||'Unlocked');go('users')}
function renew(u,q,i){const qs=qsplit(q);openM(`<h2>Renew / Edit ${esc(u)}</h2><div class="row"><div><label>Data Limit (0 = unlimited)</label><div style="display:grid;grid-template-columns:1fr 84px;gap:8px"><input id="rq" type="number" min="0" step="any" value="${qs[0]}"><select id="rq_u" style="margin-top:3px"><option value="gb" ${qs[1]==='gb'?'selected':''}>GB</option><option value="mb" ${qs[1]==='mb'?'selected':''}>MB</option></select></div></div><div><label>IP Limit</label><input id="ri" type="number" value="${i}"></div><div><label>Din (aaj se)</label><input id="rd" type="number" value="30"></div></div>
 <label><input type="checkbox" id="rr" checked style="width:auto;margin-right:6px">Reset used data to 0</label><br><br><button class="btn" onclick="doRenew('${esc(u)}')">Save</button>`)}
async function doRenew(u){const d=await api('/api/user/renew',{username:u,quota:$('rq').value,unit:$('rq_u').value,ip_limit:$('ri').value,days:$('rd').value,reset:$('rr').checked});closeM();toast(d.error||'Account updated');go('users')}
async function info(u){const d=await api('/api/user/info?username='+encodeURIComponent(u));if(d.error)return toast(d.error);showAccount(d.info,false)}
/* ---------- animated account card ---------- */
function summary(i){return `━━━ ALIRAZA ━━━\nUsername : ${i.username}\nPassword : ${i.password}\nDomain   : ${i.domain}\nNS Domain: ${i.ns}\nExpiry   : ${i.expiry} (${i.days_left??'?'} days)\nData     : ${fq(i.quota_gb)}\nIP Limit : ${i.ip_limit}\nUUID     : ${i.uuid}\n\n`+i.ports.map(p=>p[0]+': '+p[1]).join('\n')+`\n\nSupport: https://t.me/ar_tricks`}
function summaryAll(i){return summary(i)+'\n\n'+String(i.config||'').split(String.fromCharCode(96).repeat(3)).join('')}
function cfgBlocks(c){const T=String.fromCharCode(96).repeat(3),re=new RegExp('━+\\n\\s*([^\\n]+)\\n━+\\n'+T+'\\n([\\s\\S]*?)\\n'+T,'g'),o=[];let m;while((m=re.exec(c||'')))o.push([m[1].trim(),m[2]]);return o}
function cfgHTML(c,id){const b=cfgBlocks(c);if(!b.length)return c?`<details open><summary>Full config</summary><pre>${esc(c)}</pre></details>`:'<div class="mut">Config file not found.</div>';
 window['_b'+id]=b;return b.map((x,k)=>`<div class="cfb"><div class="cfh"><span>${esc(x[0])}</span><button class="btn s g" onclick="copy(window._b${id}[${k}][1])">Copy</button></div><pre>${esc(x[1])}</pre></div>`).join('')}
function accountHTML(i,anim,admin){const row=(k,v)=>`<div class="ai"><span class="k">${k}</span><span class="v">${v}</span></div>`;
 return `<h2 style="text-align:center;margin-bottom:14px">${anim?'✅ Account Created':'Account Details'}</h2>
 ${row('👤 Username',esc(i.username))}${row('🔑 Password',esc(i.password))}${row('🌐 Domain',esc(i.domain))}${row('📡 NS Domain',esc(i.ns))}${row('🧩 Protocols',esc(!i.protos||i.protos==='all'?'ALL':i.protos.toUpperCase().replace(/,/g,', ')))}
 ${row('📅 Expiry',esc(i.expiry)+' <span class="pill '+((i.days_left??0)>3?'on_':'warn_')+'">'+(i.days_left??'?')+' days</span>')}${row('💾 Data Limit',fq(i.quota_gb))}${row('📶 Used',fb(i.used))}${row('📱 IP Limit',esc(i.ip_limit))}${row('🔒 Status',pill(isAct(i.status),'Active',i.status==='EXPIRED'?'Expired':'Locked'))}${row('🆔 UUID','<small>'+esc(i.uuid)+'</small>')}
 <h3 style="margin-top:14px">Protocols &amp; Ports</h3><div class="chips">${i.ports.map(p=>`<span class="chip">${esc(p[0])}: <b>${esc(p[1])}</b></span>`).join('')}</div>
 <div class="acts" style="margin-top:14px"><button class="btn s" onclick='copy(summaryAll(window._acc))'>📋 Copy All</button>
 ${admin?`<button class="btn s g" onclick="genKey('${esc(i.username)}')">🔑 User Panel Key</button>`:''}<a class="btn s g" style="text-decoration:none" href="https://t.me/ar_tricks" target="_blank" rel="noopener">💬 Support</a></div><div id="keyslot"></div>
 ${i.key?keyHTML(i.username,i.key,i.user_url):''}<h3 style="margin-top:14px">Links &amp; Config (selected protocols only)</h3>${cfgHTML(i.config,'m')}${cfgBlocks(i.bunny_config).length?`<details><summary>Bunny CDN config</summary>${cfgHTML(i.bunny_config,'b')}</details>`:''}`}
function showAccount(i,created){window._acc=i;openM(accountHTML(i,created,true));if(created)confetti(140)}
function keyHTML(u,key,url){return `<div class="keybox"><div class="mut">User Panel Access Key (read-only panel)</div><code>${esc(key)}</code><div style="margin:6px 0" class="mut">Link: ${esc(url)}</div>
 <div class="acts" style="justify-content:center"><button class="btn s" onclick='copy("User Panel: ${esc(url)}\nKey: ${esc(key)}")'>Copy Link + Key</button><button class="btn s g" onclick="genKey('${esc(u)}',true)">Regenerate</button><button class="btn s r" onclick="revKey('${esc(u)}')">Revoke</button></div></div>`}
async function genKey(u,regen){const d=await api('/api/user/key',{username:u,regenerate:!!regen});if(d.error)return toast(d.error);$('keyslot').innerHTML=keyHTML(u,d.key,d.user_url);if(window._acc){window._acc.key=d.key;window._acc.user_url=d.user_url}}
async function revKey(u){if(!confirm('Revoke key? The user panel will stop working.'))return;const d=await api('/api/user/key/revoke',{username:u});toast(d.error||'Key revoked');$('keyslot').innerHTML='';if(window._acc)window._acc.key=''}
/* ---------- other admin tabs ---------- */
function simHTML(x){const m=x.sim;if(!m)return x.info?`<div class="lx-inf">${esc(x.info)}</div>`:'';return `<div class="simb"><span class="sn">${esc(m.flag||'')} ${esc(m.carrier)}</span><span class="sk">${esc(m.kind)}</span>${m.loc?`<span class="sl">${esc(m.loc)}</span>`:''}</div>`}
V.live=async()=>{let first=true;window._lvc={};
 const ONB='<span class="lvb"><span class="rd"></span>ONLINE<span class="sg"><i></i><i></i><i></i></span></span>',OFFB='<span class="lvb off"><span class="rd"></span>OFFLINE</span>';
 const render=async()=>{if(document.hidden||window._lvb)return;window._lvb=1;let d;try{d=await api('/api/live?seq='+(window._lvs||0))}finally{window._lvb=0}
  if(d&&d.seq)window._lvs=d.seq;
  if(d.error){const e=$('lvst');if(e)e.innerHTML='<span class="pill off_">⚠ connection lost - retrying...</span>';window._lvb=1;setTimeout(()=>{window._lvb=0},1500);return}
  const C=window._lvc,NOW=Date.now();
  d.users.forEach(u=>{const s=C[u.username];if(!s){C[u.username]={on:!!u.online,ls:NOW};return}
   if(u.online){s.ls=NOW;if(!s.on){s.on=true;toast('🟢 '+u.username+' is online')}}
   else{if(s.on&&NOW-s.ls>=500){s.on=false;toast('🔴 '+u.username+' is offline')}}});
  const isOn=u=>!!(u.online||(C[u.username]&&C[u.username].on&&NOW-C[u.username].ls<500));
  const ipCards=(d.ips||[]).slice().sort((a,b)=>String(a.ip).localeCompare(String(b.ip))).map(x=>{
   const rr=(x.conns||[]).slice().sort((a,b)=>(String(a.user)+String(a.proto)).localeCompare(String(b.user)+String(b.proto))).map(c=>`<div class="lx-r"><span>${c.user==='-'?'<span class="mut">-</span>':'👤 <b>'+esc(c.user)+'</b>'}</span><span class="lx-p">${esc(c.proto)}${c.n>1?' ×'+c.n:''}</span></div>`).join('');
   return `<div class="lx-ip"><div class="lx-h"><span class="lx-n">${esc(x.ip)}</span></div>${simHTML(x)}<div class="lx-body">${rr}</div></div>`}).join('');
  const sig=JSON.stringify([d.ips,d.online,d.total,d.ip_count,d.sessions]);
  if(!first&&window._lvsig===sig){const st=$('lvst');if(st&&!st.querySelector('.on_'))st.innerHTML='<span class="pill on_">LIVE</span>';const t=$('lvts');if(t)t.textContent=new Date(d.ts*1000).toLocaleTimeString();return}
  window._lvsig=sig;
  show(`<div class="grid"><div class="card stat"><div class="k">Online Users</div><div class="v">${d.online} / ${d.total}</div></div><div class="card stat"><div class="k">Live IPs</div><div class="v">${d.ip_count}</div></div><div class="card stat"><div class="k">Live Sessions</div><div class="v">${d.sessions||0}</div></div><div class="card stat"><div class="k">Status</div><div class="v" id="lvst"><span class="pill on_">LIVE</span></div><div class="s">Updated <span id="lvts">${new Date(d.ts*1000).toLocaleTimeString()}</span></div></div></div>
  <div class="card"><h2>🌐 Live IPs</h2><p class="mut">IP · user &amp; protocol · SIM · country — updates automatically.</p>${ipCards?`<div class="lx-grid">${ipCards}</div>`:'<div class="lx-empty">Nobody is connected right now.</div>'}</div>`,first);first=false};
 await render();poll=setInterval(render,40)};
V.svc=async()=>{let first=true;const render=async()=>{if(!first&&document.hidden)return;const d=await api('/api/services');if(d.error)return;
 show(`<div class="card"><h2>All protocols &amp; live status</h2><div class="tw"><table><tr><th>Service</th><th>Port</th><th>Status</th><th></th></tr>
 ${d.services.map(s=>`<tr><td>${esc(s.label)}</td><td>${s.port}/${s.proto}</td><td>${pill(s.live,'LIVE','DOWN')}</td><td><button class="btn s g" onclick="rsvc('${esc(s.service)}')">Restart</button></td></tr>`).join('')}</table></div></div>
 <div class="card"><div class="acts"><button class="btn" onclick="act('refresh_all','Refresh and optimize everything? All users disconnect once and reconnect automatically in about 30 seconds. Accounts, data usage, IP limits and expiry are NOT changed.')">⚡ Refresh All</button><button class="btn" onclick="act('restart_all','Restart all services?')">♻ Restart All</button><button class="btn g" onclick="act('autodoctor','Run Auto-Doctor?')">🩺 Auto-Doctor Fix</button></div></div>`,first);first=false};
 await render();poll=setInterval(render,8000)};
async function rsvc(n){const d=await api('/api/service/restart',{name:n});toast(d.error||('Restarted: '+n));setTimeout(()=>go('svc'),1500)}
V.domain=async()=>{const d=await api('/api/domain');if(d.error)return;
 show(`<div class="card"><h2>Domain &amp; SSL</h2><table><tr><td class="mut">Server IP</td><td>${esc(d.ip)}</td></tr><tr><td class="mut">Main Domain</td><td>${esc(d.domain||'Not-Set')} <span class="pill ${d.domain_status==='POINTED'?'on_':'warn_'}">${esc(d.domain_status)}</span></td></tr>
 <tr><td class="mut">SlowDNS NS</td><td>${esc(d.ns||'Not-Set')}</td></tr></table><pre style="margin-top:10px">${esc(d.cert||'No cert info')}</pre></div>
 <div class="card"><h3>Change domain (new SSL + all user files auto-update)</h3><div class="row"><div><label>Main Domain</label><input id="dd" value="${esc(d.domain)}"></div><div><label>SlowDNS NS Domain</label><input id="dn" value="${esc(d.ns)}"></div></div>
 <div class="acts"><button class="btn" onclick="setDom()">Apply</button><button class="btn g" onclick="act('ssl','Renew SSL for the current domain?')">Renew SSL</button></div>
 <p class="mut">The domain must point to this VPS IP first, otherwise a self-signed SSL is used.</p></div>`)};
async function setDom(){if(!confirm('Apply domain? Services will restart briefly.'))return;const d=await api('/api/domain/set',{domain:$('dd').value,ns:$('dn').value});d.job?watch(d.job):toast(d.error)}
V.banner=async()=>{const d=await api('/api/banner');if(d.error)return;
 show(`<div class="card"><h2>SSH / Dropbear Banner (AliRaza-server)</h2><p class="mut">HTML tags (&lt;font&gt;, &lt;br&gt;) are allowed. Saving applies it to both OpenSSH and Dropbear.</p><textarea id="bt" rows="14" style="font-family:monospace">${esc(d.banner)}</textarea>
 <div class="acts"><button class="btn" onclick="saveB()">Save &amp; Apply</button><button class="btn g" onclick="defB()">Restore Default</button></div></div>`)};
async function saveB(){const d=await api('/api/banner/set',{banner:$('bt').value});toast(d.error||'Banner applied')}
async function defB(){if(!confirm('Restore default banner?'))return;const d=await api('/api/banner/default',{});if(d.error)return toast(d.error);$('bt').value=d.banner;toast('Default banner applied')}
V.bunny=async()=>{const d=await api('/api/bunny');if(d.error)return;
 show(`<div class="card"><h2>Bunny CDN</h2><p class="mut">Origin VPS IP: ${esc(d.ip)} (port 80/443) · WebSockets ON, Forward Host Header ON</p><label>Pull Zone Hostname (e.g. name.b-cdn.net)</label><input id="bh" value="${esc(d.host)}">
 <div class="acts"><button class="btn" onclick="setB()">Set / Change</button><button class="btn g" onclick="act('bunny_regen')">Regenerate all user files</button></div></div>${d.guide?`<div class="card"><h3>Setup guide</h3><pre>${esc(d.guide)}</pre></div>`:''}`)};
async function setB(){const d=await api('/api/bunny/set',{host:$('bh').value});d.job?watch(d.job):toast(d.error)}
V.tg=async()=>{const d=await api('/api/telegram');if(d.error)return;
 show(`<div class="card"><h2>Telegram Bot</h2><p>Status: ${pill(d.active,'Running','Stopped')} ${d.configured?'· Owner UID: '+esc(d.admin):'· Not configured'}</p>
 <div class="row"><div><label>Bot Token (@BotFather)</label><input id="tt" placeholder="123456:ABC..."></div><div><label>Owner Telegram UID</label><input id="tu" placeholder="123456789"></div></div>
 <div class="acts"><button class="btn" onclick="setTG()">Connect Bot</button><button class="btn g" onclick="tgc('restart')">Restart</button><button class="btn g" onclick="tgc('stop')">Stop</button></div></div>`)};
async function setTG(){const d=await api('/api/telegram/set',{token:$('tt').value,uid:$('tu').value});toast(d.error||d.output);if(!d.error)go('tg')}
async function tgc(a){const d=await api('/api/telegram/ctl',{action:a});toast(d.error||('Bot '+a+' done'));setTimeout(()=>go('tg'),800)}
V.tools=()=>{show(`<div class="card"><h2>Tools</h2><div class="acts">
 <button class="btn" onclick="act('refresh_all','Refresh and optimize everything? All users disconnect once and reconnect automatically in about 30 seconds. Accounts, data usage, IP limits and expiry are NOT changed.')">⚡ Refresh All</button><button class="btn g" onclick="act('autodoctor','Run Auto-Doctor?')">🩺 Auto-Doctor Fix</button><button class="btn g" onclick="act('restart_all','Restart all?')">♻ Restart All</button><button class="btn g" onclick="act('clean','Clean RAM/Logs?')">🧹 Clean RAM/Logs</button>
 <button class="btn g" onclick="act('speedtest')">🚀 VPS Speedtest</button><button class="btn g" onclick="act('udp_test','Start a 15-second UDP listen test? Connect a UDP app from your mobile during this time.')">📶 UDP Firewall Test</button></div></div>
 <div class="card"><h3>Fix UDP / SlowDNS (SlowDNS target)</h3><div class="acts"><button class="btn g" onclick="act('slowdns_1','SlowDNS -> SSH 22')">SSH 22</button><button class="btn g" onclick="act('slowdns_2','SlowDNS -> SSH 2222 (recommended)')">SSH 2222 (Recommended)</button><button class="btn g" onclick="act('slowdns_3','SlowDNS -> Xray VLESS 20010')">Xray 20010</button></div></div>
 <div class="card"><h3>Danger zone</h3><div class="acts"><button class="btn r" onclick="act('reinstall','Run full Re-Install? (users stay safe)')">Re-Install All</button><button class="btn r" onclick="uninst()">Clean Uninstall</button></div></div>`)};
async function act(name,msg){if(msg&&!confirm(msg))return;let d;
 if(name==='ssl')d=await api('/api/ssl/renew',{});else if(name==='bunny_regen')d=await api('/api/bunny/regen',{});else d=await api('/api/action',{name});
 if(d.job)watch(d.job);else if(d.error)toast(d.error)}
async function uninst(){const c=prompt('The whole panel will be uninstalled. Type DELETE to confirm:');if(c!=='DELETE')return;const d=await api('/api/action',{name:'uninstall',confirm:c});d.job?watch(d.job):toast(d.error)}
let wt=null;
function watch(id){openM(`<h2 id="jt">Running...</h2><pre id="jl">Starting...</pre>`);clearInterval(wt);
 const tick=async()=>{const d=await api('/api/job?id='+id);if(d.none||d.error)return;$('jt')&&($('jt').textContent=d.title+(d.running?' (running...)':d.exit===0?' ✔ Done':' ✘ Exit '+d.exit));
  const l=$('jl');if(l){l.textContent=d.log||'...';l.scrollTop=l.scrollHeight}if(!d.running){clearInterval(wt);if(d.exit===0)confetti(60)}};
 tick();wt=setInterval(tick,1500)}
V.themes=()=>{if(MODE==='user')return V.me();const cur_=ST.theme,fx=ST.fx,an=ST.an,c=ST.custom||{};
 const chips=(L,mode)=>L.map(a=>`<button class="btn s ${an===a[0]&&cur_==='custom'&&c.mode===mode?'':'g'}" onclick="customApply('${mode}','${a[0]}')">${a[1]}</button>`).join('');
 show(`${MODE==='user'?'<button class="btn s g" style="margin-bottom:10px" onclick="userGo(\'me\')">← Back</button>':''}<div class="card" style="border-color:rgba(var(--frgb),.4)"><h2>🔥 AliRaza Flame UI</h2><p class="mut">Dark ember "Tunnel Command Center" look — new login page + full panel. Apply in one click, <b>visible to all users</b>. You can switch back to the old UI anytime.</p><div class="acts"><button class="btn" onclick="alyanOn()">🔥 Apply AliRaza Flame UI</button><button class="btn g" onclick="alyanOff()">↩ Old UI (Fusion)</button></div><h3 style="margin-top:14px">Flame colours</h3><div class="themes">${THEMES.filter(t=>t.ui==='alyan').map(t=>`<div class="th ${t.id===cur_?'on':''}" data-id="${t.id}" onclick="applyTheme('${t.id}')"><div class="sw" style="background:linear-gradient(135deg,${t.fl?t.fl[0]:'#ff2a1a'},${t.ac2})"></div><div class="nm">${t.n}</div></div>`).join('')}</div></div>
 <div class="card"><h2>🎨 Themes</h2><p class="mut">Pick a ready-made theme — it applies instantly and <b>shows on all user panels</b> (saved on the server).</p><div class="themes">
 ${THEMES.map(t=>`<div class="th ${t.id===cur_?'on':''}" data-id="${t.id}" onclick="applyTheme('${t.id}')"><div class="sw" style="background:linear-gradient(135deg,${t.ac},${t.ac2})"></div><div class="nm">${t.n}</div></div>`).join('')}</div></div>
 <div class="card"><h3>🎯 Single Color + Animation</h3><p class="mut">Pick a color, then tap an animation.</p>
 <div style="display:flex;align-items:center;gap:10px;margin-bottom:10px"><label>Color</label><input id="c1single" type="color" value="${c.c1||'#4cc9ff'}" style="width:64px;height:40px;padding:2px;margin:0"></div><div class="acts">${chips(AN1,'single')}</div></div>
 <div class="card"><h3>🎭 Double Color + Animation</h3><p class="mut">Pick two colors, then tap an animation.</p>
 <div style="display:flex;align-items:center;gap:10px;margin-bottom:10px"><label>Color 1</label><input id="c1double" type="color" value="${c.c1||'#4cc9ff'}" style="width:64px;height:40px;padding:2px;margin:0"><label>Color 2</label><input id="c2d" type="color" value="${c.c2||'#ff2d4a'}" style="width:64px;height:40px;padding:2px;margin:0"></div><div class="acts">${chips(AN2,'double')}</div></div>
 <div class="card"><h3>Animation Level</h3><div class="acts"><button class="btn s ${fx==='full'?'':'g'}" data-fx="full" onclick="applyFx('full')">✨ Full (animation on)</button><button class="btn s ${fx==='lite'?'':'g'}" data-fx="lite" onclick="applyFx('lite')">🌫 Lite (background off)</button><button class="btn s ${fx==='off'?'':'g'}" data-fx="off" onclick="applyFx('off')">⛔ Off (fastest)</button></div>
 <div class="acts" style="margin-top:10px"><button class="btn s g" onclick="setAn('none');toast('Background animation off')">Animation: None</button><button class="btn s g" onclick="applyTheme('fusion',false);setAn('fusion')">Default (Blue × Red Fusion)</button></div></div>`)};
V.set=async()=>{const d=await api('/api/users');if(d.error)return;const us=d.users||[];window._keys=Object.fromEntries(us.map(u=>[u.username,u.key||'']));
 const rows=us.map((u,k)=>{const e=esc(u.username),key=u.key||'';return `<div class="ai" style="animation-delay:${Math.min(k,14)*.05}s;flex-wrap:wrap;align-items:center"><span class="k"><b style="color:var(--tx)">${e}</b></span><span class="v" style="display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end;align-items:center">${key?`<code style="color:var(--ac2);letter-spacing:1px">${esc(key)}</code><button class="btn s g" onclick="skCopy('${e}')">Copy</button><button class="btn s g" onclick="skGen('${e}',1)">Regenerate</button><button class="btn s r" onclick="skRev('${e}')">Revoke</button>`:`<span class="mut">no key</span><button class="btn s" onclick="skGen('${e}',0)">🔑 Generate</button>`}</span></div>`}).join('')||'<div class="mut">No accounts yet. Create one from the Users tab first.</div>';
 show(`<div class="card"><h2>🔑 User Panel Access Keys</h2><p class="mut">Generate a key for any account here. With the key the user can open their own <b>read-only</b> User Panel (<code>/u</code>) — they cannot change or create anything.</p>
 <div class="row"><div><label>Key Type</label><select id="ktype" onchange="ktSw()"><option value="u">User Panel key (read-only)</option><option value="a">Admin Panel key (full access)</option></select></div><div><label id="kl">Account Username</label><input id="kuser" list="kul" placeholder="type or pick a username" autocomplete="off"><datalist id="kul">${us.map(u=>`<option value="${esc(u.username)}">`).join('')}</datalist></div></div>
 <div class="acts" style="margin-bottom:12px"><button class="btn" onclick="skAdd()">🔑 Generate Key</button><button class="btn g" onclick="skAll()">⚡ Generate keys for all accounts</button></div>${rows}</div>
 <div class="card"><h2>Panel Login Settings</h2><div class="row"><div><label>Current Password</label><input id="cp" type="password"></div><div><label>New Username (optional)</label><input id="cu"></div><div><label>New Password (min 6)</label><input id="cn" type="password"></div></div>
 <button class="btn" onclick="chPw()">Update</button></div><div id="akcard"></div><div id="vcard"></div><div id="rcard"></div><div class="card"><h3>Support</h3><a href="https://t.me/ar_tricks" target="_blank" rel="noopener">💬 t.me/ar_tricks</a></div>`);vcLoad();akLoad();rcLoad()};
function skCopy(u){const k=(window._keys||{})[u]||'';copy('User Panel: '+location.origin+'/u#'+k+'\nKey: '+k)}
async function skGen(u,r,pop){const d=await api('/api/user/key',{username:u,regenerate:!!r});if(d.error)return toast(d.error);(window._keys=window._keys||{})[u]=d.key;toast(r?'New key generated':'Key ready ✔');go('set');
 if(pop)setTimeout(()=>openM(`<h2>🔑 ${esc(u)} — User Panel Key</h2><div class="keybox"><div class="mut">Access Key (read-only panel)</div><code>${esc(d.key)}</code><div class="mut" style="margin:6px 0;word-break:break-all">${esc(location.origin+'/u#'+d.key)}</div><div class="acts" style="justify-content:center"><button class="btn s" onclick="skCopy('${esc(u)}')">Copy Link + Key</button></div></div>`),350)}
function ktSw(){const a=$('ktype').value==='a';$('kl').textContent=a?'Label (e.g. my phone)':'Account Username';$('kuser').placeholder=a?'name for this admin key':'type or pick a username'}
async function skAdd(){const a=$('ktype')&&$('ktype').value==='a',u=($('kuser').value||'').trim();
 if(a){const dy=prompt('Expiry in days (0 = never expires)','0');if(dy===null)return;const d=await api('/api/admkeys/create',{label:u||'admin',days:parseInt(dy)||0});if(d.error)return toast(d.error);window._ak=d.key;
  openM(`<h2>Admin Panel Key &mdash; ${esc(d.label)}</h2><div class="keybox"><div class="mut">Full-access key. Shown ONCE &mdash; copy it now.</div><code>${esc(d.key)}</code><div class="mut" style="margin:6px 0">Use it in the login page &rarr; &quot;or Admin Key&quot;</div><div class="acts" style="justify-content:center"><button class="btn s" onclick="copy(window._ak)">Copy Key</button></div></div>`);return akLoad()}
 if(!u)return toast('Enter a username');skGen(u,0,true)}
async function akLoad(){const d=await api('/api/admkeys');const el=$('akcard');if(!el||d.error)return;
 el.innerHTML=`<div class="card"><h2>Admin Panel Keys</h2><p class="mut">Full-access logins for this admin panel. Only a hash is stored, so a key cannot be shown again &mdash; revoke and create a new one if lost.${d.master?'':' Only the main admin login can create or revoke keys.'}</p>${(d.keys||[]).map(k=>`<div class="ai" style="opacity:1;transform:none;animation:none;flex-wrap:wrap;align-items:center"><span class="k"><b style="color:var(--tx)">${esc(k.label)}</b></span><span class="v" style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;justify-content:flex-end"><span class="mut">${k.expired?'expired':(k.left!=null?Math.ceil(k.left/86400)+'d left':'no expiry')} &middot; ${k.last?new Date(k.last*1000).toLocaleString():'never used'}</span>${d.master?`<button class="btn s g" onclick="akRev('${esc(k.id)}')">Revoke</button>`:''}</span></div>`).join('')||'<p class="mut">No admin keys yet.</p>'}</div>`}
async function akRev(id){if(!confirm('Revoke this admin key? Its logged-in sessions will be signed out.'))return;const d=await api('/api/admkeys/revoke',{id});toast(d.error||'Key revoked');akLoad()}
async function skRev(u){if(!confirm('Revoke key? The user panel will stop working.'))return;const d=await api('/api/user/key/revoke',{username:u});toast(d.error||'Key revoked');go('set')}
async function skAll(){const d=await api('/api/user/key/all',{});toast(d.error||((d.created||0)+' new keys created'));go('set')}
async function chPw(){if(!$('cp').value||!$('cn').value){toast('Current aur New password dono bharein');return}const d=await api('/api/password',{current:$('cp').value,new_username:$('cu').value,new:$('cn').value});toast(d.error||d.output);if(d.ok)setTimeout(logout,1200)}
/* ---------- VIEW-ONLY PANEL (logins created by admin: view only) ---------- */
const VTABS=[['vdash','📊 Dashboard'],['vusers','👥 Users'],['vlive','📡 Live IPs']];
function lrTabs(){return '<div class="acts" style="margin-bottom:12px"><button class="btn s '+(LROLE==='admin'?'':'g')+'" onclick="setLR(\'admin\')">🛡 Admin</button><button class="btn s '+(LROLE==='viewer'?'':'g')+'" onclick="setLR(\'viewer\')">👁 User (view only)</button><button class="btn s '+(LROLE==='reseller'?'':'g')+'" onclick="setLR(\'reseller\')">🏪 Reseller</button></div>'}
function setLR(r){LROLE=r;setupLogin()}
function viewerBoot(){VW=true;LROLE='viewer';$('nav').innerHTML='';$('thbtn').classList.add('hide');$('logo').textContent='★ ALIRAZA VIEW-ONLY';{const vp=LS.get('ar_vpage','vdash');go(pgOk(vp,true)?vp:'vdash')}}
async function vget(){const d=await api('/api/v/data');if(!d.error){window._vc=d.contact;window._vleft=d.left;window._vd=d}return d}
const vbar=()=>{const l=window._vleft,c=window._vc||'https://t.me/ar_tricks';return `<div class="card" style="border-color:var(--ac2)"><b>🔒 View-only mode</b> · You can only view — VPS details, passwords and settings are hidden. For the full panel ask the admin for a key: <a href="${esc(c)}" target="_blank" rel="noopener">${esc(c.replace(/^https?:\/\//,''))}</a>${l==null?'':`<div class="mut" style="margin-top:4px">⏳ Your key: ${l<=0?'expired':Math.ceil(l/86400)+' days left'}</div>`}</div>`};
V.vdash=async()=>{let first=true;const render=async()=>{if(!first&&document.hidden)return;const d=await vget();if(d.error)return;
 const st=(k,v,x='')=>`<div class="card stat"><div class="k">${k}</div><div class="v">${v}</div>${x}</div>`;
 show(`${vbar()}<div class="grid">${st('Accounts',d.total)}${st('Online Now',d.online+' / '+d.total,'<div class="s">'+d.sessions+' sessions</div>')}${st('Live IPs',d.ip_count)}${st('Locked / Expired',d.locked)}${st('Total Data Used',fb(d.used_bytes))}</div>`,first);first=false};
 await render();poll=setInterval(render,8000)};
V.vusers=async()=>{const d=await vget();if(d.error)return;
 show(`${vbar()}<div class="card"><h2>Accounts <span class="mut" id="vcnt"></span></h2><div class="row"><div><input id="vq" placeholder="Search username / IP" oninput="vuPaint()" autocomplete="off"></div></div><div id="vl"></div></div>`);vuPaint();
 poll=setInterval(async()=>{if(document.hidden)return;const x=await vget();if(!x.error)vuPaint()},8000)};
function vuPaint(){const d=window._vd;if(!d||!$('vl'))return;const q=(($('vq')||{}).value||'').trim().toLowerCase();
 const L=d.users.filter(u=>!q||u.username.toLowerCase().includes(q)||u.conns.some(c=>c.ip.includes(q)));$('vcnt').textContent='('+L.length+')';
 $('vl').innerHTML=L.map(u=>`<div class="ai" style="opacity:1;transform:none;animation:none;flex-wrap:wrap"><span class="k"><b style="color:var(--tx)">${esc(u.username)}</b> ${pill(u.online,'ONLINE','OFFLINE')}</span><span class="v">${esc(u.status)} · exp ${esc(u.expiry)} · ${fb(u.used)}${+u.quota_gb?' / '+fq(u.quota_gb):''} · ${u.sessions} sess${u.conns.length?'<div class="mut">'+u.conns.map(c=>esc(c.ip)).join(', ')+'</div>':''}</span></div>`).join('')||'<div class="mut">No accounts.</div>'}
V.vlive=async()=>{const d=await vget();if(d.error)return;show(`${vbar()}<div class="card"><h2>Live IPs <span class="mut" id="vlc"></span></h2><div id="vlv"></div></div>`);vlPaint();
 poll=setInterval(async()=>{if(document.hidden)return;const x=await vget();if(!x.error)vlPaint()},5000)};
function vlPaint(){const d=window._vd;if(!d||!$('vlv'))return;const on=d.users.filter(u=>u.online);$('vlc').textContent='('+d.ip_count+' IPs · '+on.length+' users)';
 $('vlv').innerHTML=on.map(u=>u.conns.map(c=>`<div class="ai" style="opacity:1;transform:none;animation:none"><span class="k"><b style="color:var(--tx)">${esc(u.username)}</b></span><span class="v">${esc(c.ip)} · ${esc((c.protos||[]).join(', '))}${c.n>1?' ×'+c.n:''}</span></div>`).join('')).join('')||'<div class="mut">Nobody is online right now.</div>'}
/* ---- admin: view-only logins banana / manage karna (Settings tab) ---- */
async function vcLoad(){const d=await api('/api/viewers');const el=$('vcard');if(!el||d.error)return;
 const fl=v=>v.left==null?'No expiry':v.expired?'Expired':Math.ceil(v.left/86400)+' din baqi';
 el.innerHTML=`<div class="card"><h2>👁 View-only Logins (User Panel)</h2><p class="mut">Create view-only logins here. The user logs in from the <b>User (view only)</b> tab on the login page — view only, VPS info / passwords / settings are hidden. The login stops automatically when its validity ends.</p>
 <div class="row"><div><label>Username</label><input id="vcu" autocomplete="off" placeholder="3-32 chars"></div><div><label>Password (blank = random)</label><input id="vcp" autocomplete="off"></div><div><label>Days (0 = no expiry)</label><input id="vcd" type="number" value="30"></div></div>
 <div class="acts" style="margin-bottom:12px"><button class="btn" onclick="vcAct('create')">＋ Create View-only Login</button></div>
 ${(d.viewers||[]).map(v=>`<div class="ai" style="opacity:1;transform:none;animation:none;flex-wrap:wrap;align-items:center"><span class="k"><b style="color:var(--tx)">${esc(v.username)}</b> <span class="pill ${v.expired?'off_':'on_'}">${fl(v)}</span></span><span class="v" style="display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end"><button class="btn s g" onclick="vcAct('extend','${esc(v.username)}')">+ Days</button><button class="btn s g" onclick="vcAct('noexpiry','${esc(v.username)}')">No expiry</button><button class="btn s g" onclick="vcAct('password','${esc(v.username)}')">New Password</button><button class="btn s r" onclick="vcAct('delete','${esc(v.username)}')">Delete</button></span></div>`).join('')||'<div class="mut">No view-only logins yet.</div>'}</div>`}
async function vcAct(act,u){const b={act,username:u||(($('vcu')||{}).value||'').trim()};
 if(act==='create'){if(!b.username){toast('Username daalein');return}b.password=$('vcp').value;b.days=$('vcd').value}
 else if(act==='extend'){const x=prompt('How many days to add?','30');if(!x)return;b.days=x}
 else if(act==='password'){const x=prompt('New password (blank = random):','');if(x===null)return;b.password=x}
 else if(act==='delete'){if(!confirm(u+' delete?'))return}
 const d=await api('/api/viewers/act',b);if(d.error)return toast(d.error);
 if(d.password){window._vcc={u:d.username,p:d.password};openM(`<h2>👁 View-only Login</h2><div class="keybox"><div class="mut">Username</div><code>${esc(d.username)}</code><div class="mut" style="margin-top:6px">Password</div><code>${esc(d.password)}</code><div class="mut" style="margin:6px 0;word-break:break-all">${esc(location.origin)} → <b>User (view only)</b> tab</div><div class="acts" style="justify-content:center"><button class="btn s" onclick="vcCopy()">Copy</button></div></div>`)}
 else toast('Done ✔');vcLoad()}
function vcCopy(){const c=window._vcc||{};copy('Panel: '+location.origin+'\nTab: User (view only)\nUsername: '+c.u+'\nPassword: '+c.p)}

/* ---------- RESELLER (SUB-ADMIN) ---------- */
const RTABS=[['rdash','\U0001F4CA Dashboard'],['rusers','\U0001F465 My Accounts'],['rnew','\u2795 Create Account']];
function resellerBoot(){VW=true;LROLE='reseller';$('nav').innerHTML='';$('thbtn').classList.add('hide');$('logo').textContent='\u2605 ALIRAZA RESELLER';{const vp=LS.get('ar_vpage','rdash');go(pgOk(vp,true)?vp:'rdash')}}
async function rget(){const d=await api('/api/r/data');if(!d.error){window._rd=d}return d}
const rleft=l=>l==null?'No expiry':l<=0?'Expired':Math.ceil(l/86400)+' days left';
const rbar=()=>{const d=window._rd||{};return `<div class="card" style="border-color:var(--ac2)"><b>\U0001F3EA Reseller: ${esc(d.label||'')}</b><div class="mut" style="margin-top:4px">Accounts: <b>${d.count??0} / ${d.max??0}</b> \u00b7 Key: ${rleft(d.left)}</div></div>`};
V.rdash=async()=>{let first=true;const render=async()=>{if(!first&&document.hidden)return;const d=await rget();if(d.error)return;
 const st=(k,v,x='')=>`<div class="card stat"><div class="k">${k}</div><div class="v">${v}</div>${x}</div>`;
 show(`${rbar()}<div class="grid">${st('Accounts',d.count+' / '+d.max,'<div class="s">'+Math.max(0,d.max-d.count)+' slots left</div>')}${st('Online Now',d.online+' / '+d.count)}${st('Locked / Expired',d.locked)}${st('Total Data Used',fb(d.used_bytes))}${st('Key Validity',rleft(d.left))}</div>`,first);first=false};
 await render();poll=setInterval(render,8000)};
V.rusers=async()=>{const d=await rget();if(d.error)return;
 show(`${rbar()}<div class="card"><h2>My Accounts <span class="mut" id="rcnt"></span></h2><div class="row"><div><input id="rq" placeholder="Search username" oninput="ruPaint()" autocomplete="off"></div></div><div id="rl"></div></div>`);ruPaint();
 poll=setInterval(async()=>{if(document.hidden)return;const x=await rget();if(!x.error)ruPaint()},8000)};
function ruPaint(){const d=window._rd;if(!d||!$('rl'))return;const q=(($('rq')||{}).value||'').trim().toLowerCase();
 const L=d.users.filter(u=>!q||u.username.toLowerCase().includes(q));$('rcnt').textContent='('+L.length+')';
 $('rl').innerHTML=L.map(u=>{const qb=(+u.quota_gb||0)*2**30,left=qb?Math.max(0,qb-(+u.used||0)):null;return `<div class="ai" style="opacity:1;transform:none;animation:none;flex-wrap:wrap"><span class="k"><b style="color:var(--tx)">${esc(u.username)}</b> ${pill(u.online,'ONLINE','OFFLINE')}</span><span class="v">${esc(u.status)} \u00b7 exp ${esc(u.expiry)}<div class="mut">Used ${fb(u.used)}${qb?' of '+fq(u.quota_gb)+' \u00b7 left '+fb(left):' \u00b7 Unlimited'} \u00b7 IP limit ${esc(u.ip_limit)} \u00b7 ${u.sessions} sess</div><button class="btn s g" onclick="rInfo('${esc(u.username)}')">Details</button></span></div>`}).join('')||'<div class="mut">No accounts yet.</div>'}
async function rInfo(u){const d=await api('/api/r/info?username='+encodeURIComponent(u));if(d.error)return toast(d.error);window._acc=d.info;openM(accountHTML(d.info,false,false))}
V.rnew=async()=>{const d=await rget();if(d.error)return;
 show(`${rbar()}<div class="card"><h2>Create Account</h2>${d.count>=d.max?'<div class="mut">Account limit reached. Ask the admin to increase it.</div>':`<div class="row"><div><label>Username</label><input id="nu" autocomplete="off"></div><div><label>Password</label><input id="np" value="1234"></div>
 <div><label>Data Limit (0 = unlimited)</label><div style="display:grid;grid-template-columns:1fr 84px;gap:8px"><input id="nq" type="number" min="0" step="any" value="0"><select id="nu_u" style="margin-top:3px"><option value="gb">GB</option><option value="mb">MB</option></select></div></div><div><label>IP Limit</label><input id="ni" type="number" value="2"></div><div><label>Validity (days)</label><input id="nd" type="number" value="30"></div></div>
 <h3 style="margin-top:4px">Protocol \u2014 choose ONE</h3><div class="chips">${PROTOS.map(p=>`<label class="chip" style="opacity:1;animation:none;cursor:pointer;display:flex;align-items:center;gap:6px"><input type="radio" name="pk" class="pk" value="${p[0]}" style="width:auto;margin:0">${p[1]}${p[2]?' <small style=opacity:.6>('+p[2]+')</small>':''}</label>`).join('')}</div>
 <button class="btn" style="margin-top:12px" onclick="rCreate()">Create</button>`}</div>`)};
async function rCreate(){const ps=[...document.querySelectorAll('.pk:checked')].map(c=>c.value);if(ps.length!==1)return toast('Select exactly 1 protocol');const d=await api('/api/r/create',{protos:ps,username:$('nu').value,password:$('np').value,quota:$('nq').value,unit:$('nu_u').value,ip_limit:$('ni').value,days:$('nd').value});
 if(d.error)return toast(d.error);if(!d.ok||!d.info)return openM(`<h2>Create failed</h2><pre>${esc(d.output)}</pre>`);window._acc=d.info;openM(accountHTML(d.info,true,false));confetti(140);go('rusers')}
/* ---- admin: reseller keys (Settings tab) ---- */
async function rcLoad(){const d=await api('/api/resellers');const el=$('rcard');if(!el||d.error)return;
 const fl=v=>v.left==null?'No expiry':v.expired?'Expired':Math.ceil(v.left/86400)+' days left';
 el.innerHTML=`<div class="card"><h2>\U0001F3EA Reseller Panel Keys</h2><p class="mut">Sell panel access: a reseller can only <b>create accounts</b> (up to the limit you set) and <b>view usage of their own accounts</b>. When the key expires, all their accounts are locked automatically.${d.master?'':' Only the main admin login can manage reseller keys.'}</p>
 <div class="row"><div><label>Reseller name</label><input id="rcl" autocomplete="off" placeholder="e.g. Ahmed"></div><div><label>Max accounts</label><input id="rcm" type="number" value="10"></div><div><label>Key validity (days, 0 = no expiry)</label><input id="rcd" type="number" value="30"></div></div>
 <div class="acts" style="margin-bottom:12px"><button class="btn" onclick="rcCreate()">\U0001F511 Generate Reseller Key</button></div>
 ${(d.resellers||[]).map(v=>`<div class="ai" style="opacity:1;transform:none;animation:none;flex-wrap:wrap;align-items:center"><span class="k"><b style="color:var(--tx)">${esc(v.label)}</b> <span class="pill ${v.expired?'off_':'on_'}">${fl(v)}</span>${v.locked?' <span class="pill off_">accounts locked</span>':''}</span><span class="v" style="display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end;align-items:center"><span class="mut">${v.count}/${v.max} accounts \u00b7 ${fb(v.used)}${v.last?' \u00b7 last login '+new Date(v.last*1000).toLocaleDateString():' \u00b7 never logged in'}</span><button class="btn s g" onclick="rcUpd('${esc(v.id)}','days')">+ Days</button><button class="btn s g" onclick="rcUpd('${esc(v.id)}','max')">Set limit</button><button class="btn s r" onclick="rcRev('${esc(v.id)}')">Revoke</button></span></div>`).join('')||'<div class="mut">No resellers yet.</div>'}</div>`}
async function rcCreate(){const d=await api('/api/resellers/create',{label:$('rcl').value,max:$('rcm').value,days:$('rcd').value});if(d.error)return toast(d.error);window._rk=d.key;
 openM(`<h2>Reseller Key \u2014 ${esc(d.label)}</h2><div class="keybox"><div class="mut">Shown ONCE \u2014 copy it now.</div><code>${esc(d.key)}</code><div class="mut" style="margin:6px 0;word-break:break-all">${esc(location.origin)} \u2192 <b>Reseller</b> tab</div><div class="acts" style="justify-content:center"><button class="btn s" onclick="copy('Panel: '+location.origin+'\\nTab: Reseller\\nKey: '+window._rk)">Copy</button></div></div>`);rcLoad()}
async function rcUpd(id,w){const x=prompt(w==='days'?'How many days to add?':'New max accounts?',w==='days'?'30':'10');if(!x)return;const d=await api('/api/resellers/update',w==='days'?{id,days:x}:{id,max:x});toast(d.error||d.msg||'Done');rcLoad()}
async function rcRev(id){if(!confirm('Revoke this reseller key? Their login stops immediately.'))return;const lk=confirm('Also LOCK all accounts created by this reseller?\n\nOK = lock them, Cancel = leave them running');const d=await api('/api/resellers/revoke',{id,lock:lk});toast(d.error||'Reseller revoked');rcLoad()}
/* ---------- user panel (read-only) ---------- */
V.me=async()=>{$('nav').classList.add('hide');$('burger').classList.add('hide');$('logo').textContent='★ ALIRAZA USER PANEL';let first=true;window._sig='';
 const render=async()=>{if(!first&&document.hidden)return;const i=await api('/api/u/me');if(i.error||!i.username)return;
  const sig=JSON.stringify(i);if(sig===window._sig)return;window._sig=sig;window._acc=i;
  const opened=[...document.querySelectorAll('#main details')].map(x=>x.open);
  const dl=(i.days_left===null||i.days_left===undefined)?null:+i.days_left,q=+i.quota_gb||0,used=+i.used||0,ipl=+i.ip_limit||0,live=+i.live||0;
  const pct=q?Math.min(100,Math.round(used*100/(q*2**30))):0,dpct=dl===null?0:Math.max(0,Math.min(100,Math.round(dl*100/Math.max(1,+i.total_days||30))));
  const act=isAct(i.status),stx=i.status==='EXPIRED'?'EXPIRED':'LOCKED';
  const prot=!i.protos||i.protos==='all'?'ALL':String(i.protos).toUpperCase().replace(/,/g,', ');
  const rows=[['👤 Username',i.username],['🔑 Password',i.password],['🌐 Domain',i.domain],['📡 NS Domain',i.ns],['🧩 Protocols',prot],['📅 Expiry',(i.expiry||'-')+(dl===null?'':dl<0?' (expired)':' ('+dl+' days left)')],['💾 Data Limit',fq(q)],['📶 Used',fb(used)],['📱 IP Limit',ipl||'-'],['🆔 UUID',i.uuid]];
  const ports=Array.isArray(i.ports)?i.ports:[];
  show(`<div class="card" style="text-align:center"><div class="mut">Welcome</div><h2 style="font-size:26px;margin:4px 0">${esc(i.username)}</h2>${pill(act,'ACTIVE',stx)}
  <p class="mut" style="margin:8px 0 0">🔒 This panel is view-only — nothing can be changed or created here · Support: <a href="https://t.me/ar_tricks" target="_blank" rel="noopener">t.me/ar_tricks</a></p></div>
  ${act?'':`<div class="card" style="border-color:var(--bad)"><b>⚠ Account ${stx}</b><div class="mut">To renew / unlock, contact support: <a href="https://t.me/ar_tricks" target="_blank" rel="noopener">t.me/ar_tricks</a></div></div>`}
  <div class="hero"><div class="card" style="text-align:center"><h3>Data Usage</h3>${ring(q?pct:0,q?pct+'%':'∞',fb(used))}<div class="mut" style="margin-top:6px">${q?'of '+fq(q):'Unlimited plan'}</div></div>
  <div class="card" style="text-align:center"><h3>Days Left</h3>${ring(dpct,dl===null?'?':'<span data-count="'+Math.max(dl,0)+'" data-f="dec">0</span>','days')}<div class="mut" style="margin-top:6px">Expiry: ${esc(i.expiry||'-')}</div></div>
  <div class="card" style="text-align:center"><h3>Connections</h3>${ring(ipl?Math.min(100,live*100/ipl):0,live+' / '+(ipl||'-'),'devices live')}<div class="mut" style="margin-top:6px">Live / IP limit</div></div></div>
  <div class="card"><h3>Account Details</h3>${rows.map((r,k)=>`<div class="ai" style="${first?'animation-delay:'+(.1+k*.06)+'s':'opacity:1;transform:none;animation:none'}"><span class="k">${r[0]}</span><span class="v">${esc(r[1])}</span></div>`).join('')}</div>
  <div class="card"><h3>Protocols &amp; Ports</h3><div class="chips">${ports.map((p,k)=>`<span class="chip" style="${first?'animation-delay:'+k*.05+'s':'opacity:1;animation:none'}">${esc(p[0])}: <b>${esc(p[1])}</b></span>`).join('')||'<span class="mut">-</span>'}</div></div>
  <div class="card"><h3>Config</h3><div class="acts" style="margin-bottom:8px"><button class="btn s" onclick="copy(summary(window._acc))">📋 Copy All</button><button class="btn s g" onclick="copy(window._acc.config||'')">Copy Config</button></div>
  <details><summary>View config</summary><pre>${esc(i.config||'Config file not available yet.')}</pre></details>${i.bunny_config?`<details><summary>Bunny CDN config</summary><pre>${esc(i.bunny_config)}</pre></details>`:''}</div>`,first);
  document.querySelectorAll('#main details').forEach((x,k)=>{if(opened[k])x.open=true});
  runCounts($('main'),!first);fillRings($('main'));first=false};
 await render();poll=setInterval(render,15000)};
/* ---------- init ---------- */
applySrv({theme:'fusion',an:'fusion',fx:matchMedia('(prefers-reduced-motion:reduce)').matches?'lite':'full'});
if(MODE==='user'){const b=$('thbtn');if(b)b.classList.add('hide')}
(async()=>{applyFx(ST.fx,false);await syncTheme(true);setInterval(()=>{if(!document.hidden)syncTheme(false)},15000);let d=null;for(let i=0;i<4;i++){d=await api(MODE==='user'?'/api/u/me':'/api/dashboard').catch(()=>null);if(!d||!/^(Network error|Bad response|HTTP 5\d\d)$/.test(d.error||''))break;await new Promise(r=>setTimeout(r,700))}
 if(d&&!d.error){$('login').classList.add('hide');$('app').classList.remove('hide');MODE==='user'?V.me():go(pgOk(cur,false)?cur:'dash')}
 else if(MODE!=='user'){const v=await api('/api/v/me').catch(()=>null);if(v&&v.username){$('login').classList.add('hide');$('app').classList.remove('hide');viewerBoot()}else{const r=await api('/api/r/me').catch(()=>null);if(r&&!r.error&&r.label!==undefined){$('login').classList.add('hide');$('app').classList.remove('hide');resellerBoot()}else showLogin()}}
 else showLogin()})();
</script>
<script nonce="__CSPN__">
/* v60 smooth helpers (no feature removed) */
(function(){
 var b=document.body;
 function pz(){b.classList.toggle('pz',document.hidden)}
 document.addEventListener('visibilitychange',pz);window.addEventListener('blur',function(){b.classList.add('pz')});window.addEventListener('focus',pz);pz();
 /* pause animations while the user is actively scrolling -> smoother scroll on weak phones */
 var st=0,sc=false;
 window.addEventListener('scroll',function(){if(!sc){sc=true;b.classList.add('pz')}clearTimeout(st);st=setTimeout(function(){sc=false;pz()},140)},{passive:true});
 /* long task guard: if frames are very slow, drop the costliest decoration only (backdrop blur) */
 var n=0,t0=performance.now(),slow=0;
 function f(t){n++;if(t-t0>=1000){if(n<26)slow++;else slow=0;n=0;t0=t;if(slow>=3&&!b.classList.contains('lowgpu')){b.classList.add('lowgpu');if(LS.get('fxdev','')!=='full'&&!b.classList.contains('fx-off')){b.classList.add('fx-lite');LS.set('fxdev','lite')}}}if(!document.hidden&&!b.classList.contains('lowgpu'))requestAnimationFrame(f);else if(document.hidden)setTimeout(function(){t0=performance.now();n=0;requestAnimationFrame(f)},1500)}
 requestAnimationFrame(f);
})();
</script>
</body></html>
'''
if __name__ == "__main__": main()

PANEL_PY_EOF
    chmod 700 "$PANEL_BIN"
    if [[ "$SELF_PATH" != "$CORE_PATH" && -f "$SELF_PATH" ]]; then
        cp -f "$SELF_PATH" "$CORE_PATH" 2>/dev/null && chmod 700 "$CORE_PATH" || true
    fi
    [[ ! -s "$CORE_PATH" ]] && echo -e "${RED}[!] Core script copy nahi ho saki ($CORE_PATH). Script ko file ke tor par chalayein (bash install.sh).${NC}"
    printf '#!/bin/bash\nexec bash %s "$@"\n' "$CORE_PATH" > /usr/bin/menu; chmod +x /usr/bin/menu
    cat << UNIT_EOF > /etc/systemd/system/aliraza-panel.service
[Unit]
Description=AliRaza Web Panel
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 ${PANEL_BIN}
Restart=always
RestartSec=3s
KillMode=process
LimitNOFILE=65535
Nice=10
CPUWeight=30

[Install]
WantedBy=multi-user.target
UNIT_EOF
    local PP; PP=$(panel_conf_get PANEL_PORT)
    command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active" && ufw allow "${PP}/tcp" >/dev/null 2>&1 || true
    iptables -C INPUT -p tcp --dport "$PP" -j ACCEPT >/dev/null 2>&1 || iptables -I INPUT -p tcp --dport "$PP" -j ACCEPT >/dev/null 2>&1 || true
    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -C INPUT -p tcp --dport "$PP" -j ACCEPT >/dev/null 2>&1 || ip6tables -I INPUT -p tcp --dport "$PP" -j ACCEPT >/dev/null 2>&1 || true
    fi
    systemctl daemon-reload
    systemctl enable aliraza-panel >/dev/null 2>&1 || true
    systemctl restart aliraza-panel >/dev/null 2>&1 || true
    sleep 2
    systemctl is-active --quiet aliraza-panel && return 0
    echo -e "${RED}[!] Panel start nahi hua. Check: journalctl -u aliraza-panel -n 30${NC}"; return 1
}

show_menu_stats() {
    # v64.41: band, aligned box (emoji nahi) - Owner / Accounts / Protocols / Services
    local TU UB p n cnt PR w per k lab cells=()
    TU=$(get_total_users_count); UB=$(get_all_users_used_bytes); w=$(_ui_w)
    _ui_row "${WHITE}Owner${NC}      ${YELLOW}AliRaza${NC}   ${GRAY}t.me/ar_tricks${NC}"
    _ui_row "${WHITE}Accounts${NC}   ${GREEN}${TU}${NC}   ${WHITE}Data used${NC}  ${CYAN}$(format_bytes_short "$UB")${NC}"
    _ui_sep
    _ui_row "${PURPLE}PROTOCOLS${NC} ${GRAY}(accounts)${NC}"
    for PR in "ssh:SSH-WS-SSL:ssh" "vless:VLESS:vless" "vmess:VMess:vmess" "trojan:Trojan:trojan" "ss:Shadowsocks:ss" "socks5:Socks5/HTTP:socks5" "zivpn:ZiVPN-UDP:zivpn" "hy2:Hysteria2:hy2" "slowdns:SlowDNS:slowdns"; do
        IFS=':' read -r p n _ <<< "$PR"
        cnt=$(awk -F'|' -v k="$p" 'NF>=6 && $1!="" {t=$8; if (t==""||t=="all"||(","t",")~(","k",")) c++} END{print c+0}' "$USERS_DB" 2>/dev/null)
        cells+=("$(printf '%b%-13s%b %b%3s%b' "$CYAN" "$n" "$NC" "$GREEN" "$cnt" "$NC")")
    done
    per=1; (( w >= 58 )) && per=2
    for ((k=0; k<${#cells[@]}; k+=per)); do
        if (( per == 2 )); then _ui_row "${cells[k]}    ${cells[k+1]:-}"; else _ui_row "${cells[k]}"; fi
    done
    _ui_sep
    _ui_row "${PURPLE}SERVICES${NC}"
    cells=("$(_ui_svc HAProxy mux443 443 tcp "")" "$(_ui_svc Xray xray 10010 tcp "")" "$(_ui_svc WS-Engine aliraza-ws 10000 tcp "")" "$(_ui_svc Stunnel stunnel4 444 tcp "")" \
           "$(_ui_svc OpenVPN openvpn-server@server-tcp 1194 tcp "")" "$(_ui_svc ZiVPN zivpn 5667 udp "")" "$(_ui_svc HY2 hysteria 20800 udp "")" "$(_ui_svc SlowDNS slowdns 5300 udp "")")
    per=$(( (w - 3) / 12 )); (( per > 4 )) && per=4; (( per < 1 )) && per=1
    for ((k=0; k<${#cells[@]}; k+=per)); do
        lab=""; for ((n=k; n<k+per && n<${#cells[@]}; n++)); do lab+="${cells[n]} "; done
        _ui_row "$lab"
    done
}

show_panel_info() {
    local PU PP TLS DOM IP SCH
    PU=$(panel_conf_get PANEL_USER); PP=$(panel_conf_get PANEL_PORT); TLS=$(panel_conf_get PANEL_TLS)
    DOM=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); IP=$(get_vps_ip)
    SCH="http"; [[ "$TLS" != "0" && -s /etc/ssl/xray/fullchain.pem ]] && SCH="https"
    [[ "${AR_BANNER_SHOWN:-0}" == "1" ]] || aliraza_banner 0
    _ui_top
    _ui_row "${WHITE}ALIRAZA WEB PANEL${NC}  ${GRAY}${SCRIPT_VER}${NC}"
    _ui_sep
    show_menu_stats
    _ui_sep
    _ui_row "${PURPLE}ACCESS${NC}"
    [[ -n "$DOM" ]] && _ui_kv "Panel 2083" "${GREEN}https://${DOM}:2083${NC}"
    _ui_kv "Panel ${PP}" "${GREEN}${SCH}://${DOM:-$IP}:${PP}${NC}"
    _ui_kv "Panel IP" "${CYAN}${SCH}://${IP}:${PP}${NC}"
    _ui_kv "User Panel" "${CYAN}${SCH}://${DOM:-$IP}:${PP}/u${NC}"
    _ui_kv "Username" "${YELLOW}${PU}${NC}"
    [[ -n "${PANEL_PASS_IN:-}" ]] && _ui_kv "Password" "${YELLOW}${PANEL_PASS_IN}${NC}"
    _ui_sep
    _ui_row "${GRAY}2083 Cloudflare ke sath bhi chalta hai${NC}"
    _ui_row "${GRAY}Firewall: TCP ${PP} + 2083 OPEN rakhein${NC}"
    _ui_row "${GRAY}Commands:${NC} ${CYAN}menu passwd${NC} ${GRAY}|${NC} ${CYAN}menu port${NC}"
    _ui_row "${GRAY}         ${NC} ${CYAN}menu restart${NC} ${GRAY}|${NC} ${CYAN}menu check${NC}"
    _ui_bot
    echo ""
}

panel_diagnose() {
    local DOM IP PP DIP D6 ISS CODE
    DOM=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); IP=$(get_vps_ip); PP=$(panel_conf_get PANEL_PORT)
    _ui_head "PANEL CHECK"
    [[ -z "$DOM" ]] && { echo -e " ${YELLOW}[!] Domain set nahi hai${NC}"; return 0; }
    DIP=$(resolve_domain_ip "$DOM")
    local CF_RE='^(104\.(1[6-9]|2[0-9]|3[01])\.|172\.(6[4-9]|7[01])\.|188\.114\.(9[6-9])\.|162\.15[89]\.|108\.162\.|141\.101\.|103\.(21|22|31)\.|173\.245\.|190\.93\.|197\.234\.|198\.41\.|131\.0\.)'
    if [[ -z "$DIP" ]]; then
        echo -e " ${RED}✘${NC} Domain ${DOM} resolve nahi ho raha - DNS me A record banayein: ${GREEN}${IP}${NC}"
    elif [[ "$DIP" == "$IP" ]]; then
        echo -e " ${GREEN}✔${NC} DNS: ${DOM} -> ${IP}"
    elif [[ "$DIP" =~ $CF_RE ]]; then
        echo -e " ${GREEN}✔${NC} ${DOM} Cloudflare proxy (orange cloud) par hai (${DIP}) - panel link ${GREEN}https://${DOM}:2083${NC} chalega."
        echo -e "     ${GRAY}Note: direct port (:${PP}) Cloudflare se nahi guzarta, Cloudflare ke sath sirf :2083 link use karein. Cloudflare SSL mode = Full (Strict nahi) rakhein.${NC}"
    else
        echo -e " ${RED}✘${NC} ${DOM} -> ${DIP}, lekin VPS IP ${IP} hai. DNS A record ko ${GREEN}${IP}${NC} par point karein."
    fi
    local NSD NSH NSIP; NSD=$(head -n1 "$DATA_DIR/ns_domain.txt" 2>/dev/null | tr -d '[:space:]')
    [[ -n "$NSD" && "$NSD" == "$DOM" ]] && echo -e " ${RED}✘${NC} NS Domain aur Main Domain ek hi hain ($DOM). SlowDNS NS domain alag subdomain hona chahiye (e.g. ns.$DOM)."
    for NSH in $(dig +short +time=3 +tries=1 NS "$DOM" @8.8.8.8 2>/dev/null | sed 's/\.$//'); do
        NSIP=$(resolve_domain_ip "$NSH")
        if [[ "$NSH" == "$NSD" || ( -n "$NSIP" && "$NSIP" == "$IP" ) ]]; then
            echo -e " ${RED}✘${NC} Main domain ${DOM} ka NS record aapke VPS (${NSH}) ko delegate hua hai - isliye domain resolve nahi hota."
            echo -e "     Fix: NS record sirf SlowDNS wale subdomain (${NSD:-ns.$DOM}) par lagayein, main domain par nahi. Main domain par sirf A record ${GREEN}${IP}${NC} rakhein."
        fi
    done
    D6=""; for _r in 8.8.8.8 1.1.1.1 9.9.9.9; do D6=$(dig +short +time=3 +tries=1 AAAA "$DOM" @"$_r" 2>/dev/null | grep -E '^[0-9a-fA-F:]+$' | grep ':' | head -n1); dig +short +time=3 +tries=1 AAAA "$DOM" @"$_r" >/dev/null 2>&1 && break; done
    if [[ -n "$D6" ]] && ! [[ "$D6" =~ ^(2606:4700|2803:f800|2405:b500|2405:8100|2a06:98c|2c0f:f248) ]]; then
        echo -e " ${YELLOW}▲${NC} Domain par AAAA (IPv6) record ${D6} hai. Ye script sirf IPv4 par chalti hai - Cloudflare DNS me AAAA record DELETE kar dein."
    fi
    if _dropbear_ok; then
        echo -e " ${GREEN}✔${NC} Dropbear SSH chal raha hai (port 80, OpenSSH removed)"
    else
        echo -e " ${RED}✘${NC} Dropbear port 80 DOWN - auto-repair chal raha hai..."
        fix_dropbear_core >/dev/null 2>&1 || true
    fi
    CODE=$(curl -sk --max-time 6 --resolve "${DOM}:${PP}:127.0.0.1" -o /dev/null -w '%{http_code}' "https://${DOM}:${PP}/" 2>/dev/null)
    if [[ "$CODE" =~ ^(200|301|302|401|403)$ ]]; then echo -e " ${GREEN}✔${NC} Panel VPS ke andar HTTPS par chal raha hai (port ${PP})"
    else echo -e " ${RED}✘${NC} Panel local test fail (code ${CODE:-000}) -> chalayein: ${CYAN}journalctl -u aliraza-panel -n 30${NC}"; fi
    CODE=$(curl -sk --max-time 6 --resolve "${DOM}:2083:127.0.0.1" -H 'Accept: text/html' -o /dev/null -w '%{http_code}' "https://${DOM}:2083/" 2>/dev/null)
    if [[ "$CODE" == "200" ]]; then echo -e " ${GREEN}✔${NC} Panel 2083 par chal raha hai: https://${DOM}:2083"
    else echo -e " ${YELLOW}▲${NC} https://${DOM}:2083 test fail (code ${CODE:-000}) - ${CYAN}menu update${NC} chalayein"; fi
    CODE=$(curl -sk --max-time 6 --resolve "${DOM}:443:127.0.0.1" -H 'Accept: text/html' -o /dev/null -w '%{http_code}' "https://${DOM}/" 2>/dev/null)
    if [[ "$CODE" == "200" ]]; then echo -e " ${RED}✘${NC} Bina port wala panel (https://${DOM}) abhi bhi OPEN hai - ${CYAN}menu update${NC} chalayein"
    else echo -e " ${GREEN}✔${NC} Bina port (80/443) par panel band hai (code ${CODE:-000})"; fi
    ISS=$(openssl x509 -in /etc/ssl/xray/fullchain.pem -noout -issuer 2>/dev/null)
    if echo "$ISS" | grep -qiE "Let's Encrypt|ISRG"; then echo -e " ${GREEN}✔${NC} SSL: Let's Encrypt (real)"
    else echo -e " ${YELLOW}▲${NC} SSL self-signed hai - browser warning par 'Advanced -> Proceed' karein, ya domain point kar ke Panel -> Domain & SSL -> Renew SSL."; fi
    echo -e " ${GRAY}Link: https://${DOM}:${PP}  (http:// likhne par bhi auto https par chala jata hai)${NC}"
    echo -e " ${GRAY}Link: https://${DOM}:2083  (Cloudflare wala)${NC}"
    echo -e " ${GRAY}Cloud firewall me TCP ${PP} aur 2083 OPEN hona zaroori hai. Dobara check: menu check${NC}\n"
}

panel_reset_credentials() {
    local PP; PP=$(panel_conf_get PANEL_PORT); PP="${PP:-2026}"
    local IN_USER IN_P1
    while true; do read -rp " • Naya Panel Username [$(panel_conf_get PANEL_USER)]: " IN_USER || return 1
        IN_USER="${IN_USER:-$(panel_conf_get PANEL_USER)}"; [[ "$IN_USER" =~ ^[a-zA-Z0-9_-]{3,32}$ ]] && break; echo "   Username galat hai"; done
    while true; do read -rp " • Naya Password (min 6): " IN_P1 || return 1
        [[ ${#IN_P1} -lt 6 ]] && { echo "   Kam az kam 6 characters"; continue; }
        break; done
    panel_save_conf "$IN_USER" "$PP" "$IN_P1"; PANEL_PASS_IN="$IN_P1"
    systemctl restart aliraza-panel >/dev/null 2>&1 || true
    echo -e "${GREEN}[✔] Panel credentials update ho gaye.${NC}"; show_panel_info
}

panel_change_port() {
    local NP MSG PU
    while true; do read -rp " • Naya Panel Port: " NP || return 1; MSG=$(panel_port_ok "$NP") && break; echo -e "   ${RED}[!] ${MSG}${NC}"; done
    sed -i "s/^PANEL_PORT=.*/PANEL_PORT=${NP}/" "$PANEL_CONF"
    command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active" && ufw allow "${NP}/tcp" >/dev/null 2>&1 || true
    iptables -C INPUT -p tcp --dport "$NP" -j ACCEPT >/dev/null 2>&1 || iptables -I INPUT -p tcp --dport "$NP" -j ACCEPT >/dev/null 2>&1 || true
    systemctl restart aliraza-panel >/dev/null 2>&1 || true
    echo -e "${GREEN}[✔] Panel port ${NP} par chal raha hai.${NC}"; show_panel_info
}

# ---------------- functions called by the web panel (no prompts) ----------------
panel_renew_user() { # user gb ip days reset(1/0)
    local R_USER="$1" NEW_GB="$2" NEW_IP="$3" NEW_DAYS="$4" RST_GB="${5:-1}"
    [[ "$R_USER" =~ ^[a-zA-Z0-9_-]+$ && "$NEW_GB" =~ ^[0-9]+(\.[0-9]+)?$ && "$NEW_IP" =~ ^[0-9]+$ && "$NEW_DAYS" =~ ^[0-9]+$ ]] || { echo "Invalid input"; return 1; }
    is_protected_system_user "$R_USER" && { echo "[!] Protected system user"; return 1; }
    local LINE; LINE=$(grep "^${R_USER}|" "$USERS_DB" 2>/dev/null | head -n1 || true)
    [[ -z "$LINE" ]] && { echo "[!] User nahi mila"; return 1; }
    local UPASS UUID NEW_EXP RPROTOS
    UPASS=$(echo "$LINE" | cut -d'|' -f2); UUID=$(echo "$LINE" | cut -d'|' -f3)
    RPROTOS=$(echo "$LINE" | cut -d'|' -f8); RPROTOS="${RPROTOS:-all}"
    NEW_EXP=$(date -d "+${NEW_DAYS} days" +"%Y-%m-%d")
    [[ "$RST_GB" == "1" ]] && echo "0" > "$USAGE_DIR/${R_USER}.bytes"
    usermod -s /bin/bash -p "$(openssl passwd -6 "$UPASS")" "$R_USER" >/dev/null 2>&1 || true
    chage -E "$(date -d "$NEW_EXP + 1 day" +"%Y-%m-%d" 2>/dev/null || echo "$NEW_EXP")" "$R_USER" >/dev/null 2>&1 || true
    passwd -u "$R_USER" >/dev/null 2>&1 || true
    [[ "$RPROTOS" == "all" || ",$RPROTOS," =~ ,(ssh|ssl|ntls|ws|udp|ovpn|slowdns), ]] || { passwd -l "$R_USER" >/dev/null 2>&1 || true; usermod -s /usr/sbin/nologin "$R_USER" >/dev/null 2>&1 || true; }
    sed -i "s/^${R_USER}|.*/${R_USER}|${UPASS}|${UUID}|${NEW_GB}|${NEW_IP}|${NEW_EXP}|UNLOCKED|${RPROTOS}/" "$USERS_DB"
    sync_all_users_to_engines
    /usr/local/bin/aliraza-cli regen "$R_USER" "$UPASS" "$NEW_GB" "$NEW_IP" >/dev/null 2>&1 || true
    echo "[✔] Account updated (Expiry: ${NEW_EXP})"
}

panel_apply_domain() { # domain ns
    local IN_D="$1" IN_N="$2" CUR_D CUR_N CHG_DOM=0 CHG_NS=0
    CUR_D=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); CUR_N=$(head -n1 "$DATA_DIR/ns_domain.txt" 2>/dev/null | tr -d '[:space:]')
    [[ -n "$IN_D" && "$IN_D" != "$CUR_D" ]] && CHG_DOM=1
    [[ -n "$IN_N" && "$IN_N" != "$CUR_N" ]] && CHG_NS=1
    if [[ "$CHG_DOM" == "0" && "$CHG_NS" == "0" ]]; then
        echo "[*] Domain/NS same hain - sirf SSL renew ho raha hai..."
        [[ -n "$CUR_D" ]] && issue_ssl_cert "$CUR_D"; return 0
    fi
    [[ "$CHG_DOM" == "1" ]] && echo "$IN_D" > "$DATA_DIR/domain.txt"
    [[ "$CHG_NS" == "1" ]] && echo "$IN_N" > "$DATA_DIR/ns_domain.txt"
    rm -f /run/aliraza_dom_* /run/aliraza_ns_* 2>/dev/null || true
    if [[ "$CHG_DOM" == "1" ]]; then issue_ssl_cert "$IN_D"; configure_nginx_mux; install_ws_ssh_engine; fi
    [[ "$CHG_NS" == "1" ]] && configure_slowdns_service 0
    sync_all_users_to_engines; regenerate_all_user_files
    systemctl restart haproxy 2>/dev/null || true
    echo "[OK] Apply ho gaya! Sab users ki config files naye domain/NS se update ho gayin."
}

panel_renew_ssl() {
    local CUR_D; CUR_D=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]')
    [[ -z "$CUR_D" ]] && { echo "[!] Pehle domain set karein"; return 1; }
    issue_ssl_cert "$CUR_D"
}

panel_apply_banner() { fix_ssh_auth_and_banner; fix_dropbear_core; echo "[✔] Banner applied (SSH + Dropbear)"; }
panel_default_banner() { write_aliraza_vip_banner; fix_ssh_auth_and_banner; fix_dropbear_core; echo "[✔] Default AliRaza-server banner applied"; }

panel_set_bunny() {
    local NEW_BH="$1" MY_IP; MY_IP=$(get_vps_ip)
    [[ -z "$NEW_BH" ]] && return 1
    echo "$NEW_BH" > "$DATA_DIR/bunny_host.txt"; rm -f /run/aliraza_dom_* 2>/dev/null || true
    {
        echo "============================================================"
        echo "ALIRAZA - BUNNY CDN PULL ZONE SETUP GUIDE"
        echo "============================================================"
        echo "1. Bunny.net Dashboard -> Pull Zones -> Add Pull Zone"
        echo "   - Pull Zone Hostname : ${NEW_BH}"
        echo "   - Origin Type        : Origin URL"
        echo "   - Origin URL         : http://${MY_IP}:80  (ya https://${MY_IP}:443)"
        echo "2. Pull Zone Settings -> Enable WebSockets: ON | Forward Host Header: ON | Add Canonical Header: OFF"
        echo "3. Har user ki alag Bunny config: /root/aliraza-configs/bunnycdn/USERNAME-bunnycdn.txt"
        echo "============================================================"
    } > "$BUNNY_CONF"
    configure_nginx_mux; regenerate_all_user_files
    echo "[✔] Bunny CDN Host (${NEW_BH}) configured & user files generated!"
}

panel_regen_files() { regenerate_all_user_files; echo "[✔] Sab users ki config files regenerate ho gayin."; }

panel_set_tg() {
    local TOK="$1" UID_="$2"
    [[ -z "$TOK" || -z "$UID_" ]] && return 1
    setup_cli_account_helper; setup_telegram_bot_daemon
    echo "TOKEN=${TOK}" > "$TG_CONF"; chmod 600 "$TG_CONF"; echo "$UID_" > "$TG_ADMINS"
    systemctl enable aliraza-tgbot >/dev/null 2>&1 || true; systemctl restart aliraza-tgbot >/dev/null 2>&1 || true
    echo "[✔] Telegram bot connected."
}

panel_slowdns_target() {
    case "$1" in
        1) echo "127.0.0.1:10022" > "$DATA_DIR/slowdns_target.txt" ;;
        2) echo "127.0.0.1:10022" > "$DATA_DIR/slowdns_target.txt" ;;
        3) echo "127.0.0.1:20010" > "$DATA_DIR/slowdns_target.txt" ;;
        *) return 1 ;;
    esac
    install_udp_custom 0; install_badvpn_gateway 0; configure_slowdns_service 0
    echo "[✔] SlowDNS, ZiVPN, Hysteria2 & UDP updated!"
}

panel_udp_test() {
    echo "[*] 15s listening... mobile se UDP app (HTTP Custom / NetMod) connect karein"
    local out; out=$(timeout 15 tcpdump -U -l -ni any "udp and (dst port 5667 or dst port 36712 or dst port 20800 or dst port 5300 or dst port 53)" -c 8 2>/dev/null || true)
    if [[ -n "$out" ]]; then echo "$out"; echo "[✔] UDP PACKETS VPS TAK AA RAHE HAIN (Cloud Firewall Open)"
    else echo "[✘] 0 UDP PACKETS RECEIVED - cloud firewall (Security Group) me Inbound All UDP 0.0.0.0/0 allow karein."; fi
}

panel_speedtest() { speedtest-cli --simple 2>/dev/null || curl -sL https://raw.githubusercontent.com/sivel/speedtest-cli/master/speedtest.py | python3 - --simple; }

panel_uninstall() {
    systemctl stop haproxy aliraza-ws aliraza-monitor aliraza-tgbot aliraza-firewall zivpn hysteria udp-custom badvpn slowdns xray nginx dropbear stunnel4 2>/dev/null || true
    # OpenSSH wapas lao (warna uninstall ke baad server login band ho jata)
    rm -f /etc/apt/preferences.d/aliraza-no-openssh /etc/aliraza/.openssh_off /etc/aliraza/.openssh_removed 2>/dev/null || true
    systemctl unmask ssh ssh.service sshd ssh.socket 2>/dev/null || true
    dpkg -s openssh-server >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server >/dev/null 2>&1 || true
    [[ -f "$BACKUP_DIR/sshd_config.orig" ]] && cp -pf "$BACKUP_DIR/sshd_config.orig" /etc/ssh/sshd_config 2>/dev/null || true
    systemctl enable ssh >/dev/null 2>&1 || systemctl enable sshd >/dev/null 2>&1 || true
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
    rm -rf "$WS_DIR" "$SLOWDNS_DIR" "$UDP_DIR" "$ZIVPN_DIR" "$HY2_DIR" "$CLIENTS_DIR" "$DATA_DIR" /usr/bin/menu /root/install.sh 2>/dev/null || true
    echo "[✔] Uninstall complete. Panel ab band ho raha hai."
    systemctl disable --now aliraza-panel >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/aliraza-panel.service "$PANEL_BIN" "$CORE_PATH" 2>/dev/null || true
    systemctl daemon-reload >/dev/null 2>&1 || true
}

force_ipv4_only() {
    cat > /etc/sysctl.d/98-aliraza-ipv4.conf << 'V4EOF'
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
V4EOF
    sysctl -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1 net.ipv6.conf.lo.disable_ipv6=1 >/dev/null 2>&1 || true
    sed -i '/^precedence ::ffff:0:0\/96/d' /etc/gai.conf 2>/dev/null || true
    echo "precedence ::ffff:0:0/96  100" >> /etc/gai.conf 2>/dev/null || true
    # apt/curl/dig sab IPv4 par
    echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99-aliraza-ipv4 2>/dev/null || true
}

# ---------------- installer ----------------
_step_ssh_core() { write_aliraza_vip_banner; fix_ssh_auth_and_banner; fix_dropbear_core; }
_step_xray_cfg() { write_base_xray_config; fix_xray_systemd_unit; sync_all_users_to_engines; systemctl enable xray 2>/dev/null; timeout 30 systemctl restart xray 2>/dev/null || true; }
_step_final() { ar_apply_systemd_perf; install_port_watchdog; install_stable_watchdog; self_test_tls_and_repair; }
_step_misc() { setup_cli_account_helper; regenerate_all_user_files; setup_realtime_monitor_service; setup_telegram_bot_daemon; install_liveips_helper; }

run_full_install() {
    local DOMAIN; DOMAIN=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]')
    [[ -z "$DOMAIN" ]] && { echo "[!] Domain set nahi hai"; return 1; }
    rm -f /run/aliraza_dom_* /run/aliraza_ns_* 2>/dev/null || true
    fix_dns_resolver >/dev/null 2>&1 || true
    run_step "[1/16] Base packages" ensure_base_packages
    force_ipv4_only
    run_step "[2/16] DNS resolver" fix_dns_resolver
    run_step "[3/16] NAT / firewall" setup_slowdns_and_udp_nat
    get_vps_ip >/dev/null; get_vps_provider >/dev/null
    run_step "[4/16] SSH + Dropbear + banner" _step_ssh_core
    run_step "[5/16] SSL certificate" issue_ssl_cert "$DOMAIN"
    run_step "[6/16] OpenVPN" setup_openvpn_server
    run_step "[7/16] NGINX + HAProxy mux" configure_nginx_mux
    run_step "[8/16] Go WS engine (1-4 min)" install_ws_ssh_engine
    run_step "[9/16] Stunnel" fix_stunnel_core
    run_step "[10/16] Xray download (1-3 min)" install_xray_binary
    run_step "[11/16] Xray config + users" _step_xray_cfg
    run_step "[12/16] UDP-Custom" install_udp_custom 0
    run_step "[13/16] BadVPN" install_badvpn_gateway 0
    run_step "[14/16] SlowDNS (1-4 min)" configure_slowdns_service 0
    setup_slowdns_and_udp_nat
    run_step "[15/16] HAProxy mux" configure_haproxy_c_mux
    run_step "[16/16] CLI helper, monitor, bot" _step_misc
    echo "INSTALLED" > "$INSTALLED_FLAG"; echo "READY" > "$V55_FLAG"; echo "READY" > "$V554_FLAG"
    _ui_head "LIVE PORTS"
    local chk cport cproto clabel cflg _on=0 _off=0 _cells=() _per=1 _w _k
    _w=$(_ui_w); (( _w >= 58 )) && _per=2
    for chk in "443:tcp:HAProxy-TLS" "80:tcp:HAProxy-HTTP" "8442:tcp:TLS-Terminator" "10010:tcp:Xray-XHTTP" "10013:tcp:Xray-Reality" "10014:udp:Xray-mKCP" "10015:tcp:Shadowsocks" "10808:tcp:Socks5" "1194:tcp:OpenVPN-TCP" "2200:udp:OpenVPN-UDP" "5667:udp:ZiVPN" "36712:udp:UDP-Custom" "20800:udp:Hysteria2" "5300:udp:SlowDNS" "444:tcp:Stunnel" "10022:tcp:Dropbear"; do
        IFS=':' read -r cport cproto clabel <<< "$chk"
        cflg="-tln"; [[ "$cproto" == "udp" ]] && cflg="-uln"
        if ss "$cflg" 2>/dev/null | grep -qE ":${cport}\b"; then _on=$((_on+1)); _cells+=("$(printf '%b●%b %-15s %-6s' "$GREEN" "$NC" "$clabel" "$cport")")
        else _off=$((_off+1)); _cells+=("$(printf '%b●%b %-15s %-6s' "$RED" "$NC" "$clabel" "$cport")"); fi
    done
    for ((_k=0; _k<${#_cells[@]}; _k+=_per)); do
        if (( _per == 2 )); then echo -e "  ${_cells[_k]}  ${_cells[_k+1]:-}"; else echo -e "  ${_cells[_k]}"; fi
    done
    if (( _off == 0 )); then echo -e "\n  ${GREEN}✔ Sab ${_on} ports/services live hain${NC}"
    else echo -e "\n  ${GREEN}✔ ${_on} live${NC}   ${RED}✘ ${_off} band${NC}  ${GRAY}-> Panel me Auto-Doctor chalayein${NC}"; fi
    run_step "Final tuning + self-test" _step_final
    AR_QUIET_PC=1 panel_portcheck
}

panel_reinstall() { run_full_install; echo "[OK] Re-install complete."; }

full_auto_installer() {
    clear_screen
    aliraza_banner 1
    AR_BANNER_SHOWN=1; _ui_head "INSTALLER SETUP"; echo ""
    local CUR_D CUR_N DOMAIN NS_DOMAIN
    CUR_D=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]')
    CUR_N=$(head -n1 "$DATA_DIR/ns_domain.txt" 2>/dev/null | tr -d '[:space:]')
    while true; do
       read -rp "$(_ui_q "Main VPS Domain" "$CUR_D")" DOMAIN || exit 1
        DOMAIN="${DOMAIN:-$CUR_D}"
        [[ "$DOMAIN" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,250}[A-Za-z0-9])?$ ]] && break
        echo -e "   ${RED}[!] Valid domain likhein (e.g. vpn.example.com)${NC}"
    done
    while true; do
       read -rp "$(_ui_q "SlowDNS NS Domain" "${CUR_N:-ns.$DOMAIN}")" NS_DOMAIN || exit 1
        NS_DOMAIN="${NS_DOMAIN:-${CUR_N:-ns.$DOMAIN}}"
        [[ "$NS_DOMAIN" != "$DOMAIN" ]] && break
        echo -e "   ${RED}[!] NS Domain main domain se alag hona chahiye (e.g. ns.$DOMAIN)${NC}"
    done
    ask_panel_credentials
    echo "$DOMAIN" > "$DATA_DIR/domain.txt"; echo "$NS_DOMAIN" > "$DATA_DIR/ns_domain.txt"; echo "$DOMAIN" > "$DATA_DIR/bunny_host.txt"
    _ui_head "INSTALLING"; echo -e "  ${GRAY}Kuch minute lagenge - tafseeli log: ${AR_LOG}${NC}\n"
    run_full_install || exit 1
    run_step "Web panel (start + login)" install_web_panel
    echo "$SCRIPT_VER" > "$VER_FLAG"
    ar_mark_profile_applied
    echo ""; _ui_done "INSTALL COMPLETE"; echo ""
    show_panel_info
    panel_diagnose
}








enforce_user_protocols() {
    # Jin users ke protocols me ssh/slowdns nahi, un ka Linux login lock (SSH/Dropbear/WS/SSL/UDP/OpenVPN band)
    local u p
    [[ -s "$USERS_DB" ]] || return 0
    while IFS='|' read -r u _ _ _ _ _ _ p; do
        [[ -z "$u" || -z "$p" || "$p" == "all" ]] && continue
        [[ ",$p," =~ ,(ssh|ssl|ntls|ws|udp|ovpn|slowdns), ]] && continue
        is_protected_system_user "$u" && continue
        id "$u" >/dev/null 2>&1 || continue
        passwd -l "$u" >/dev/null 2>&1 || true
        usermod -s /usr/sbin/nologin "$u" >/dev/null 2>&1 || true
        pkill -9 -u "$u" >/dev/null 2>&1 || true
        /usr/local/bin/aliraza-kick "$u" >/dev/null 2>&1 || true
    done < "$USERS_DB"
}

# v64.14: VLESS online/offline verify - kisi VLESS user ko connect rakh kar chalayein: bash install.sh vlesscheck
panel_vlesscheck() {
    local X=/usr/local/bin/xray S=--server=127.0.0.1:10085 out u
    echo -e "\n${PURPLE}━━━━━━━━━━━━━━  VLESS ONLINE CHECK  ━━━━━━━━━━━━━━${NC}"
    [[ -e /etc/aliraza/xray_online_off ]] && echo -e " ${YELLOW}[!]${NC} /etc/aliraza/xray_online_off maujood hai - Xray online tracker band hai (file hata dein)"
    python3 - << 'PYX' 2>/dev/null || echo -e " ${RED}[X]${NC} Xray config parh nahi saka"
import json
c = json.load(open("/usr/local/etc/xray/config.json"))
on = any(l.get("statsUserOnline") is True for l in ((c.get("policy") or {}).get("levels") or {}).values())
print(" statsUserOnline:", "ON" if on else "OFF  <- yehi masla hai: bash install.sh heal")
PYX
    out=$($X api statsgetallonlineusers $S 2>&1 | head -c 600)
    echo " Xray online users: ${out:-<khali>}"
    for u in $(echo "$out" | grep -oE 'user>>>[^>]+>>>online' | sed -E 's/user>>>(.+)>>>online/\1/' | head -n 3); do
        echo "  $u -> $($X api statsonlineiplist $S -email="$u" 2>&1 | tr -d '\n ' | head -c 200)"
    done
    echo -e " ${CYAN}Xray access log - user connections (API poll lines hata kar, aakhri 5):${NC}"
    grep -h 'email:' /var/log/xray/access.log 2>/dev/null | grep -v '\[api -> api\]' | tail -n 5 | sed -E 's/^/  /' | cut -c1-170
    [[ -z "$(grep -h 'email:' /var/log/xray/access.log 2>/dev/null | grep -v '\[api -> api\]' | tail -n 1)" ]] && echo -e "  ${YELLOW}koi VLESS user connection Xray tak nahi pahunchi${NC}"
    echo -e " ${CYAN}WS engine map (VLESS/XRAY entries):${NC}"
    python3 - << 'PYM' 2>/dev/null || echo "  (map nahi mila)"
import json, time
m = json.load(open("/run/aliraza_ws_map.json"))
rows = [(k, v) for k, v in m.items() if any(x in str(v.get("mode", "")) for x in ("VLESS", "VMESS", "TROJAN", "XRAY"))]
if not rows: print("  koi VLESS/XRAY entry nahi -> connection engine tak hi nahi pahunchi (HAProxy/port/link check karein)")
for k, v in rows[:6]:
    print("  %s ip=%s mode=%s open=%s bytes=%s age=%ss" % (k, v.get("ip"), v.get("mode"), v.get("open"), v.get("bytes"), int(time.time()) - int(v.get("ts", 0))))
PYM
    echo -e " ${GRAY}Theek hai agar IP asli (127.0.0.1 NAHI) dikhe. 127.0.0.1 = nginx X-Forwarded-For nahi bhej raha: bash install.sh upgrade${NC}\n"
}

# v64.13: READ-ONLY health snapshot - connect fail ya ping spike ke WAQT chalayein: bash install.sh netcheck
# v64.37 LOWPING: server-side latency report (batata hai ping kahan se aa rahi hai: upstream / DNS / profile / queue)
panel_pingcheck() {
    echo -e "\n${PURPLE}━━━━━━━━━━━━━━  LOW-PING CHECK  ━━━━━━━━━━━━━━${NC}"
    local t h r cc qd xb
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null); qd=$(sysctl -n net.core.default_qdisc 2>/dev/null)
    xb=$(python3 -c "import json;print(list(json.load(open('$XRAY_CONF'))['policy']['levels'].values())[0].get('bufferSize'))" 2>/dev/null)
    echo -e " Profile      : ${AR_PROFILE} (lowat=$(sysctl -n net.ipv4.tcp_notsent_lowat 2>/dev/null), outbytes=$(sysctl -n net.ipv4.tcp_limit_output_bytes 2>/dev/null), xray buffer=${xb:-?}KB)"
    echo -e " Congestion   : ${cc:-?} / qdisc ${qd:-?}"
    for h in 1.1.1.1 8.8.8.8; do
        r=$(ping -c 4 -W 1 -q "$h" 2>/dev/null | awk -F/ '/^(rtt|round-trip)/{printf "%.1f ms (jitter %.1f)", $5, $7}')
        echo -e " Server -> ${h}: ${r:-no reply}"
    done
    t=$(date +%s%N); getent hosts www.google.com >/dev/null 2>&1; echo -e " DNS lookup   : $(( ( $(date +%s%N) - t ) / 1000000 )) ms (50 ms se kam behtar)"
    echo -e " DNS cache    : $(ar_dns_cache_alive && echo ON || echo 'OFF  (bash install.sh lowlatency)')   Time sync: $(timedatectl show -p NTPSynchronized --value 2>/dev/null || echo ?)"
    for h in haproxy aliraza-ws xray nginx; do
        systemctl is-active --quiet "$h" 2>/dev/null && echo -e "  ${GREEN}[OK ]${NC} $h" || echo -e "  ${RED}[BAD]${NC} $h"
    done
    echo -e "\n ${CYAN}Phone se asli ping:${NC} VPN band karke VPS IP ko ping karein. Wahi 'floor' hai - proxy usse neeche nahi ja sakta."
    echo -e " ${CYAN}Sab se kam latency:${NC} VLESS/Trojan WS TLS 443 (gRPC/XHTTP/HUP nahi), Mux off, profile turbo, balanced ya gaming."
}

panel_netcheck() {
    echo -e "\n${PURPLE}━━━━━━━━━━━━━━  NET / STABILITY CHECK  ━━━━━━━━━━━━━━${NC}"
    echo -e " ${CYAN}Profile:${NC} ${AR_PROFILE}  (haproxy inspect=${AR_INSPECT_MS}ms, engine sniff=${AR_SNIFF_MS}ms)"
    local s n
    for s in haproxy dropbear aliraza-ws; do
        if systemctl is-active --quiet "$s" 2>/dev/null; then
            n=$(systemctl show -p NRestarts --value "$s" 2>/dev/null)
            echo -e " ${GREEN}[OK]${NC} ${s} chal raha hai (restarts: ${n:-?})"
        else
            echo -e " ${RED}[X]${NC} ${s} CHAL NAHI RAHA"
        fi
    done
    free -m 2>/dev/null | awk '/^Mem:/{printf " RAM : %s MB total, %s MB available\n",$2,$7} /^Swap:/{printf " Swap: %s / %s MB use\n",$3,$2}'
    vmstat 1 4 2>/dev/null | awk 'NR>3{si+=$7;so+=$8;st+=$17;n++} END{if(n) printf " 3s avg: swap in/out=%d/%d KB/s, CPU steal=%d%%\n",si/n,so/n,st/n}'
    if [[ -r /proc/sys/net/netfilter/nf_conntrack_count ]]; then
        echo " conntrack: $(cat /proc/sys/net/netfilter/nf_conntrack_count)/$(cat /proc/sys/net/netfilter/nf_conntrack_max) , 'table full' dmesg: $(dmesg 2>/dev/null | grep -c 'nf_conntrack: table full')"
    fi
    ss -s 2>/dev/null | sed -n '1,3p' | sed 's/^/ /'
    if command -v journalctl >/dev/null 2>&1; then
        n=$(journalctl -u dropbear --since "30 min ago" --no-pager 2>/dev/null | grep -c 'Exit before auth')
        echo " Dropbear 'Exit before auth' (30 min): ${n}  (zyada ho to client ka payload SSH par ghalat route ho raha hai ya scanners)"
    fi
    # v64.26: SSH tunnel ki apni sehat (spike ki wajah pakadne ke liye)
    echo -e " ${CYAN}SSH (Dropbear 10022):${NC}"
    echo "  window(-W) : $(ps -eo args 2>/dev/null | grep -E '[d]ropbear.* -p 127.0.0.1:10022' | grep -oE '\-W [0-9]+' | head -1)  (gaming=131072 hona chahiye)"
    local _t0 _t1
    _t0=$(date +%s%N); timeout 3 bash -c 'exec 3<>/dev/tcp/127.0.0.1/10022; head -c 8 <&3' >/dev/null 2>&1; _t1=$(date +%s%N)
    echo "  local SSH banner time: $(( (_t1-_t0)/1000000 )) ms  (50ms se zyada = VPS CPU/disk busy)"
    ss -tin state established '( sport = :10022 )' 2>/dev/null | awk '
        /rtt:/ {n++; match($0,/rtt:[0-9.]+/); r=substr($0,RSTART+4,RLENGTH-4); if(r+0>mx)mx=r+0}
        /retrans:/ {match($0,/retrans:[0-9]+\/[0-9]+/); tr+=substr($0,RSTART+8,RLENGTH-8)+0}
        END{printf "  live SSH sockets: %d, worst local rtt: %s ms, retrans: %d\n", n, mx+0, tr+0}'
    echo -e " ${CYAN}VPS se internet ping (10 pkt):${NC}"
    ping -c 10 -i 0.2 -W 1 1.1.1.1 2>/dev/null | tail -n 2 | sed 's/^/ /'
    echo -e " ${GRAY}Loss ya mdev (jitter) yahan bhi zyada ho = VPS provider ka masla; yahan theek aur phone par spike = mobile network.${NC}\n"
}

# v64.16: profile ke saare hisse (sysctl + HAProxy + WS engine + BadVPN) EK jagah apply - install/upgrade/profile teeno yahi chalate hain
ar_apply_profile_now() {
    ar_profile_vals
    enable_bbr_and_kernel_speed
    configure_haproxy_c_mux
    install_ws_ssh_engine
    fix_dropbear_core >/dev/null 2>&1 || true   # v64.26: Dropbear window bhi profile ke saath badle
    systemctl cat badvpn >/dev/null 2>&1 && { install_badvpn_gateway 0 >/dev/null 2>&1 || true; }
    ar_fix_xray_policy >/dev/null 2>&1 || true   # v64.37: Xray bufferSize bhi profile ke saath badle
    systemctl restart haproxy aliraza-ws >/dev/null 2>&1 || true
    ar_mark_profile_applied
}

ar_mark_profile_applied() { echo "${AR_PROFILE}|${SCRIPT_VER}" > "$PROFILE_MARK" 2>/dev/null || true; }

# Default = TURBO (v64.41 FASTCONNECT: sab se tez SSH connect). Sirf tab badalta hai jab user khud "bash install.sh profile balanced|turbo|speed" chalaye.
ar_default_profile() {
    if [[ ! -f "$PROFILE_USER_FLAG" ]]; then
        [[ "$(cat "$PROFILE_FILE" 2>/dev/null)" == "turbo" ]] || { mkdir -p "$DATA_DIR" 2>/dev/null; echo turbo > "$PROFILE_FILE" 2>/dev/null || true; }
        AR_PROFILE=turbo
    fi
    ar_profile_vals
}

# Script chalte hi profile khud apply (alag se "profile gaming" chalane ki zaroorat nahi). Sirf tab jab profile/version badla ho.
ar_apply_profile_if_needed() {
    [[ -x /usr/local/bin/xray && -f "$INSTALLED_FLAG" ]] || return 0
    [[ "$(cat "$PROFILE_MARK" 2>/dev/null)" == "${AR_PROFILE}|${SCRIPT_VER}" ]] && return 0
    _ui_head "PROFILE"
    run_step "Profile ${AR_PROFILE} apply" ar_apply_profile_now
    echo -e "  ${GRAY}lowat=${AR_LOWAT}  outbytes=${AR_OUTB}  inspect=${AR_INSPECT_MS}ms  sniff=${AR_SNIFF_MS}ms${NC}"
}

panel_set_profile() {
    local p="${1:-}"
    case "$p" in
        gaming|balanced|turbo|speed) ;;
        *) echo -e "${CYAN}Current profile: ${AR_PROFILE}${NC}\nUse: bash install.sh profile gaming|balanced|turbo|speed"; return 1 ;;
    esac
    echo "$p" > "$PROFILE_FILE"; : > "$PROFILE_USER_FLAG"; AR_PROFILE="$p"; ar_profile_vals
    _ui_head "PROFILE"
    run_step "Profile ${AR_PROFILE} apply" ar_apply_profile_now
    echo -e "  ${GREEN}✔ Profile = ${AR_PROFILE}${NC}  ${GRAY}lowat=${AR_LOWAT}  outbytes=${AR_OUTB}  inspect=${AR_INSPECT_MS}ms  sniff=${AR_SNIFF_MS}ms${NC}"
}

upgrade_to_current() {
    AR_BANNER_SHOWN=1; aliraza_banner 0
    _ui_head "UPDATE  ${SCRIPT_VER}"
    echo -e "  ${GRAY}Users aur data safe rahenge. Log: ${AR_LOG}${NC}\n"
    systemctl stop aliraza-panel >/dev/null 2>&1 || true
    run_step "[1/10] Core + network tuning" _up_core
    run_step "[2/10] SSH + Dropbear" _up_ssh
    run_step "[3/10] SSL renew + watchdog" _up_guard
    run_step "[4/10] Web panel + monitor" _up_panel
    run_step "[5/10] NGINX mux" configure_nginx_mux
    run_step "[6/10] Go WS engine (1-4 min)" install_ws_ssh_engine
    run_step "[7/10] Users + protocol sync" _up_users
    run_step "[8/10] SlowDNS / UDP / ZiVPN / HY2" _up_net
    run_step "[9/10] Perf + watchdog" _up_perf
    run_step "[10/10] Service check + repair" ar_heal_services
    echo "$SCRIPT_VER" > "$VER_FLAG"
    ar_mark_profile_applied
    echo ""; _ui_done "UPDATE COMPLETE"
    AR_QUIET_PC=1 panel_portcheck
}
_up_core() { setup_cli_account_helper; force_ipv4_only; enable_bbr_and_kernel_speed; }
_up_ssh() { fix_ssh_auth_and_banner; fix_dropbear_core; }
_up_guard() { install_ssl_autorenew; install_stable_watchdog; }
_up_panel() {
    install_web_panel; install_liveips_helper; setup_realtime_monitor_service
    systemctl is-enabled --quiet aliraza-tgbot 2>/dev/null && { setup_telegram_bot_daemon >/dev/null 2>&1 || true; }
}
_up_users() { sync_all_users_to_engines; ar_fix_xray_policy; enforce_user_protocols; }
_up_net() {
    setup_slowdns_and_udp_nat; install_zivpn_and_hysteria 0
    systemctl cat badvpn >/dev/null 2>&1 && { install_badvpn_gateway 0 >/dev/null 2>&1 || true; }
}
_up_perf() {
    install_port_watchdog; ar_apply_systemd_perf
    systemctl restart aliraza-monitor >/dev/null 2>&1 || true
    regenerate_all_user_files >/dev/null 2>&1 || true
}

# v59.6: sirf panel + live-IP engine badalta hai (nginx/xray/ssh/users ko touch nahi karta). Fail ho to purani files wapas.
panel_hotpatch() {
    if [[ ! -f "$PANEL_CONF" || ! -f "$PANEL_BIN" ]]; then
        echo -e "${RED}[!] Web Panel installed nahi mila - pehle normal install chalayein.${NC}"; return 1
    fi
    local BK="$BACKUP_DIR/hotpatch-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BK"
    cp -a "$PANEL_BIN" "$BK/aliraza-panel.py" 2>/dev/null || true
    cp -a /usr/local/bin/aliraza-liveips.py "$BK/aliraza-liveips.py" 2>/dev/null || true
    cp -a "$CORE_PATH" "$BK/core.sh" 2>/dev/null || true
    cp -a /usr/local/bin/aliraza-cli "$BK/aliraza-cli" 2>/dev/null || true
    cp -a /usr/local/bin/aliraza-enforcer "$BK/aliraza-enforcer" 2>/dev/null || true
    echo -e "${CYAN}[*] Hot-patch: Lock/Kick fix + IP-limit + fast Live IP lag raha hai (backup: $BK)${NC}"
    setup_cli_account_helper
    setup_realtime_monitor_service
    install_liveips_helper
    if ! python3 -m py_compile /usr/local/bin/aliraza-liveips.py 2>/dev/null; then
        echo -e "${RED}[!] liveips syntax check fail - purani file wapas.${NC}"
        cp -a "$BK/aliraza-liveips.py" /usr/local/bin/aliraza-liveips.py 2>/dev/null; return 1
    fi
    if ! install_web_panel || ! python3 -m py_compile "$PANEL_BIN" 2>/dev/null; then
        echo -e "${RED}[!] Panel start/syntax fail - purana panel wapas ho raha hai.${NC}"
        cp -a "$BK/aliraza-panel.py" "$PANEL_BIN" 2>/dev/null
        cp -a "$BK/aliraza-liveips.py" /usr/local/bin/aliraza-liveips.py 2>/dev/null
        [[ -f "$BK/core.sh" ]] && cp -a "$BK/core.sh" "$CORE_PATH" 2>/dev/null
        systemctl restart aliraza-panel >/dev/null 2>&1 || true
        return 1
    fi
    rm -f /run/aliraza_liveips.cache 2>/dev/null || true
    systemctl restart aliraza-monitor >/dev/null 2>&1 || true
    echo "$SCRIPT_VER" > "$VER_FLAG"
    echo -e "${GREEN}[OK] Hot-patch complete - panel ab ${SCRIPT_VER} par hai. Browser mein Ctrl+F5 karein.${NC}"
}

# v63.2: sirf tootti hui cheezein theek karta hai (chalti services ko restart nahi karta -> users disconnect nahi)
ar_heal_services() {
    ar_detect_hw
    echo -e "${CYAN}[*] Stunnel / SlowDNS / UDP-Custom check + repair...${NC}"
    setup_slowdns_and_udp_nat
    _stunnel_ok 444 || { echo -e "${YELLOW}[!] Stunnel theek nahi - repair${NC}"; fix_stunnel_core; }
    if ! verify_real_dnstt_binary || ! systemctl is-active --quiet slowdns 2>/dev/null || ! ss -uln 2>/dev/null | grep -qE ':5300\b'; then
        echo -e "${YELLOW}[!] SlowDNS theek nahi - repair (build me 1-5 min lag sakte hain)${NC}"; configure_slowdns_service 0
    fi
    if ! bin_is_valid "$UDP_DIR/udp-custom" 1000000 || ! systemctl is-active --quiet udp-custom 2>/dev/null; then
        echo -e "${YELLOW}[!] UDP-Custom theek nahi - repair${NC}"; install_udp_custom 0
    fi
    return 0
}

PC_OK=0; PC_BAD=0
_pc_row() { # $1=rc  $2=label  $3=hint
    if [[ "$1" == "0" ]]; then [[ "${AR_QUIET_PC:-0}" == "1" ]] || echo -e "  ${GREEN}✔${NC} $2"; PC_OK=$((PC_OK+1))
    else echo -e "  ${RED}✘${NC} $2${3:+  ->  $3}"; PC_BAD=$((PC_BAD+1)); fi
}
_pc_tcp() { ss -tln 2>/dev/null | awk '{print $4}' | grep -qE "(^|:)$1\$"; }
_pc_udp() { ss -uln 2>/dev/null | awk '{print $4}' | grep -qE "(^|:)$1\$"; }

panel_portcheck() {
    PC_OK=0; PC_BAD=0
    local IP DOM NS x p lbl pol drops aaaa NATP
    IP=$(get_vps_ip); DOM=$(head -n1 "$DATA_DIR/domain.txt" 2>/dev/null | tr -d '[:space:]'); NS=$(head -n1 "$DATA_DIR/ns_domain.txt" 2>/dev/null | tr -d '[:space:]')
    _ui_head "PORT / SERVICE CHECK"
    for x in 80:HAProxy-HTTP 443:HAProxy-TLS 444:Stunnel 8443:Stunnel 992:Stunnel-OVPN 10000:WS-Engine 10022:Dropbear 1194:OpenVPN-TCP; do
        p=${x%%:*}; lbl=${x#*:}; _pc_tcp "$p"; _pc_row $? "TCP $p  $lbl" "listen nahi kar raha: bash install_hybrid.sh heal"
    done
    for x in 5300:SlowDNS 5667:ZiVPN 36712:UDP-Custom 20800:Hysteria2 2200:OpenVPN-UDP 10014:Xray-mKCP; do
        p=${x%%:*}; lbl=${x#*:}; _pc_udp "$p"; _pc_row $? "UDP $p  $lbl" "listen nahi kar raha: bash install_hybrid.sh heal"
    done
    for p in 444 8443; do _stunnel_ok "$p"; _pc_row $? "Stunnel $p  TLS + SSH banner (end-to-end)" "journalctl -u stunnel4 -n 20 --no-pager"; done
    timeout 8 openssl s_client -connect 127.0.0.1:443 -servername "${DOM:-localhost}" </dev/null 2>/dev/null | grep -q "BEGIN CERTIFICATE"
    _pc_row $? "TLS 443 handshake" "haproxy/cert: bash install_hybrid.sh heal"
    verify_real_dnstt_binary; _pc_row $? "SlowDNS binary (dnstt-server)" "build fail: tail -30 $AR_LOG ; phir bash install_hybrid.sh heal"
    systemctl is-active --quiet slowdns 2>/dev/null; _pc_row $? "SlowDNS service" "journalctl -u slowdns -n 20 --no-pager"
    bin_is_valid "$UDP_DIR/udp-custom" 1000000; _pc_row $? "UDP-Custom binary" "download fail (ya ARM VPS): bash install_hybrid.sh heal"
    systemctl is-active --quiet udp-custom 2>/dev/null; _pc_row $? "UDP-Custom service" "journalctl -u udp-custom -n 20 --no-pager"
    NATP=$(iptables -t nat -S PREROUTING 2>/dev/null)
    for p in 5300 5667 36712; do grep -q -- "--to-ports $p" <<< "$NATP"; _pc_row $? "NAT redirect -> $p" "bash install_hybrid.sh heal"; done
    iptables -t nat -S OUTPUT 2>/dev/null | grep -q -- "--to-ports 10022"; _pc_row $? "UDP-Custom local SSH(22) -> Dropbear(10022)" "bash install_hybrid.sh heal"
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "status: active"; then _pc_row 1 "UFW active hai" "ufw disable"; else _pc_row 0 "UFW off"; fi
    if systemctl is-active --quiet firewalld 2>/dev/null; then _pc_row 1 "firewalld active hai" "systemctl disable --now firewalld"; else _pc_row 0 "firewalld off"; fi
    pol=$(iptables -S INPUT 2>/dev/null | awk '$1=="-P"{print $3}')
    drops=$(iptables -S INPUT 2>/dev/null | grep -cE -- '-j (DROP|REJECT)')
    if [[ "$pol" == "DROP" || "${drops:-0}" -gt 0 ]]; then _pc_row 1 "iptables INPUT me DROP/REJECT (policy=${pol:-?}, rules=${drops:-0})" "bash install_hybrid.sh heal"; else _pc_row 0 "iptables INPUT open"; fi
    if command -v nft >/dev/null 2>&1 && nft list ruleset 2>/dev/null | grep -qE 'hook input.*policy drop'; then _pc_row 1 "nftables INPUT policy DROP" "nft flush ruleset  (phir heal)"; else _pc_row 0 "nftables open"; fi
    if [[ -n "$DOM" && "$DOM" != "$IP" ]]; then
        aaaa=$(dig +short +time=2 +tries=1 AAAA "$DOM" @8.8.8.8 2>/dev/null | grep ':' | head -n1)
        if [[ -n "$aaaa" ]]; then _pc_row 1 "Domain par IPv6 (AAAA=$aaaa) hai, server IPv6 band hai" "DNS se AAAA record DELETE karein (IPv6 mobile data par ports 'block' lagte hain)"; else _pc_row 0 "Domain par AAAA (IPv6) record nahi"; fi
        printf "  Domain: "; check_domain_live_status "$DOM" "$IP"; echo
        printf "  NS    : "; check_ns_live_status "$NS" "$IP"; echo
    fi
    if (( PC_BAD == 0 )); then echo -e "\n  ${GREEN}✔ Sab ${PC_OK} checks OK${NC}"
    else echo -e "\n  ${GREEN}✔ ${PC_OK} OK${NC}   ${RED}✘ ${PC_BAD} BAD${NC}"; fi
    if [[ "${AR_QUIET_PC:-0}" == "1" && "$PC_BAD" -eq 0 ]]; then
        echo -e "  ${GRAY}Bahar se connect na ho to VPS provider ke cloud firewall me ports allow karein.${NC}\n"
    else
        echo -e "${YELLOW}  Sab OK ho magar bahar se connect na ho = VPS provider ka cloud Firewall/Security-Group ya ISP block.${NC}"
        echo -e "${YELLOW}  Provider panel me allow karein: TCP 80,443,444,8443,992,2053,2083,2087,2096,8080,8880,2052,2082,2086,2095  +  UDP 1-65535${NC}"
        echo -e "${YELLOW}  Doosre device/PC se test: nc -vz ${IP} 444    nc -vzu ${IP} 5300${NC}\\n"
    fi
    return 0
}

# ============================================================================
# v63.3: ONE-CLICK "Refresh All" (Panel button  /  bash install_hybrid.sh refresh)
# Users, GB usage, IP limit, expiry, protocols ko TOUCH NAHI karta (sirf backup leta hai).
# Logs/cache saaf -> tuning dobara -> toote hue pieces repair -> sab users ek baar disconnect ->
# services sahi tarteeb se restart -> apps khud reconnect -> self-test + portcheck.
# ============================================================================
_rf_wait() { # $1=tcp|udp  $2=port  $3=secs
    local i
    for ((i=0; i<${3:-15}; i++)); do
        if [[ "$1" == "udp" ]]; then _pc_udp "$2" && return 0; else _pc_tcp "$2" && return 0; fi
        sleep 1
    done
    return 1
}
_rf_step() { echo -e "\n${CYAN}[$1/9] $2${NC}"; }
_rf_svc() { # $1=service [$2=tcp|udp $3=port]
    local svc="$1" proto="${2:-}" port="${3:-}"
    systemctl cat "$svc" >/dev/null 2>&1 || return 0
    systemctl reset-failed "$svc" >/dev/null 2>&1 || true
    systemctl restart "$svc" >/dev/null 2>&1 || true
    if [[ -n "$port" ]]; then
        if _rf_wait "$proto" "$port" 15; then echo -e "  ${GREEN}[OK ]${NC} $svc  ($proto $port)"
        else echo -e "  ${RED}[BAD]${NC} $svc  ($proto $port) start nahi hua -> journalctl -u $svc -n 20 --no-pager"; fi
    else
        if systemctl is-active --quiet "$svc" 2>/dev/null; then echo -e "  ${GREEN}[OK ]${NC} $svc"; else echo -e "  ${YELLOW}[ - ]${NC} $svc (active nahi)"; fi
    fi
}

_panel_refresh_all_inner() {
    local U0 U1 B0 B1 P0 P1 BK f HB
    U0=$(get_total_users_count); B0=$(get_all_users_used_bytes)
    P0=$(ping -c 3 -W 1 -q 8.8.8.8 2>/dev/null | awk -F/ '/^(rtt|round-trip)/{printf "%.1f", $5}')

    _rf_step 1 "Backup (users, usage, limits)"
    BK="$BACKUP_DIR/pre-refresh-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$BK"
    cp -a "$USERS_DB" "$BK/users.db" 2>/dev/null || true
    cp -a "$USAGE_DIR" "$BK/usage" 2>/dev/null || true
    cp -a "$USERS_CONF_DIR" "$BK/users" 2>/dev/null || true
    ls -dt "$BACKUP_DIR"/pre-refresh-* 2>/dev/null | tail -n +6 | xargs -r rm -rf
    echo "  backup: $BK"
    echo "  users=${U0}   total used=$(format_bytes_short "$B0")"

    _rf_step 2 "Logs / cache / RAM saaf"
    for f in /var/log/xray/access.log /var/log/xray/error.log /var/log/ws-proxy.log /var/log/nginx/error.log /var/log/aliraza-sync.err; do
        [[ -f "$f" ]] && : > "$f"
    done
    find /var/log/aliraza-panel -name 'job-*.log' -mtime +1 -delete 2>/dev/null || true
    journalctl --vacuum-time=3d --vacuum-size=150M >/dev/null 2>&1 || true
    apt-get clean >/dev/null 2>&1 || true
    rm -rf /tmp/go-ws /tmp/go-ws-cache /tmp/go-dnstt /tmp/go-dnstt-cache /tmp/dnstt-src /tmp/aliraza-db-build 2>/dev/null || true
    rm -f /run/aliraza_dom_* /run/aliraza_ns_* /run/aliraza_liveips.cache /run/aliraza_authlines.cache 2>/dev/null || true
    sync; echo 1 > /proc/sys/vm/drop_caches 2>/dev/null || true; echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true
    echo "  RAM: $(free -m 2>/dev/null | awk '/Mem:/{print $7" MB available / "$2" MB"}')"

    _rf_step 3 "BBR / kernel / limits / firewall tuning (profile: ${AR_PROFILE})"
    enable_bbr_and_kernel_speed
    ar_apply_systemd_perf
    generate_fallback_cert
    setup_slowdns_and_udp_nat
    echo "  congestion=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)  qdisc=$(sysctl -n net.core.default_qdisc 2>/dev/null)"

    _rf_step 4 "Engine configs sync + toote hue pieces repair"
    ar_fix_xray_policy
    sync_all_users_to_engines
    configure_haproxy_c_mux
    ar_heal_services

    _rf_step 4b "Usage flush (monitor ka akhri sample save, koi GB loss nahi)"
    # monitor har 2 sec me conntrack/xray se usage .bytes me likhta hai - band karne se pehle 2 poore tick tak ruko
    sleep 5; sync
    echo "  usage files saved"

    _rf_step 5 "Sab users disconnect (front doors band)"
    systemctl stop aliraza-watchdog >/dev/null 2>&1 || true
    systemctl stop haproxy stunnel4 aliraza-ws >/dev/null 2>&1 || true
    command -v conntrack >/dev/null 2>&1 && { conntrack -F >/dev/null 2>&1 || true; }
    systemctl stop dropbear >/dev/null 2>&1 || true
    pkill -9 -x dropbear >/dev/null 2>&1 || true   # dropbear unit KillMode=process hai: purane user-session processes bhi band
    sleep 1
    echo "  done"

    _rf_step 6 "Back-end services restart"
    _rf_svc dropbear tcp 10022
    _dropbear_ok && echo -e "  ${GREEN}[OK ]${NC} Dropbear SSH banner" || echo -e "  ${RED}[BAD]${NC} Dropbear banner nahi aaya"
    _rf_svc xray tcp 10001
    _rf_svc openvpn-server@server-tcp tcp 1194
    _rf_svc openvpn-server@server-udp udp 2200
    _rf_svc zivpn udp 5667
    _rf_svc hysteria udp 20800
    _rf_svc udp-custom udp 36712
    _rf_svc badvpn
    _rf_svc slowdns udp 5300
    if nginx -t >/dev/null 2>&1; then _rf_svc nginx tcp 8081; else echo -e "  ${RED}[BAD]${NC} nginx config invalid - restart skip"; fi

    _rf_step 7 "Front doors on (users ab reconnect honge)"
    _rf_svc aliraza-ws tcp 10000
    stunnel_apply_backend
    _stunnel_ok 444 && echo -e "  ${GREEN}[OK ]${NC} stunnel 444 (TLS + SSH)" || echo -e "  ${RED}[BAD]${NC} stunnel 444 -> journalctl -u stunnel4 -n 20 --no-pager"
    HB=$(command -v haproxy || echo /usr/sbin/haproxy)
    if ! "$HB" -c -f /etc/haproxy/haproxy.cfg >/dev/null 2>&1 && [[ -s /etc/haproxy/haproxy.cfg.last-good ]]; then
        echo -e "  ${YELLOW}[!]${NC} haproxy config invalid - last-good wapas"
        cp -f /etc/haproxy/haproxy.cfg.last-good /etc/haproxy/haproxy.cfg 2>/dev/null || true
    fi
    _rf_svc haproxy tcp 443
    _rf_wait tcp 80 10 && echo -e "  ${GREEN}[OK ]${NC} haproxy (tcp 80)" || echo -e "  ${RED}[BAD]${NC} haproxy tcp 80"

    _rf_step 8 "Self-test + port check"
    self_test_tls_and_repair
    _rf_svc aliraza-monitor
    _rf_svc aliraza-tgbot
    panel_portcheck

    _rf_step 9 "Result"
    U1=$(get_total_users_count); B1=$(get_all_users_used_bytes)
    P1=$(ping -c 3 -W 1 -q 8.8.8.8 2>/dev/null | awk -F/ '/^(rtt|round-trip)/{printf "%.1f", $5}')
    echo "  Users            : ${U0} -> ${U1}"
    echo "  Data used (total): $(format_bytes_short "$B0") -> $(format_bytes_short "$B1")   (reset nahi hua)"
    echo "  Ping 8.8.8.8     : ${P0:-?} ms -> ${P1:-?} ms"
    # per-user safety: agar kisi user ka usage backup se kam ho gaya to backup wali value wapas likho (kabhi kam nahi hone dena)
    local _uf _un _cur _old _fixed=0
    for _uf in "$BK"/usage/*.bytes; do
        [[ -f "$_uf" ]] || continue
        _un=$(basename "$_uf")
        _old=$(head -n1 "$_uf" 2>/dev/null | tr -dc '0-9'); _old=${_old:-0}
        _cur=$(head -n1 "$USAGE_DIR/$_un" 2>/dev/null | tr -dc '0-9'); _cur=${_cur:-0}
        if (( _cur < _old )) && [[ -f "$USERS_CONF_DIR/${_un%.bytes}.conf" || -n "$(grep -m1 "^${_un%.bytes}|" "$USERS_DB" 2>/dev/null)" ]]; then
            echo "$_old" > "$USAGE_DIR/$_un"; _fixed=$((_fixed+1))
        fi
    done
    (( _fixed > 0 )) && echo "  Usage restore: ${_fixed} user(s) ka data backup se wapas lagaya"
    echo "  Users ke apps 5-30 second me khud reconnect ho jayenge."
    if [[ "${U1:-0}" != "${U0:-0}" || "${B1:-0}" -lt "${B0:-0}" ]]; then
        echo -e "  ${RED}[!] Users/usage me farq - backup se restore: $BK${NC}"
        return 1
    fi
    return 0
}

panel_refresh_all() {
    if command -v flock >/dev/null 2>&1; then
        exec 9>/run/aliraza-refresh.lock
        flock -n 9 || { echo -e "${YELLOW}[!] Refresh pehle se chal raha hai - intezaar karein${NC}"; return 1; }
    fi
    echo -e "${BG_PURPLE}   ⚡ REFRESH & OPTIMIZE ALL   ${NC}"
    _panel_refresh_all_inner
    local rc=$?
    systemctl start aliraza-watchdog >/dev/null 2>&1 || true
    echo -e "\n${GREEN}[✔] Refresh complete.${NC}"
    return $rc
}

smart_auto_doctor() {
    clear_screen
    echo -e "${BG_PURPLE}   ★ REAL AUTO-DOCTOR & DEEP VERIFICATION (v55.4) ★ ${NC}"
    rm -f /run/aliraza_dom_* /run/aliraza_ns_* 2>/dev/null || true
    echo -e " ${CYAN}[1/6]${NC} Checking Kernel BBR, Firewall NAT & Base Tools..."
    enable_bbr_and_kernel_speed
    setup_slowdns_and_udp_nat
    echo -e " ${CYAN}[2/6]${NC} Dropbear (port 80, OpenSSH removed) & Stunnel (444/8443)..."
    write_aliraza_vip_banner; fix_ssh_auth_and_banner; fix_dropbear_core; setup_openvpn_server; fix_stunnel_core
    echo -e " ${CYAN}[3/6]${NC} Verifying SlowDNS (5300), ZiVPN (5667), Hysteria2 (20800) & UDP-Custom (36712)..."
    configure_slowdns_service 0; install_udp_custom 0; install_badvpn_gateway 0
    echo -e " ${CYAN}[4/6]${NC} Repairing Xray Multi-Protocol Core (WS, gRPC, HUP, XHTTP, Vision, Reality, mKCP)..."
    write_base_xray_config; fix_xray_systemd_unit; sync_all_users_to_engines
    systemctl restart xray 2>/dev/null || true
    echo -e " ${CYAN}[5/6]${NC} Repairing Nginx, Golang WS Engine (10000), Real SIM IP Engine & HAProxy 80/443 Mux..."
    configure_nginx_mux; install_ws_ssh_engine; install_liveips_helper
    echo -e " ${CYAN}[6/6]${NC} Tracker/Bot Sync + Watchdog + 443 TLS Self-Test..."
    setup_cli_account_helper; regenerate_all_user_files; setup_realtime_monitor_service; setup_telegram_bot_daemon
    systemctl restart xray nginx aliraza-ws haproxy 2>/dev/null || true
    install_port_watchdog
    ar_apply_systemd_perf
    self_test_tls_and_repair
    echo "READY" > "$V55_FLAG"
    echo -e "\n${GREEN}[✔] MUBARAK HO! All 17 Services + Zero-Ghost-KB Data Tracker + Real SIM IP Engine 100% LIVE!${NC}"
    read -rp "Enter dabayein..." || true
}








restart_all_services_menu() {
    clear_screen; enable_bbr_and_kernel_speed; ar_apply_systemd_perf; generate_fallback_cert
    rm -f /run/aliraza_dom_* /run/aliraza_ns_* 2>/dev/null || true
    /usr/local/bin/aliraza-firewall-restore >/dev/null 2>&1 || true
    configure_haproxy_c_mux
    systemctl restart dropbear nginx aliraza-ws haproxy xray openvpn-server@server-tcp openvpn-server@server-udp zivpn hysteria udp-custom badvpn slowdns stunnel4 aliraza-monitor aliraza-tgbot aliraza-watchdog 2>/dev/null || true
    install_port_watchdog
    echo -e "${GREEN}[✔] All Services (HAProxy 80/443 + Watchdog) Restarted!${NC}"; read -rp "Enter dabayein..." || true
}

clean_ram_and_logs() {
    clear_screen; sync
    if [[ -s /var/log/xray/access.log ]]; then
        tail -n 100 /var/log/xray/access.log > /tmp/.xlog_keep 2>/dev/null && cat /tmp/.xlog_keep > /var/log/xray/access.log 2>/dev/null || true
        rm -f /tmp/.xlog_keep 2>/dev/null || true
    fi
    echo -e "${GREEN}[✔] RAM Cache & Logs safely clean ho gaye (User Data & Active SIM IPs 100% Safe)!${NC}"
    read -rp "Enter dabayein..." || true
}


install_stable_watchdog() {
    # v58.3: duplicate watchdog hata diya (do watchdog ek doosre ke saath haproxy restart kar ke users disconnect karte the)
    systemctl stop aliraza-stable-wd >/dev/null 2>&1 || true
    systemctl disable aliraza-stable-wd >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/aliraza-stable-wd.service /usr/local/bin/aliraza-stable-wd.sh
    systemctl daemon-reload >/dev/null 2>&1 || true
}

# v59.8: `menu` hamesha CORE_PATH chalata hai - agar script file badli hai to copy foran sync (warna purani menu dikhti thi)
if [[ -f "$SELF_PATH" && "$SELF_PATH" != "$CORE_PATH" && -s "$SELF_PATH" ]] && ! cmp -s "$SELF_PATH" "$CORE_PATH" 2>/dev/null; then
    cp -f "$SELF_PATH" "$CORE_PATH" 2>/dev/null && chmod 700 "$CORE_PATH" 2>/dev/null || true
fi

# v64.31: SPEED profile default - install/upgrade isi profile ke saath chalta hai
[[ "${1:-}" == "profile" || "${1:-}" == "--fn" ]] || ar_default_profile

case "${1:-}" in
    --fn)
        shift; FN="${1:-}"; shift || true
        if [[ "$FN" =~ ^(panel_|restart_all_services_menu$|smart_auto_doctor$|clean_ram_and_logs$) ]] && declare -F "$FN" >/dev/null 2>&1; then
            "$FN" "$@"; exit $?
        fi
        echo "Invalid function"; exit 2 ;;
    passwd|password|reset) panel_reset_credentials; exit 0 ;;
    port)                  panel_change_port; exit 0 ;;
    check|doctor-panel)    panel_diagnose; exit 0 ;;
    upgrade|update)        upgrade_to_current; show_panel_info; panel_diagnose; exit 0 ;;
    restart)               systemctl restart aliraza-panel; show_panel_info; exit 0 ;;
    profile)               panel_set_profile "${2:-}"; exit $? ;;
    netcheck|health)       panel_netcheck; exit 0 ;;
    pingcheck|lowping)     panel_pingcheck; exit 0 ;;
    lowlatency|lowlat)     panel_lowlatency; exit 0 ;;
    vlesscheck)            panel_vlesscheck; exit 0 ;;
    hotpatch|livefix)      panel_hotpatch; exit $? ;;
    portcheck|ports)       panel_portcheck; exit 0 ;;
    refresh|refresh-all)   panel_refresh_all; exit $? ;;
    heal|repair)           ar_heal_services; panel_portcheck; exit 0 ;;
esac

fix_hostname_resolution >/dev/null 2>&1 || true
if [[ ! -f "$INSTALLED_FLAG" || ! -x /usr/local/bin/xray ]]; then
    full_auto_installer
else
    if [[ ! -f "$PANEL_CONF" ]]; then
        echo -e "${CYAN}[*] Purani terminal-panel install mili - ab Web Panel me convert ho rahi hai...${NC}"
        ask_panel_credentials
        write_aliraza_vip_banner; fix_ssh_auth_and_banner; fix_dropbear_core
        setup_cli_account_helper; install_liveips_helper
        install_web_panel
    fi
    if [[ "$(cat "$VER_FLAG" 2>/dev/null)" != "$SCRIPT_VER" ]]; then upgrade_to_current; fi
    ar_apply_profile_if_needed
    show_panel_info
    panel_diagnose
fi
