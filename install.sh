#!/usr/bin/env bash
# ======================================================================
#   ASTROCLOUD  —  Pterodactyl Panel + Wings
#   Guided installer. Asks for every value first (FQDN, timezone,
#   admin account, database), then installs the panel automatically
#   with those answers — nothing to retype inside the installer.
#
#   Run as root:   sudo bash install.sh
#   Switches:      ASTRO_ANIM=0    turn off animations
#                  ASTRO_DRYRUN=1  show the settings, install nothing
#
#   Supported: Debian 12 · Debian 13 · Ubuntu 22.04 · Ubuntu 24.04
# ======================================================================
set -o pipefail

# ---------------------------------------------------------------------
#  Palette / animation switches
# ---------------------------------------------------------------------
IS_TTY=0
[[ -t 0 && -t 1 ]] && IS_TTY=1

C_RESET=''; C_DIM=''; C_BOLD=''; C_CY=''; C_MG=''; C_GR=''; C_RD=''; C_YL=''; C_BL=''
if [[ $IS_TTY -eq 1 ]]; then
  C_RESET=$'\033[0m'
  C_DIM=$'\033[2;37m'
  C_BOLD=$'\033[1m'
  C_CY=$'\033[38;5;51m'
  C_MG=$'\033[38;5;201m'
  C_GR=$'\033[38;5;46m'
  C_RD=$'\033[38;5;196m'
  C_YL=$'\033[38;5;220m'
  C_BL=$'\033[38;5;45m'
fi

ANIM=0
case "${ASTRO_ANIM:-auto}" in
  1) ANIM=1 ;;
  0) ANIM=0 ;;
  *) [[ $IS_TTY -eq 1 ]] && ANIM=1 ;;
esac

DRYRUN=0
[[ ${ASTRO_DRYRUN:-0} == 1 ]] && DRYRUN=1

# ---------------------------------------------------------------------
#  Fixed values
# ---------------------------------------------------------------------
TOTAL_STEPS=5
REPO_BASE='https://raw.githubusercontent.com/pterodactyl-installer/pterodactyl-installer'
WINGS_SERVICE='/etc/systemd/system/wings.service'
PANEL_CONFIG='/etc/pterodactyl/config.yml'
PANEL_DIR='/var/www/pterodactyl'
PANEL_LOG='/var/log/astrocloud-panel-install.log'
WINGS_LOG='/var/log/astrocloud-wings-install.log'

# Collected answers
CFG_FQDN=''
CFG_TZ='UTC'
CFG_EMAIL=''
CFG_ADMIN_EMAIL=''
CFG_ADMIN_USER='admin'
CFG_ADMIN_PASS=''
CFG_DB_NAME='panel'
CFG_DB_USER='pterodactyl'
CFG_DB_PASS=''
CFG_UFW='true'
CFG_LE='false'
CFG_TELEM='false'
CFG_WINGS_HOST=''

DOS=()
DONT=()
DSKIP=()
START_ALL=$SECONDS

# ---------------------------------------------------------------------
#  Output helpers
# ---------------------------------------------------------------------
hr() {
  printf '  %s%s%s\n' "$C_DIM" "──────────────────────────────────────────────────────────────────────" "$C_RESET"
}

say()  { printf '  %s\n' "$*"; }
dim()  { printf '  %s%s%s\n' "$C_DIM" "$*" "$C_RESET"; }
okl()  { printf '  %s✔ %s%s\n' "$C_GR" "$*" "$C_RESET"; }
badl() { printf '  %s✘ %s%s\n' "$C_RD" "$*" "$C_RESET"; }
warn() { printf '  %s! %s%s\n' "$C_YL" "$*" "$C_RESET"; }

kv() { # kv "Label" "Value"
  printf '      %s%-18s%s %s%s%s\n' "$C_DIM" "$1" "$C_RESET" "$C_BL" "$2" "$C_RESET"
}

banner() {
  local lines=(
    '       ___         __             ________                __'
    '      /   |  _____/ /__________  / ____/ /___  __  ______/ /'
    '     / /| | / ___/ __/ ___/ __ \/ /   / / __ \/ / / / __  / '
    '    / ___ |(__  ) /_/ /  / /_/ / /___/ / /_/ / /_/ / /_/ /  '
    '   /_/  |_/____/\__/_/   \____/\____/_/\____/\__,_/\__,_/   '
  )
  local shading=( $'\033[38;5;201m' $'\033[38;5;171m' $'\033[38;5;141m' $'\033[38;5;111m' $'\033[38;5;51m' )
  local i
  printf '\n'
  for i in "${!lines[@]}"; do
    printf '%s%s%s\n' "${shading[$i]}" "${lines[$i]}" "$C_RESET"
    [[ $ANIM -eq 1 ]] && sleep 0.055
  done
  printf '\n  %s%sPTERODACTYL PANEL + WINGS%s %s·%s %s%s%s\n' \
    "$C_BOLD" "$C_MG" "$C_RESET" "$C_DIM" "$C_RESET" "$C_CY" "guided installer by AstroCloud" "$C_RESET"
  hr
  dim "You answer everything first. Nothing is installed until you confirm."
  printf '\n'
}

step_header() { # step_header N "TITLE"
  printf '\n'
  printf '  %s▸ STEP %s/%s%s %s%s%s\n' \
    "$C_CY" "$1" "$TOTAL_STEPS" "$C_RESET" "$C_BOLD" "$2" "$C_RESET"
  hr
}

# ---------------------------------------------------------------------
#  Prompt helpers
# ---------------------------------------------------------------------
ask_yn() { # ask_yn "question" [y|n]  -> 0 yes / 1 no
  local prompt=$1 default=${2:-n} hint ans
  [[ $default == y ]] && hint='[Y/n]' || hint='[y/N]'
  while :; do
    printf '  %s?%s %s %s%s%s ' \
      "$C_MG" "$C_RESET" "$prompt" "$C_DIM" "$hint" "$C_RESET"
    read -r ans || { printf '\n'; return 1; }
    ans=${ans:-$default}
    case "${ans,,}" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *)     warn "Please answer y or n." ;;
    esac
  done
}

ask_value() { # ask_value "question" ["default"] -> answer on stdout
  local prompt=$1 default=${2:-} ans
  while :; do
    if [[ -n $default ]]; then
      printf '  %s?%s %s %s[%s]%s ' \
        "$C_MG" "$C_RESET" "$prompt" "$C_DIM" "$default" "$C_RESET" >&2
    else
      printf '  %s?%s %s ' "$C_MG" "$C_RESET" "$prompt" >&2
    fi
    read -r ans || return 1
    ans=${ans:-$default}
    if [[ -n $ans ]]; then
      printf '%s' "$ans"
      return 0
    fi
    warn "This one is required — type a value and press Enter." >&2
  done
}

ask_secret() { # ask_secret "question" -> answer on stdout, not echoed
  local prompt=$1 ans
  printf '  %s?%s %s %s(hidden)%s ' \
    "$C_MG" "$C_RESET" "$prompt" "$C_DIM" "$C_RESET" >&2
  if ! IFS= read -r -s ans; then
    printf '\n' >&2
    return 1
  fi
  printf '\n' >&2
  printf '%s' "$ans"
}

# ---------------------------------------------------------------------
#  Validators (mirror the installer's own rules)
# ---------------------------------------------------------------------
valid_host() {
  local h=$1
  [[ $h == *.* && $h =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$ ]]
}

valid_email() {
  [[ $1 =~ ^[A-Za-z0-9_+-]+(\.[A-Za-z0-9_+-]+)*@([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$ ]]
}

valid_tz() {
  [[ $1 == 'UTC' || -e "/usr/share/zoneinfo/$1" ]]
}

valid_db_id() {
  [[ $1 =~ ^[A-Za-z0-9_]{1,64}$ ]]
}

valid_db_pass() {
  [[ -n $1 && $1 != *"'"* && $1 != *'"'* && $1 != *\\* && $1 != *'$'* && ! $1 =~ [[:cntrl:]] ]]
}

valid_admin_user() {
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9_.-]+[A-Za-z0-9]$ && ${#1} -le 191 ]]
}

valid_admin_pass() {
  [[ ${#1} -ge 8 && ! $1 =~ [[:cntrl:]] && $1 =~ [^[:space:]] ]]
}

gen_db_pass() {
  local p=''
  while [[ ${#p} -lt 32 ]]; do
    p+=$(head -c 512 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')
  done
  printf '%s' "${p:0:32}"
}

# ---------------------------------------------------------------------
#  OS compatibility check
# ---------------------------------------------------------------------
check_os() {
  if [[ ! -f /etc/os-release ]]; then
    badl "Cannot detect the operating system (/etc/os-release missing)."
    exit 1
  fi

  # shellcheck source=/dev/null
  source /etc/os-release

  local os_id="${ID:-}"
  local os_ver="${VERSION_ID:-}"

  case "$os_id" in
    debian)
      case "$os_ver" in
        12|13) ;;
        *)
          badl "Debian $os_ver is not supported."
          say "Supported: Debian 12 (Bookworm), Debian 13 (Trixie)"
          exit 1
          ;;
      esac
      ;;
    ubuntu)
      case "$os_ver" in
        22.04|24.04) ;;
        *)
          badl "Ubuntu $os_ver is not supported."
          say "Supported: Ubuntu 22.04 LTS, Ubuntu 24.04 LTS"
          exit 1
          ;;
      esac
      ;;
    *)
      badl "Unsupported operating system: ${PRETTY_NAME:-$os_id}"
      say "Supported: Debian 12, Debian 13, Ubuntu 22.04, Ubuntu 24.04"
      exit 1
      ;;
  esac

  okl "Operating system: ${PRETTY_NAME:-$os_id $os_ver}"
}

check_root() {
  if [[ $EUID -ne 0 ]]; then
    badl "This installer must be run as root."
    say "Re-run with:  sudo bash install.sh"
    exit 1
  fi
}

# ---------------------------------------------------------------------
#  CONFIGURATION WIZARD — everything is asked here, up front
# ---------------------------------------------------------------------
wizard() {
  printf '\n'
  printf '  %s%sCONFIGURATION%s %s·%s %sanswer once, the installer gets it automatically%s\n' \
    "$C_BOLD" "$C_MG" "$C_RESET" "$C_DIM" "$C_RESET" "$C_DIM" "$C_RESET"
  hr

  # --- panel domain ---
  local v
  while :; do
    v=$(ask_value "Panel domain / FQDN (e.g. panel.yourdomain.com)") || exit 1
    if valid_host "$v"; then CFG_FQDN=$v; break; fi
    warn "Not a valid domain. Use hostname form only, e.g. panel.example.com (no http://)."
  done
  local base=${CFG_FQDN#*.}

  # --- timezone ---
  while :; do
    v=$(ask_value "Timezone (PHP name, e.g. UTC, Asia/Kolkata, Europe/London)" "UTC") || exit 1
    if valid_tz "$v"; then CFG_TZ=$v; break; fi
    warn "Unknown timezone. Try UTC, Asia/Kolkata, Europe/London, America/New_York…"
  done

  # --- contact email ---
  while :; do
    v=$(ask_value "Contact email (used for the panel + certificates)") || exit 1
    if valid_email "$v"; then CFG_EMAIL=$v; break; fi
    warn "That isn't a valid email address."
  done

  # --- admin account ---
  printf '\n'
  dim "Admin account (the login you will use on the panel):"
  while :; do
    v=$(ask_value "Admin email" "$CFG_EMAIL") || exit 1
    if valid_email "$v"; then CFG_ADMIN_EMAIL=$v; break; fi
    warn "That isn't a valid email address."
  done
  while :; do
    v=$(ask_value "Admin username" "admin") || exit 1
    if valid_admin_user "$v"; then CFG_ADMIN_USER=$v; break; fi
    warn "3–191 characters; letters, numbers, dot, dash, underscore; must start and end with a letter or number."
  done
  local p1 p2
  while :; do
    p1=$(ask_secret "Admin password (min 8 characters)") || exit 1
    if ! valid_admin_pass "$p1"; then
      warn "At least 8 characters, and not blank/spaces only."
      continue
    fi
    p2=$(ask_secret "Repeat admin password") || exit 1
    if [[ $p1 == "$p2" ]]; then CFG_ADMIN_PASS=$p1; break; fi
    warn "The two passwords did not match — try again."
  done

  # --- database ---
  printf '\n'
  dim "Panel database (created for you — you don't need one first):"
  while :; do
    v=$(ask_value "Database name" "panel") || exit 1
    if valid_db_id "$v"; then CFG_DB_NAME=$v; break; fi
    warn "Letters, numbers and underscore only (max 64)."
  done
  while :; do
    v=$(ask_value "Database username" "pterodactyl") || exit 1
    if valid_db_id "$v"; then CFG_DB_USER=$v; break; fi
    warn "Letters, numbers and underscore only (max 64)."
  done
  while :; do
    v=$(ask_secret "Database password (leave empty to auto-generate)") || exit 1
    if [[ -z $v ]]; then
      CFG_DB_PASS=$(gen_db_pass)
      okl "Generated a 32-character database password."
      break
    fi
    if valid_db_pass "$v"; then CFG_DB_PASS=$v; break; fi
    warn "No single/double quotes, backslashes or \$ signs; cannot be blank."
  done

  # --- options ---
  printf '\n'
  if ask_yn "Set up UFW firewall (opens 22, 80, 443, 8080)?" y; then CFG_UFW='true'; else CFG_UFW='false'; fi
  if ask_yn "Configure HTTPS with Let's Encrypt? (not needed behind a Cloudflare tunnel)" n; then
    CFG_LE='true'
  else
    CFG_LE='false'
  fi
  if ask_yn "Send anonymous telemetry to the Pterodactyl project?" n; then CFG_TELEM='true'; else CFG_TELEM='false'; fi

  # --- wings public hostname ---
  printf '\n'
  while :; do
    v=$(ask_value "Wings public hostname for the Cloudflare tunnel" "wings.${base}") || exit 1
    if valid_host "$v"; then CFG_WINGS_HOST=$v; break; fi
    warn "Not a valid hostname, e.g. wings.${base}"
  done

  show_config
}

show_config() {
  printf '\n'
  hr
  printf '  %s%sREVIEW%s\n\n' "$C_BOLD" "$C_CY" "$C_RESET"
  kv "Panel domain"     "$CFG_FQDN"
  kv "Timezone"         "$CFG_TZ"
  kv "Contact email"    "$CFG_EMAIL"
  kv "Admin email"      "$CFG_ADMIN_EMAIL"
  kv "Admin username"   "$CFG_ADMIN_USER"
  kv "Admin password"   "$(printf '%*s' "${#CFG_ADMIN_PASS}" '' | tr ' ' '*') (${#CFG_ADMIN_PASS} chars)"
  kv "Database name"    "$CFG_DB_NAME"
  kv "Database user"    "$CFG_DB_USER"
  kv "DB password"      "(hidden, ${#CFG_DB_PASS} chars)"
  kv "Firewall (UFW)"   "$CFG_UFW"
  kv "Let's Encrypt"    "$CFG_LE"
  kv "Telemetry"        "$CFG_TELEM"
  kv "Wings hostname"   "$CFG_WINGS_HOST"
  printf '\n'
  hr
  if ! ask_yn "Use these settings and start the install?" y; then
    dim "Nothing was changed. Bye."
    exit 0
  fi
  if [[ $DRYRUN -eq 1 ]]; then
    printf '\n'
    warn "ASTRO_DRYRUN=1 — settings accepted, nothing will be installed."
  fi
}

# ---------------------------------------------------------------------
#  STEP 1 — Panel installation (unattended, uses the answers above)
# ---------------------------------------------------------------------
panel_install() {
  if [[ $DRYRUN -eq 1 ]]; then
    say "Dry run — would install the panel with:"
    kv "FQDN"          "$CFG_FQDN"
    kv "timezone"      "$CFG_TZ"
    kv "MYSQL_DB"      "$CFG_DB_NAME"
    kv "MYSQL_USER"    "$CFG_DB_USER"
    kv "email"         "$CFG_EMAIL"
    kv "user_email"    "$CFG_ADMIN_EMAIL"
    kv "user_username" "$CFG_ADMIN_USER"
    kv "firewall"      "$CFG_UFW"
    kv "letsencrypt"   "$CFG_LE"
    return 0
  fi

  dim "Fetching installer metadata from GitHub…"
  local installer_sh tag
  if ! installer_sh=$(curl -fsSL "${REPO_BASE}/master/install.sh"); then
    badl "Cannot reach the installer host (raw.githubusercontent.com)."
    badl "Check your internet connection and try again."
    return 1
  fi
  tag=$(printf '%s' "$installer_sh" | sed -n 's/^export GITHUB_SOURCE="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' | head -n1)
  [[ -n $tag ]] || tag='master'
  dim "Installer version tag: $tag"

  export GITHUB_BASE_URL="$REPO_BASE"
  export GITHUB_SOURCE="$tag"
  export GITHUB_URL="${GITHUB_BASE_URL}/${GITHUB_SOURCE}"
  export SCRIPT_RELEASE="$tag"

  dim "Downloading installer library…"
  if ! curl -fsSL -o /tmp/lib.sh "${REPO_BASE}/master/lib/lib.sh"; then
    badl "Could not download the installer library."
    return 1
  fi

  dim "Downloading panel installer…"
  if ! curl -fsSL -o /tmp/astrocloud-panel-installer.sh "${GITHUB_URL}/installers/panel.sh"; then
    badl "Could not download the panel installer."
    rm -f /tmp/lib.sh
    return 1
  fi

  # Verify the downloaded script is non-empty bash
  if ! bash -n /tmp/astrocloud-panel-installer.sh 2>/dev/null; then
    badl "Downloaded panel installer failed syntax check — aborting."
    rm -f /tmp/lib.sh /tmp/astrocloud-panel-installer.sh
    return 1
  fi

  # Pass every answer to the installer through its own environment variables
  export FQDN="$CFG_FQDN"
  export timezone="$CFG_TZ"
  export telemetry="$CFG_TELEM"
  export MYSQL_DB="$CFG_DB_NAME"
  export MYSQL_USER="$CFG_DB_USER"
  export MYSQL_PASSWORD="$CFG_DB_PASS"
  export email="$CFG_EMAIL"
  export user_email="$CFG_ADMIN_EMAIL"
  export user_username="$CFG_ADMIN_USER"
  export user_firstname="$CFG_ADMIN_USER"
  export user_lastname="$CFG_ADMIN_USER"
  export user_password="$CFG_ADMIN_PASS"
  export CONFIGURE_FIREWALL="$CFG_UFW"
  export CONFIGURE_LETSENCRYPT="$CFG_LE"
  export ASSUME_SSL='false'
  export PANEL_MAJOR_VERSION='1'

  printf '\n'
  dim "Installing panel — this takes several minutes."
  dim "Full log: $PANEL_LOG"
  printf '\n'

  mkdir -p "$(dirname "$PANEL_LOG")"
  bash -e -o pipefail /tmp/astrocloud-panel-installer.sh 2>&1 | tee -a "$PANEL_LOG"
  local rc=${PIPESTATUS[0]}

  rm -f /tmp/astrocloud-panel-installer.sh /tmp/lib.sh

  if [[ $rc -ne 0 ]]; then
    badl "Panel installer exited with code $rc."
    badl "Review the log at $PANEL_LOG for details."
    return 1
  fi

  return 0
}

step_panel() {
  step_header 1 "PANEL INSTALLATION"

  if [[ -d $PANEL_DIR ]]; then
    warn "A panel installation already exists at $PANEL_DIR."
    if ask_yn "Skip reinstalling and continue with the rest of the guide?" y; then
      DSKIP+=("Panel installation (directory exists, skipped)")
      return 0
    fi
    warn "Proceeding may overwrite the existing installation."
    if ! ask_yn "Are you sure you want to reinstall the panel?" n; then
      DSKIP+=("Panel installation (user cancelled)")
      return 0
    fi
  fi

  say "The following values will be passed to the panel installer:"
  kv "Domain"     "$CFG_FQDN"
  kv "Admin"      "$CFG_ADMIN_USER <$CFG_ADMIN_EMAIL>"
  kv "Database"   "$CFG_DB_NAME / $CFG_DB_USER"
  kv "Timezone"   "$CFG_TZ"
  kv "Firewall"   "$CFG_UFW"
  kv "SSL/LE"     "$CFG_LE"
  printf '\n'

  if ! ask_yn "Install the panel now?" y; then
    DSKIP+=("Panel installation (skipped by user)")
    dim "Skipped."
    return 0
  fi

  if panel_install; then
    okl "Panel installer finished successfully."
    DOS+=("Panel installation")
  else
    badl "Panel installer failed — see $PANEL_LOG"
    DONT+=("Panel installation")
    printf '\n'
    if ! ask_yn "The panel failed. Continue with the remaining steps anyway?" n; then
      badl "Aborting at user request."
      exit 1
    fi
  fi
}

# ---------------------------------------------------------------------
#  STEP 2 — Panel tunnel
# ---------------------------------------------------------------------
step_panel_tunnel() {
  step_header 2 "PANEL TUNNEL (Cloudflare Zero Trust)"

  local sub rest
  sub=${CFG_FQDN%%.*}
  rest=${CFG_FQDN#*.}

  printf '\n'
  say "In the Cloudflare dashboard:"
  say "  Zero Trust → Networks → Tunnels → <your tunnel> → Public Hostnames → Add"
  printf '\n'
  kv "Subdomain" "$sub"
  kv "Domain"    "$rest"
  kv "Type"      "HTTP"
  kv "URL"       "localhost:80"
  printf '\n'
  dim "No TLS override is needed for the HTTP panel route."
  printf '\n'

  if ! ask_yn "Have you created this public hostname in Cloudflare?" n; then
    dim "Create it in the Cloudflare dashboard, then re-run this step."
    DSKIP+=("Panel tunnel (not configured yet)")
    return 0
  fi

  printf '\n'
  if ask_yn "Does https://$CFG_FQDN load the panel login page?" y; then
    DOS+=("Panel tunnel")
    okl "Panel tunnel — confirmed working."
  else
    DONT+=("Panel tunnel")
    badl "Panel tunnel — not working yet."
    warn "Check: Cloudflare tunnel is running, the daemon is active, and nginx/caddy is listening on port 80."
  fi
}

# ---------------------------------------------------------------------
#  STEP 3 — Wings tunnel
# ---------------------------------------------------------------------
step_wings_tunnel() {
  step_header 3 "WINGS TUNNEL (Cloudflare Zero Trust)"

  local wsub wrest
  wsub=${CFG_WINGS_HOST%%.*}
  wrest=${CFG_WINGS_HOST#*.}

  printf '\n'
  say "Add another Public Hostname in the same Cloudflare tunnel:"
  printf '\n'
  kv "Subdomain" "$wsub"
  kv "Domain"    "$wrest"
  kv "Type"      "HTTPS"
  kv "URL"       "localhost:8080"
  printf '\n'
  say "Important TLS setting:"
  dim "  Under 'Additional application settings → TLS':"
  dim "  → Set 'Origin Server Name' to: $CFG_WINGS_HOST"
  dim "  → Enable  'No TLS Verify' (disable certificate verification)"
  dim "  Wings uses a self-signed certificate on port 8080; Cloudflare"
  dim "  must skip verification or the tunnel will refuse the connection."
  printf '\n'

  if ! ask_yn "Have you created the Wings public hostname in Cloudflare?" n; then
    dim "Create it in the Cloudflare dashboard, then re-run this step."
    DSKIP+=("Wings tunnel (not configured yet)")
    return 0
  fi

  printf '\n'
  if ask_yn "Does https://$CFG_WINGS_HOST respond through the tunnel?" y; then
    DOS+=("Wings tunnel")
    okl "Wings tunnel — confirmed working."
  else
    DONT+=("Wings tunnel")
    badl "Wings tunnel — not working yet."
    warn "Check: TLS verify is disabled, Wings is running, port 8080 is open locally."
  fi
}

# ---------------------------------------------------------------------
#  STEP 4 — Wings installation
# ---------------------------------------------------------------------

wings_install_packages() {
  # Install Wings directly from the official Pterodactyl GitHub releases.
  # This avoids running an unknown third-party script blindly.
  local arch
  arch=$(uname -m)
  local binary_arch
  case "$arch" in
    x86_64)  binary_arch='amd64' ;;
    aarch64) binary_arch='arm6
