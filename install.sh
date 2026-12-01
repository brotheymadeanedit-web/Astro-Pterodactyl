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

# -----------------------------------------------------------------------
#  TTY / colour detection
# -----------------------------------------------------------------------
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

# -----------------------------------------------------------------------
#  Constants
# -----------------------------------------------------------------------
TOTAL_STEPS=5
REPO_BASE='https://raw.githubusercontent.com/pterodactyl-installer/pterodactyl-installer'
WINGS_SERVICE='/etc/systemd/system/wings.service'
PANEL_CONFIG='/etc/pterodactyl/config.yml'
PANEL_DIR='/var/www/pterodactyl'
PANEL_LOG='/var/log/astrocloud-panel-install.log'
WINGS_LOG='/var/log/astrocloud-wings-install.log'

# -----------------------------------------------------------------------
#  Collected config (set by wizard)
# -----------------------------------------------------------------------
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

# -----------------------------------------------------------------------
#  Output helpers
# -----------------------------------------------------------------------
hr()   { printf '  %s%s%s\n' "$C_DIM" "──────────────────────────────────────────────────────────────────" "$C_RESET"; }
say()  { printf '  %s\n' "$*"; }
dim()  { printf '  %s%s%s\n' "$C_DIM" "$*" "$C_RESET"; }
okl()  { printf '  %s✔ %s%s\n' "$C_GR" "$*" "$C_RESET"; }
badl() { printf '  %s✘ %s%s\n' "$C_RD" "$*" "$C_RESET"; }
warn() { printf '  %s! %s%s\n' "$C_YL" "$*" "$C_RESET"; }
kv()   { printf '      %s%-18s%s %s%s%s\n' "$C_DIM" "$1" "$C_RESET" "$C_BL" "$2" "$C_RESET"; }

banner() {
  local shading=(
    $'\033[38;5;201m'
    $'\033[38;5;171m'
    $'\033[38;5;141m'
    $'\033[38;5;111m'
    $'\033[38;5;51m'
  )
  local lines=(
    '       ___         __             ________                __'
    '      /   |  _____/ /__________  / ____/ /___  __  ______/ /'
    '     / /| | / ___/ __/ ___/ __ \/ /   / / __ \/ / / / __  / '
    '    / ___ |(__  ) /_/ /  / /_/ / /___/ / /_/ / /_/ / /_/ /  '
    '   /_/  |_/____/\__/_/   \____/\____/_/\____/\__,_/\__,_/   '
  )
  printf '\n'
  local i
  for i in "${!lines[@]}"; do
    printf '%s%s%s\n' "${shading[$i]}" "${lines[$i]}" "$C_RESET"
    [[ $ANIM -eq 1 ]] && sleep 0.055
  done
  printf '\n  %s%sPTERODACTYL PANEL + WINGS%s %s·%s %s%s%s\n' \
    "$C_BOLD" "$C_MG" "$C_RESET" "$C_DIM" "$C_RESET" "$C_CY" "guided installer by AstroCloud" "$C_RESET"
  hr
  dim "Answer everything first. Nothing installs until you confirm."
  printf '\n'
}

step_header() {
  printf '\n'
  printf '  %s▸ STEP %s/%s%s %s%s%s\n' \
    "$C_CY" "$1" "$TOTAL_STEPS" "$C_RESET" "$C_BOLD" "$2" "$C_RESET"
  hr
}

# -----------------------------------------------------------------------
#  Prompt helpers
# -----------------------------------------------------------------------
ask_yn() {
  local prompt=$1 default=${2:-n} hint ans
  [[ $default == y ]] && hint='[Y/n]' || hint='[y/N]'
  while :; do
    printf '  %s?%s %s %s%s%s ' "$C_MG" "$C_RESET" "$prompt" "$C_DIM" "$hint" "$C_RESET"
    read -r ans || { printf '\n'; return 1; }
    ans=${ans:-$default}
    case "${ans,,}" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *)     warn "Please answer y or n." ;;
    esac
  done
}

ask_value() {
  local prompt=$1 default=${2:-} ans
  while :; do
    if [[ -n $default ]]; then
      printf '  %s?%s %s %s[%s]%s ' "$C_MG" "$C_RESET" "$prompt" "$C_DIM" "$default" "$C_RESET" >&2
    else
      printf '  %s?%s %s ' "$C_MG" "$C_RESET" "$prompt" >&2
    fi
    read -r ans || return 1
    ans=${ans:-$default}
    if [[ -n $ans ]]; then
      printf '%s' "$ans"
      return 0
    fi
    warn "Required — type a value and press Enter." >&2
  done
}

ask_secret() {
  local prompt=$1 ans
  printf '  %s?%s %s %s(hidden)%s ' "$C_MG" "$C_RESET" "$prompt" "$C_DIM" "$C_RESET" >&2
  if ! IFS= read -r -s ans; then
    printf '\n' >&2
    return 1
  fi
  printf '\n' >&2
  printf '%s' "$ans"
}

# -----------------------------------------------------------------------
#  Validators
# -----------------------------------------------------------------------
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

# -----------------------------------------------------------------------
#  OS + root checks
# -----------------------------------------------------------------------
check_root() {
  if [[ $EUID -ne 0 ]]; then
    badl "Must be run as root."
    say "Re-run:  sudo bash install.sh"
    exit 1
  fi
}

check_os() {
  if [[ ! -f /etc/os-release ]]; then
    badl "Cannot detect OS — /etc/os-release missing."
    exit 1
  fi
  # shellcheck source=/dev/null
  source /etc/os-release
  case "${ID:-}" in
    debian)
      case "${VERSION_ID:-}" in
        12|13) okl "OS: ${PRETTY_NAME}" ;;
        *) badl "Debian ${VERSION_ID} not supported. Need Debian 12 or 13."; exit 1 ;;
      esac
      ;;
    ubuntu)
      case "${VERSION_ID:-}" in
        22.04|24.04) okl "OS: ${PRETTY_NAME}" ;;
        *) badl "Ubuntu ${VERSION_ID} not supported. Need 22.04 or 24.04."; exit 1 ;;
      esac
      ;;
    *)
      badl "Unsupported OS: ${PRETTY_NAME:-${ID}}. Need Debian 12/13 or Ubuntu 22.04/24.04."
      exit 1
      ;;
  esac
}

# -----------------------------------------------------------------------
#  Wizard
# -----------------------------------------------------------------------
wizard() {
  printf '\n'
  printf '  %s%sCONFIGURATION%s %s— answer once, installer uses it automatically%s\n' \
    "$C_BOLD" "$C_MG" "$C_RESET" "$C_DIM" "$C_RESET"
  hr

  local v base

  # Panel FQDN
  while :; do
    v=$(ask_value "Panel domain (e.g. panel.yourdomain.com)") || exit 1
    if valid_host "$v"; then CFG_FQDN=$v; break; fi
    warn "Not a valid domain. No http://, just the hostname."
  done
  base=${CFG_FQDN#*.}

  # Timezone
  while :; do
    v=$(ask_value "Timezone (e.g. UTC, Europe/London, America/New_York)" "UTC") || exit 1
    if valid_tz "$v"; then CFG_TZ=$v; break; fi
    warn "Unknown timezone — check /usr/share/zoneinfo/ for valid names."
  done

  # Contact email
  while :; do
    v=$(ask_value "Contact / certificate email") || exit 1
    if valid_email "$v"; then CFG_EMAIL=$v; break; fi
    warn "Not a valid email address."
  done

  # Admin account
  printf '\n'
  dim "Panel admin account:"
  while :; do
    v=$(ask_value "Admin email" "$CFG_EMAIL") || exit 1
    if valid_email "$v"; then CFG_ADMIN_EMAIL=$v; break; fi
    warn "Not a valid email address."
  done
  while :; do
    v=$(ask_value "Admin username" "admin") || exit 1
    if valid_admin_user "$v"; then CFG_ADMIN_USER=$v; break; fi
    warn "3–191 chars; letters/numbers/dot/dash/underscore; start+end with letter or number."
  done
  local p1 p2
  while :; do
    p1=$(ask_secret "Admin password (min 8 chars)") || exit 1
    if ! valid_admin_pass "$p1"; then
      warn "Must be at least 8 characters and not all spaces."
      continue
    fi
    p2=$(ask_secret "Repeat admin password") || exit 1
    if [[ $p1 == "$p2" ]]; then CFG_ADMIN_PASS=$p1; break; fi
    warn "Passwords did not match — try again."
  done

  # Database
  printf '\n'
  dim "Panel database (auto-created for you):"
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
    v=$(ask_secret "Database password (blank = auto-generate)") || exit 1
    if [[ -z $v ]]; then
      CFG_DB_PASS=$(gen_db_pass)
      okl "Generated 32-character database password."
      break
    fi
    if valid_db_pass "$v"; then CFG_DB_PASS=$v; break; fi
    warn "No single/double quotes, backslashes or dollar signs."
  done

  # Options
  printf '\n'
  if ask_yn "Configure UFW firewall (opens 22, 80, 443, 8080)?" y; then CFG_UFW='true'; else CFG_UFW='false'; fi
  if ask_yn "Configure HTTPS with Let's Encrypt? (skip if using Cloudflare tunnel)" n; then CFG_LE='true'; else CFG_LE='false'; fi
  if ask_yn "Send anonymous telemetry to Pterodactyl project?" n; then CFG_TELEM='true'; else CFG_TELEM='false'; fi

  # Wings hostname
  printf '\n'
  while :; do
    v=$(ask_value "Wings public hostname (Cloudflare tunnel)" "wings.${base}") || exit 1
    if valid_host "$v"; then CFG_WINGS_HOST=$v; break; fi
    warn "Not a valid hostname, e.g. wings.${base}"
  done

  show_config
}

show_config() {
  printf '\n'
  hr
  printf '  %s%sREVIEW YOUR SETTINGS%s\n\n' "$C_BOLD" "$C_CY" "$C_RESET"
  kv "Panel domain"   "$CFG_FQDN"
  kv "Timezone"       "$CFG_TZ"
  kv "Contact email"  "$CFG_EMAIL"
  kv "Admin email"    "$CFG_ADMIN_EMAIL"
  kv "Admin user"     "$CFG_ADMIN_USER"
  kv "Admin password" "$(printf '%*s' "${#CFG_ADMIN_PASS}" '' | tr ' ' '*') (${#CFG_ADMIN_PASS} chars)"
  kv "Database name"  "$CFG_DB_NAME"
  kv "Database user"  "$CFG_DB_USER"
  kv "DB password"    "(hidden — ${#CFG_DB_PASS} chars)"
  kv "Firewall UFW"   "$CFG_UFW"
  kv "Let's Encrypt"  "$CFG_LE"
  kv "Telemetry"      "$CFG_TELEM"
  kv "Wings hostname" "$CFG_WINGS_HOST"
  printf '\n'
  hr
  if ! ask_yn "Use these settings and begin installation?" y; then
    dim "Cancelled. Nothing was changed."
    exit 0
  fi
  if [[ $DRYRUN -eq 1 ]]; then
    printf '\n'
    warn "ASTRO_DRYRUN=1 — settings accepted but nothing will be installed."
  fi
}

# -----------------------------------------------------------------------
#  STEP 1 — Panel install
# -----------------------------------------------------------------------
panel_install() {
  if [[ $DRYRUN -eq 1 ]]; then
    dim "Dry run — panel install skipped."
    return 0
  fi

  dim "Fetching installer metadata from GitHub…"
  local installer_sh tag
  if ! installer_sh=$(curl -fsSL "${REPO_BASE}/master/install.sh"); then
    badl "Cannot reach raw.githubusercontent.com — check your internet connection."
    return 1
  fi

  tag=$(printf '%s' "$installer_sh" \
    | sed -n 's/^export GITHUB_SOURCE="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' \
    | head -n1)
  [[ -n $tag ]] || tag='master'
  dim "Installer tag: $tag"

  export GITHUB_BASE_URL="$REPO_BASE"
  export GITHUB_SOURCE="$tag"
  export GITHUB_URL="${REPO_BASE}/${tag}"
  export SCRIPT_RELEASE="$tag"

  dim "Downloading installer library…"
  if ! curl -fsSL -o /tmp/lib.sh "${REPO_BASE}/master/lib/lib.sh"; then
    badl "Could not download installer library."
    return 1
  fi

  dim "Downloading panel installer script…"
  if ! curl -fsSL -o /tmp/astro-panel.sh "${REPO_BASE}/${tag}/installers/panel.sh"; then
    badl "Could not download panel installer."
    rm -f /tmp/lib.sh
    return 1
  fi

  if ! bash -n /tmp/astro-panel.sh 2>/dev/null; then
    badl "Downloaded panel script failed syntax check — aborting."
    rm -f /tmp/lib.sh /tmp/astro-panel.sh
    return 1
  fi

  # Pass every wizard answer to the upstream installer via its own env vars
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
  dim "Running panel installer — this takes several minutes."
  dim "Full log: $PANEL_LOG"
  printf '\n'

  mkdir -p "$(dirname "$PANEL_LOG")"
  bash -e -o pipefail /tmp/astro-panel.sh 2>&1 | tee -a "$PANEL_LOG"
  local rc=${PIPESTATUS[0]}

  rm -f /tmp/astro-panel.sh /tmp/lib.sh

  if [[ $rc -ne 0 ]]; then
    badl "Panel installer exited with code $rc — check $PANEL_LOG"
    return 1
  fi

  return 0
}

step_panel() {
  step_header 1 "PANEL INSTALLATION"

  if [[ -d $PANEL_DIR ]]; then
    warn "Panel already exists at $PANEL_DIR."
    if ask_yn "Skip reinstalling and continue?" y; then
      DSKIP+=("Panel (already installed — skipped)")
      return 0
    fi
    warn "Proceeding may overwrite your existing panel."
    if ! ask_yn "Really reinstall?" n; then
      DSKIP+=("Panel (reinstall cancelled)")
      return 0
    fi
  fi

  say "These values will be passed to the panel installer:"
  kv "Domain"    "$CFG_FQDN"
  kv "Admin"     "$CFG_ADMIN_USER <$CFG_ADMIN_EMAIL>"
  kv "DB"        "$CFG_DB_NAME / $CFG_DB_USER"
  kv "Timezone"  "$CFG_TZ"
  kv "Firewall"  "$CFG_UFW"
  kv "SSL/LE"    "$CFG_LE"
  printf '\n'

  if ! ask_yn "Install Pterodactyl Panel now?" y; then
    DSKIP+=("Panel (skipped by user)")
    dim "Skipped."
    return 0
  fi

  if panel_install; then
    okl "Panel installed successfully."
    DOS+=("Panel installation")
  else
    badl "Panel install failed — see $PANEL_LOG"
    DONT+=("Panel installation")
    printf '\n'
    if ! ask_yn "Panel failed. Continue with remaining steps anyway?" n; then
      badl "Aborting."
      exit 1
    fi
  fi
}

# -----------------------------------------------------------------------
#  STEP 2 — Panel Cloudflare tunnel
# -----------------------------------------------------------------------
step_panel_tunnel() {
  step_header 2 "PANEL TUNNEL (Cloudflare Zero Trust)"

  local sub rest
  sub=${CFG_FQDN%%.*}
  rest=${CFG_FQDN#*.}

  printf '\n'
  say "In Cloudflare: Zero Trust → Networks → Tunnels → your tunnel → Public Hostnames → Add"
  printf '\n'
  kv "Subdomain" "$sub"
  kv "Domain"    "$rest"
  kv "Type"      "HTTP"
  kv "URL"       "localhost:80"
  printf '\n'
  dim "No TLS override needed for the HTTP panel route."
  printf '\n'

  if ! ask_yn "Have you created this public hostname in Cloudflare?" n; then
    dim "Create it in the dashboard, then re-run."
    DSKIP+=("Panel tunnel (not configured)")
    return 0
  fi

  printf '\n'
  if ask_yn "Does https://$CFG_FQDN load the panel login page?" y; then
    DOS+=("Panel tunnel")
    okl "Panel tunnel — confirmed working."
  else
    DONT+=("Panel tunnel")
    badl "Panel tunnel — not working yet."
    warn "Check the tunnel daemon is running and nginx is listening on port 80."
  fi
}

# -----------------------------------------------------------------------
#  STEP 3 — Wings Cloudflare tunnel
# -----------------------------------------------------------------------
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
  say "Required TLS settings (under Additional application settings → TLS):"
  dim "  Origin Server Name       →  $CFG_WINGS_HOST"
  dim "  No TLS Verify            →  Enabled (tick the box)"
  dim "  Wings uses a self-signed cert on :8080 — Cloudflare must skip"
  dim "  verification or the tunnel will refuse the connection."
  printf '\n'

  if ! ask_yn "Have you created the Wings public hostname in Cloudflare?" n; then
    dim "Create it, then re-run."
    DSKIP+=("Wings tunnel (not configured)")
    return 0
  fi

  printf '\n'
  if ask_yn "Does https://$CFG_WINGS_HOST respond through the tunnel?" y; then
    DOS+=("Wings tunnel")
    okl "Wings tunnel — confirmed working."
  else
    DONT+=("Wings tunnel")
    badl "Wings tunnel — not working yet."
    warn "Check: TLS verify disabled, Wings running, port 8080 open locally."
  fi
}

# -----------------------------------------------------------------------
#  STEP 4 — Wings installation (official pterodactyl-installer script)
# -----------------------------------------------------------------------
wings_install_official() {
  if [[ $DRYRUN -eq 1 ]]; then
    dim "Dry run — Wings install skipped."
    return 0
  fi

  dim "Downloading Wings installer from pterodactyl-installer GitHub…"

  local tag installer_sh
  if ! installer_sh=$(curl -fsSL "${REPO_BASE}/master/install.sh"); then
    badl "Cannot reach raw.githubusercontent.com."
    return 1
  fi
  tag=$(printf '%s' "$installer_sh" \
    | sed -n 's/^export GITHUB_SOURCE="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' \
    | head -n1)
  [[ -n $tag ]] || tag='master'
  dim "Installer tag: $tag"

  if ! curl -fsSL -o /tmp/lib.sh "${REPO_BASE}/master/lib/lib.sh"; then
    badl "Could not download installer library."
    return 1
  fi

  if ! curl -fsSL -o /tmp/astro-wings.sh "${REPO_BASE}/${tag}/installers/wings.sh"; then
    badl "Could not download Wings installer script."
    rm -f /tmp/lib.sh
    return 1
  fi

  if ! bash -n /tmp/astro-wings.sh 2>/dev/null; then
    badl "Downloaded Wings script failed syntax check — aborting."
    rm -f /tmp/lib.sh /tmp/astro-wings.sh
    return 1
  fi

  export GITHUB_BASE_URL="$REPO_BASE"
  export GITHUB_SOURCE="$tag"
  export GITHUB_URL="${REPO_BASE}/${tag}"
  export SCRIPT_RELEASE="$tag"
  export FQDN="$CFG_WINGS_HOST"
  export CONFIGURE_FIREWALL="$CFG_UFW"
  export CONFIGURE_LETSENCRYPT='false'
  export ASSUME_SSL='false'

  printf '\n'
  dim "Running Wings installer — this takes a few minutes."
  dim "Full log: $WINGS_LOG"
  printf '\n'

  mkdir -p "$(dirname "$WINGS_LOG")"
  bash -e -o pipefail /tmp/astro-wings.sh 2>&1 | tee -a "$WINGS_LOG"
  local rc=${PIPESTATUS[0]}

  rm -f /tmp/astro-wings.sh /tmp/lib.sh

  if [[ $rc -ne 0 ]]; then
    badl "Wings installer exited with code $rc — check $WINGS_LOG"
    return 1
  fi

  return 0
}

step_wings() {
  step_header 4 "LOCATION + WINGS INSTALLATION"

  printf '\n'
  say "Before installing Wings, create a Location and Node in the Panel:"
  printf '\n'
  kv "1." "Panel Admin → Locations → Create"
  kv "    " "Short name e.g.  us-east  or  home"
  printf '\n'
  kv "2." "Panel Admin → Nodes → Create"
  kv "    " "Name         →  anything descriptive"
  kv "    " "Location     →  the location you just made"
  kv "    " "FQDN         →  $CFG_WINGS_HOST"
  kv "    " "Communicate  →  SSL"
  kv "    " "Daemon Port  →  8080"
  kv "    " "Memory/Disk  →  your server resources"
  printf '\n'

  if ! ask_yn "Have you created the Location and Node in the Panel?" n; then
    dim "Create them first, then re-run this step."
    DSKIP+=("Wings (location/node not ready)")
    return 0
  fi

  printf '\n'
  say "Wings will be installed using the official pterodactyl-installer script"
  say "from github.com/pterodactyl-installer/pterodactyl-installer"
  printf '\n'

  if ! ask_yn "Install Wings now?" y; then
    DSKIP+=("Wings (skipped by user)")
    dim "Skipped."
    return 0
  fi

  if wings_install_official; then
    okl "Wings installed successfully."
    DOS+=("Wings installation")
  else
    badl "Wings install failed — see $WINGS_LOG"
    DONT+=("Wings installation")
    printf '\n'
    if ! ask_yn "Wings failed. Continue with remaining steps?" n; then
      badl "Aborting."
      exit 1
    fi
    return 0
  fi

  printf '\n'
  say "Now apply your node configuration:"
  say "  Panel Admin → Nodes → your node → Configuration tab"
  say "  Copy the YAML shown there."
  printf '\n'
  dim "It will be saved to: $PANEL_CONFIG"
  printf '\n'

  if ask_yn "Paste the node config YAML now?" y; then
    printf '\n'
    say "Paste the YAML, then press Enter on a blank line, then Ctrl-D:"
    printf '\n'
    local yaml_input
    yaml_input=$(cat)
    if [[ -n $yaml_input ]]; then
      if [[ -f $PANEL_CONFIG ]]; then
        cp "$PANEL_CONFIG" "${PANEL_CONFIG}.backup-$(date +%Y%m%d%H%M%S)"
        dim "Existing config backed up."
      fi
      mkdir -p /etc/pterodactyl
      printf '%s\n' "$yaml_input" > "$PANEL_CONFIG"
      okl "Config written to $PANEL_CONFIG"
      DOS+=("Wings node config applied")
    else
      warn "Nothing pasted — config not written."
      DSKIP+=("Wings config (empty paste)")
    fi
  else
    dim "Skipped. Write the YAML to $PANEL_CONFIG manually,"
    dim "then run:  systemctl enable --now wings"
  fi
}

# -----------------------------------------------------------------------
#  STEP 5 — Wings remote fix + service start
# -----------------------------------------------------------------------
step_wings_fix() {
  step_header 5 "WINGS REMOTE FIX + SERVICE START"

  printf '\n'
  dim "The 'remote' field in $PANEL_CONFIG must point to your panel domain."
  printf '\n'

  if [[ ! -f $PANEL_CONFIG ]]; then
    warn "$PANEL_CONFIG not found — Wings may not be configured yet."
    printf '\n'
    say "To configure Wings manually:"
    kv "1." "Get YAML from Panel Admin → Nodes → your node → Configuration"
    kv "2." "Save to $PANEL_CONFIG"
    kv "3." "Run: systemctl enable --now wings"
    DONT+=("Wings fix (config.yml missing)")
    return 0
  fi

  local current_remote
  current_remote=$(grep -m1 '^remote:' "$PANEL_CONFIG" 2>/dev/null || echo '(none)')

  say "Current remote:  $current_remote"
  say "Target remote:   remote: 'https://${CFG_FQDN}'"
  printf '\n'

  if ! ask_yn "Update remote to https://$CFG_FQDN and restart Wings?" y; then
    DSKIP+=("Wings remote fix (skipped)")
    dim "Skipped."
    return 0
  fi

  if [[ $DRYRUN -eq 1 ]]; then
    dim "Dry run — would update remote and restart Wings."
    return 0
  fi

  # Back up before touching anything
  local backup="${PANEL_CONFIG}.backup-$(date +%Y%m%d%H%M%S)"
  if ! cp "$PANEL_CONFIG" "$backup"; then
    badl "Could not create backup — aborting fix."
    DONT+=("Wings fix (backup failed)")
    return 0
  fi
  okl "Backed up config: $backup"

  # Update or insert the remote key
  if grep -q '^remote:' "$PANEL_CONFIG"; then
    if ! sed -i "s|^remote:.*|remote: 'https://${CFG_FQDN}'|" "$PANEL_CONFIG"; then
      badl "sed failed — restoring backup."
      cp "$backup" "$PANEL_CONFIG"
      DONT+=("Wings fix (sed failed)")
      return 0
    fi
  else
    printf "\nremote: 'https://%s'\n" "$CFG_FQDN" >> "$PANEL_CONFIG"
  fi
  okl "remote set to: https://${CFG_FQDN}"

  # Enable + restart Wings
  printf '\n'
  systemctl enable wings 2>/dev/null || true

  dim "Restarting Wings…"
  if ! systemctl restart wings; then
    warn "systemctl restart wings failed."
    systemctl status wings --no-pager -l 2>/dev/null | head -20 || true
    DONT+=("Wings restart (failed)")
    return 0
  fi

  sleep 3

  if systemctl is-active --quiet wings; then
    okl "Wings is active and running."
    DOS+=("Wings remote fix + service start")
  else
    warn "Wings started but doesn't appear to be running."
    say "Check:  journalctl -u wings -n 50 --no-pager"
    DONT+=("Wings service (not running after restart)")
  fi
}

# -----------------------------------------------------------------------
#  Summary
# -----------------------------------------------------------------------
summary() {
  local elapsed=$(( SECONDS - START_ALL ))
  local mins=$(( elapsed / 60 ))
  local secs=$(( elapsed % 60 ))

  printf '\n'
  hr
  printf '  %s%sASTROCLOUD — SUMMARY%s\n\n' "$C_BOLD" "$C_MG" "$C_RESET"
  printf '  %sElapsed:%s %dm %ds\n\n' "$C_DIM" "$C_RESET" "$mins" "$secs"

  if [[ ${#DOS[@]} -gt 0 ]]; then
    printf '  %s%sCOMPLETED%s\n' "$C_BOLD" "$C_GR" "$C_RESET"
    for item in "${DOS[@]}"; do okl "$item"; done
    printf '\n'
  fi

  if [[ ${#DONT[@]} -gt 0 ]]; then
    printf '  %s%sNEEDS ATTENTION%s\n' "$C_BOLD" "$C_RD" "$C_RESET"
    for item in "${DONT[@]}"; do badl "$item"; done
    printf '\n'
  fi

  if [[ ${#DSKIP[@]} -gt 0 ]]; then
    printf '  %s%sSKIPPED%s\n' "$C_BOLD" "$C_YL" "$C_RESET"
    for item in "${DSKIP[@]}"; do warn "$item"; done
    printf '\n'
  fi

  hr
  printf '\n'
  say "Panel URL    :  ${C_CY}https://${CFG_FQDN}${C_RESET}"
  say "Wings URL    :  ${C_CY}https://${CFG_WINGS_HOST}${C_RESET}"
  say "Wings config :  ${C_DIM}${PANEL_CONFIG}${C_RESET}"
  say "Panel log    :  ${C_DIM}${PANEL_LOG}${C_RESET}"
  say "Wings log    :  ${C_DIM}${WINGS_LOG}${C_RESET}"
  printf '\n'
  dim "Useful commands:"
  dim "  systemctl status wings"
  dim "  journalctl -u wings -n 50 --no-pager"
  dim "  tail -f $PANEL_LOG"
  printf '\n'
  printf '  %s%sThank you for using AstroCloud.%s\n\n' "$C_BOLD" "$C_MG" "$C_RESET"
}

# -----------------------------------------------------------------------
#  Main
# -----------------------------------------------------------------------
main() {
  banner
  check_root
  check_os

  printf '\n'
  dim "Logs:  $PANEL_LOG  |  $WINGS_LOG"
  printf '\n'

  wizard

  step_panel
  step_panel_tunnel
  step_wings_tunnel
  step_wings
  step_wings_fix

  summary
}

main "$@"
