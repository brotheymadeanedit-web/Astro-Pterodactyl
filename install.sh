
#!/bin/bash

set -u
[ "$EUID" -eq 0 ] || { echo "Run as root"; exit 1; }

clear

B='\033[38;5;39m'
C='\033[38;5;51m'
G='\033[32m'
R='\033[31m'
N='\033[0m'

echo -e "${B}"
echo "     █████╗ ███████╗████████╗██████╗  ██████╗"
echo "    ██╔══██╗██╔════╝╚══██╔══╝██╔══██╗██╔═══██╗"
echo "    ███████║███████╗   ██║   ██████╔╝██║   ██║"
echo "    ██╔══██║╚════██║   ██║   ██╔══██╗██║   ██║"
echo "    ██║  ██║███████║   ██║   ██║  ██║╚██████╔╝"
echo "    ╚═╝  ╚═╝╚══════╝   ╚═╝   ╚═╝  ╚═╝ ╚═════╝"
echo -e "${N}"
echo -e "             ${C}ASTRO CLOUD INSTALLER${N}"
echo "------------------------------------------------"

FAILED=0
TOTAL=6
CURRENT=0
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT

run() {
    CURRENT=$((CURRENT+1))
    echo -ne "${B}[$CURRENT/$TOTAL] $1... ${N}"

    shift
    if "$@" >"$LOG" 2>&1; then
        echo -e "${G}DONE${N}"
    else
        echo -e "${R}FAILED${N}"
        tail -n 5 "$LOG"
        FAILED=$((FAILED+1))
    fi
}

export DEBIAN_FRONTEND=noninteractive

run "Update Ubuntu packages" apt-get update -qq

install_docker() {
    apt-get install -y docker.io || return 1
    mkdir -p /etc/docker
    printf '{\n  "storage-driver": "vfs"\n}\n' > /etc/docker/daemon.json
}

run "Install Docker + VFS config" install_docker
run "Install Fastfetch" apt-get install -y fastfetch
run "Install cURL" apt-get install -y curl
run "Install sudo" apt-get install -y sudo
run "Install Nano" apt-get install -y nano

echo "------------------------------------------------"

if [ "$FAILED" -eq 0 ]; then
    echo -e "${G}ASTRO CLOUD SETUP SUCCESSFUL${N}"
else
    echo -e "${R}$FAILED TASK(S) FAILED - CHECK OUTPUT ABOVE${N}"
fi

echo -e "${C}Thank you for using Astro Cloud!${N}"
