#!/bin/bash
# Bootstrap a Mac for this repository: Homebrew (with Command Line Tools), uv,
# ansible-core, ansible-lint and the Ansible collections from requirements.yml.
#
# Idempotent: every step checks its own state first, so it is safe to re-run.
# Run it on the Mac itself, from an administrator account (not root):
#   ./bootstrap.sh
#
# Environment overrides:
#   HOMEBREW_INSTALL_URL  official Homebrew installer URL
#   BOXSTARTER_HOST       inventory host name printed in the final hint
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMEBREW_INSTALL_URL="${HOMEBREW_INSTALL_URL:-https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh}"
BOXSTARTER_HOST="${BOXSTARTER_HOST:-macmini}"

log() { printf '==> %s\n' "$*"; }
die() { printf 'Błąd: %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || die "ten skrypt działa tylko na macOS"
[[ "${EUID}" -ne 0 ]] || die "uruchom jako administrator, nie jako root (Homebrew odmawia pracy jako root)"
id -Gn | tr ' ' '\n' | grep -qx admin || die "konto $(id -un) nie należy do grupy admin"

case "$(uname -m)" in
  arm64) BREW_PREFIX=/opt/homebrew ;;
  *) BREW_PREFIX=/usr/local ;;
esac

# Homebrew's installer needs cached sudo credentials in NONINTERACTIVE mode.
# Ask once, then keep them fresh until this script exits.
log "Uwierzytelnianie sudo (hasło administratora)"
sudo -v
( while kill -0 "$$" 2>/dev/null; do sudo -n true; sleep 50; done ) 2>/dev/null &
SUDO_KEEPALIVE_PID=$!
trap 'kill "${SUDO_KEEPALIVE_PID}" 2>/dev/null || true' EXIT

# 1. Homebrew (the official installer also installs the Command Line Tools,
#    which provide /usr/bin/python3 and git for Ansible).
if [[ -x "${BREW_PREFIX}/bin/brew" ]]; then
  log "Homebrew jest już zainstalowany w ${BREW_PREFIX}"
else
  log "Instalacja Homebrew (NONINTERACTIVE)"
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL "${HOMEBREW_INSTALL_URL}")"
fi
eval "$("${BREW_PREFIX}/bin/brew" shellenv)"

xcode-select -p >/dev/null 2>&1 \
  || die "brak Command Line Tools; uruchom 'xcode-select --install' i powtórz bootstrap"

# 2. uv, then ansible-core and ansible-lint as isolated uv tools.
if brew list --formula uv >/dev/null 2>&1; then
  log "uv jest już zainstalowany"
else
  log "Instalacja uv"
  brew install uv
fi

UV_BIN_DIR="$(uv tool dir --bin)"
export PATH="${UV_BIN_DIR}:${PATH}"

for tool in ansible-core ansible-lint; do
  if uv tool list 2>/dev/null | grep -q "^${tool} "; then
    log "${tool} jest już zainstalowany (aktualizacja: uv tool upgrade ${tool})"
  else
    log "Instalacja ${tool}"
    uv tool install "${tool}"
  fi
done

# 3. Ansible collections (ansible-galaxy skips collections that are already installed).
log "Instalacja kolekcji Ansible z requirements.yml"
ansible-galaxy collection install -r "${REPO_DIR}/requirements.yml"

# 4. Next steps.
cat <<EOF

Gotowe. Jeśli polecenia ansible* nie są widoczne w nowej powłoce, dodaj do PATH:
  ${UV_BIN_DIR}
(np. 'uv tool update-shell').

Uruchomienie lokalnie na tym Macu (host w inventory: ${BOXSTARTER_HOST}):
  cd "${REPO_DIR}"
  ansible-playbook playbooks/site.yml -l ${BOXSTARTER_HOST} -e boxstarter_local=true --ask-become-pass

Tylko jeden obszar, np. host maszyn wirtualnych:
  ansible-playbook playbooks/site.yml -l ${BOXSTARTER_HOST} -e boxstarter_local=true --ask-become-pass --tags vmhost

Najpierw na sucho:
  ansible-playbook playbooks/site.yml -l ${BOXSTARTER_HOST} -e boxstarter_local=true --ask-become-pass --check --diff

Zdalnie z innego komputera wymagane jest włączone Zdalne logowanie (Ustawienia systemowe >
Ogólne > Udostępnianie). Szczegóły: README.md.
EOF
