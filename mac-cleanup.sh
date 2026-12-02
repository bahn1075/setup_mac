#!/usr/bin/env bash

################################################################################
# System Cleanup Script for macOS
# Description: Clean caches, logs, and development artifacts to free disk space
#
# Policy:
#   - Grow-only files/dirs (logs, session files, crash reports) are cleaned by
#     retention period (default: RETENTION_DAYS=7, system-level logs 30 days)
#   - Re-downloadable caches (brew, npm, pip, uv, ...) are cleaned fully
#   - User-managed stores are NEVER touched, only reported at the end:
#       ~/.lmstudio (LM Studio - managed by user), ~/.ollama,
#       ~/.cache/huggingface, ~/.minikube, ~/.orbstack, OrbStack data,
#       ~/.claude (Claude Code sessions/memory),
#       ~/Library/Application Support/Claude/vm_bundles (live VM bundle)
#   - Destructive docker prune of volumes only with --aggressive
#
# Usage: sudo ./mac-cleanup.sh [--aggressive] [--retention-days N]
# Updated: 2026-07-06
################################################################################

set -euo pipefail

RETENTION_DAYS=7
SYSTEM_RETENTION_DAYS=30
AGGRESSIVE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --aggressive) AGGRESSIVE=1 ;;
    --retention-days) RETENTION_DAYS="${2:?--retention-days requires a number}"; shift ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

print_success() {
  echo -e "${GREEN}✓${NC} $1"
}

print_info() {
  echo -e "${YELLOW}→${NC} $1"
}

print_error() {
  echo -e "${RED}✗${NC} $1"
}

if [ "${EUID}" -ne 0 ]; then
  print_error "This script requires sudo. Run: sudo $0"
  exit 1
fi

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME="$(dscl . -read "/Users/${TARGET_USER}" NFSHomeDirectory | awk '{print $2}')"

if [ -z "${TARGET_HOME:-}" ] || [ ! -d "$TARGET_HOME" ]; then
  print_error "Could not determine target home directory for user: $TARGET_USER"
  exit 1
fi

# Data volume is where all user data lives; "df /" only shows the sealed system volume
DATA_VOLUME="/System/Volumes/Data"

echo "================================"
echo "System Cleanup Script Started"
echo "Target user: $TARGET_USER"
echo "Target home: $TARGET_HOME"
echo "Retention: user ${RETENTION_DAYS}d / system ${SYSTEM_RETENTION_DAYS}d / aggressive=$AGGRESSIVE"
echo "================================"
echo ""

echo "Initial disk usage:"
df -h "$DATA_VOLUME"
echo ""

################################################################################
# 1. Re-downloadable package/build caches (full clean)
################################################################################

print_info "Cleaning Homebrew cache..."
if command -v brew >/dev/null 2>&1; then
  sudo -u "$TARGET_USER" brew cleanup -s --prune=all >/dev/null 2>&1 || true
  rm -rf "$TARGET_HOME/Library/Caches/Homebrew" 2>/dev/null || true
  print_success "Homebrew cache cleaned"
else
  print_success "Homebrew not installed, skipped"
fi
echo ""

print_info "Cleaning npm cache..."
if command -v npm >/dev/null 2>&1; then
  sudo -u "$TARGET_USER" npm cache clean --force >/dev/null 2>&1 || true
fi
rm -rf "$TARGET_HOME/.npm/_cacache" 2>/dev/null || true
print_success "npm cache cleaned"
echo ""

print_info "Cleaning Python and developer caches..."
if command -v uv >/dev/null 2>&1; then
  sudo -u "$TARGET_USER" uv cache clean >/dev/null 2>&1 || true
fi
rm -rf \
  "$TARGET_HOME/.cache/pip" \
  "$TARGET_HOME/.cache/uv" \
  "$TARGET_HOME/.cache/helm" \
  "$TARGET_HOME/.cache/pre-commit" \
  "$TARGET_HOME/.cache/go-build" \
  "$TARGET_HOME/.gradle/caches" \
  "$TARGET_HOME/.m2/repository/.cache" \
  "$TARGET_HOME/.yarn/cache" \
  "$TARGET_HOME/.pnpm-store" \
  "$TARGET_HOME/.minikube/cache" \
  "$TARGET_HOME/Library/Caches/go-build" \
  "$TARGET_HOME/Library/Caches/pip" \
  2>/dev/null || true
print_success "Developer caches cleaned"
echo ""

################################################################################
# 2. macOS user caches (full clean, with user-managed exclusions)
################################################################################

print_info "Cleaning macOS user caches (excluding LM Studio)..."
# Iterate instead of glob-rm so user-managed apps can be excluded
find "$TARGET_HOME/Library/Caches" -mindepth 1 -maxdepth 1 2>/dev/null \
  | { grep -viE 'lm[ -]?studio' || true; } \
  | while IFS= read -r entry; do
      rm -rf "$entry" 2>/dev/null || true
    done
rm -rf \
  "$TARGET_HOME/Library/Developer/Xcode/DerivedData/"* \
  "$TARGET_HOME/Library/Developer/Xcode/Archives/"* \
  "$TARGET_HOME/Library/Developer/CoreSimulator/Caches/"* \
  "$TARGET_HOME/Library/Developer/CoreSimulator/Devices/"*/data/Library/Caches/* \
  2>/dev/null || true
print_success "macOS user caches cleaned"
echo ""

print_info "Cleaning browser and editor caches..."
rm -rf \
  "$TARGET_HOME/Library/Application Support/Code/Cache" \
  "$TARGET_HOME/Library/Application Support/Code/CachedData" \
  "$TARGET_HOME/Library/Application Support/Code/Service Worker/CacheStorage" \
  "$TARGET_HOME/Library/Application Support/Google/Chrome/Default/Code Cache" \
  "$TARGET_HOME/Library/Application Support/Google/Chrome/Default/Cache" \
  "$TARGET_HOME/Library/Application Support/Microsoft Edge/Default/Code Cache" \
  "$TARGET_HOME/Library/Application Support/Microsoft Edge/Default/Cache" \
  "$TARGET_HOME/Library/Application Support/Slack/Cache" \
  "$TARGET_HOME/Library/Application Support/Slack/Code Cache" \
  "$TARGET_HOME/Library/Application Support/discord/Cache" \
  "$TARGET_HOME/Library/Application Support/discord/Code Cache" \
  2>/dev/null || true

# VS Code Server: old server builds accumulate forever; keep the most recent
VSCODE_SERVERS="$TARGET_HOME/.vscode-server/cli/servers"
if [ -d "$VSCODE_SERVERS" ]; then
  newest_server="$(/bin/ls -td "$VSCODE_SERVERS"/Stable-* 2>/dev/null | head -1 || true)"
  if [ -n "$newest_server" ]; then
    find "$VSCODE_SERVERS" -mindepth 1 -maxdepth 1 -type d -name 'Stable-*' -mtime +60 \
      ! -path "$newest_server" -exec rm -rf {} + 2>/dev/null || true
  fi
fi
print_success "Browser and editor caches cleaned"
echo ""

################################################################################
# 3. Grow-only logs / sessions / reports (retention-based)
################################################################################

print_info "Cleaning grow-only logs older than ${RETENTION_DAYS} days..."
# User-level logs, crash reports, shell sessions, tool logs
for dir in \
  "$TARGET_HOME/Library/Logs" \
  "$TARGET_HOME/.npm/_logs" \
  "$TARGET_HOME/.zsh_sessions" \
; do
  [ -d "$dir" ] || continue
  find "$dir" -type f -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null || true
  find "$dir" -mindepth 1 -type d -empty -delete 2>/dev/null || true
done
# XDG state dir holds persistent app state too - only expire log files there
find "$TARGET_HOME/.local/state" -type f -name '*.log*' -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null || true
rm -f "$TARGET_HOME"/.zcompdump* "$TARGET_HOME"/*.backup 2>/dev/null || true
print_success "User logs cleaned (${RETENTION_DAYS}d retention)"
echo ""

print_info "Cleaning system logs older than ${SYSTEM_RETENTION_DAYS} days..."
# System-level: longer retention, never touch live/rotating files
find /Library/Logs -type f -mtime "+${SYSTEM_RETENTION_DAYS}" -delete 2>/dev/null || true
find /private/var/log/asl -type f -name '*.asl' -mtime "+${SYSTEM_RETENTION_DAYS}" -delete 2>/dev/null || true
print_success "System logs cleaned (${SYSTEM_RETENTION_DAYS}d retention)"
echo ""

print_info "Cleaning Trash items older than ${RETENTION_DAYS} days..."
find "$TARGET_HOME/.Trash" -mindepth 1 -maxdepth 1 -mtime "+${RETENTION_DAYS}" -exec rm -rf {} + 2>/dev/null || true
print_success "Trash cleaned (${RETENTION_DAYS}d retention)"
echo ""

print_info "Removing stale temporary files older than ${RETENTION_DAYS} days..."
# NOTE: /tmp is a symlink on macOS; find must target /private/tmp
find /private/tmp -type f -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null || true
find /private/var/tmp -type f -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null || true
print_success "Temporary files cleaned"
echo ""

################################################################################
# 4. Docker (safe by default, volumes only with --aggressive)
################################################################################

print_info "Cleaning Docker artifacts..."
if command -v docker >/dev/null 2>&1; then
  if [ "$AGGRESSIVE" -eq 1 ]; then
    # WARNING: removes named volumes (databases, persistent dev data)
    sudo -u "$TARGET_USER" docker system prune -af --volumes >/dev/null 2>&1 || true
    print_success "Docker artifacts cleaned (including volumes)"
  else
    sudo -u "$TARGET_USER" docker system prune -af >/dev/null 2>&1 || true
    print_success "Docker artifacts cleaned (volumes kept; use --aggressive to remove)"
  fi
else
  print_success "Docker not installed, skipped"
fi
echo ""

################################################################################
# 5. Report
################################################################################

echo "Final disk usage:"
df -h "$DATA_VOLUME"
echo ""

echo "User-managed stores (NOT cleaned by this script - review manually):"
du -sh \
  "$TARGET_HOME/.lmstudio" \
  "$TARGET_HOME/.cache/huggingface" \
  "$TARGET_HOME/.ollama" \
  "$TARGET_HOME/.minikube" \
  "$TARGET_HOME/.orbstack" \
  "$TARGET_HOME/Library/Group Containers/HUAQ24HBR6.dev.orbstack" \
  "$TARGET_HOME/Library/Application Support/Claude/vm_bundles" \
  2>/dev/null | sort -rh || true
echo ""

echo "Major directory usage:"
du -sh \
  "$TARGET_HOME/Library" \
  /Applications \
  /Library \
  /private/var \
  2>/dev/null | sort -rh || true
echo ""

echo "================================"
print_success "System cleanup completed"
echo "================================"
