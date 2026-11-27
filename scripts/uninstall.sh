#!/usr/bin/env bash
#
# revlang uninstaller for Linux.
#
# Removes the globally installed revlang binary, the local build artifact,
# and the downloaded model. The shared llama.cpp binary is kept by default.
#
# Every removal is reported. Re-running is safe.

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

MODEL_DIR="${HOME:-}/.local/share/revlang"
MODEL_PATH="${REVLANG_MODEL:-$MODEL_DIR/model.gguf}"
LOCAL_BIN="${HOME:-}/.local/bin"
GLOBAL_BIN="$LOCAL_BIN/revlang"
LOCAL_BUILD="$PROJECT_DIR/revlang"
LLAMA_BIN="$LOCAL_BIN/llama"
LLAMA_APP_DIR="${HOME:-}/.llama-app"

ASSUME_YES=0
DRY_RUN=0
REMOVE_LLAMA=0
FAILED=0

if [ -t 2 ]; then
	C_INFO=$'\033[36m'
	C_OK=$'\033[32m'
	C_WARN=$'\033[33m'
	C_ERR=$'\033[31m'
	C_OFF=$'\033[0m'
else
	C_INFO='' C_OK='' C_WARN='' C_ERR='' C_OFF=''
fi

info() { printf '%s[*]%s %s\n' "$C_INFO" "$C_OFF" "$*" >&2; }
ok() { printf '%s[OK]%s %s\n' "$C_OK" "$C_OFF" "$*" >&2; }
warn() { printf '%s[WARN]%s %s\n' "$C_WARN" "$C_OFF" "$*" >&2; }
fail() {
	printf '%s[FAIL]%s %s\n' "$C_ERR" "$C_OFF" "$*" >&2
	FAILED=1
}

usage() {
	cat <<EOF
Usage: $(basename -- "$0") [options]

Removes:
  - $GLOBAL_BIN
  - $LOCAL_BUILD
  - $MODEL_PATH (and .part)
  - $MODEL_DIR (only if empty afterwards)

Keeps llama.cpp by default (it is a shared dependency).

Options:
  -y, --yes     Do not ask for confirmation.
  -n, --dry-run Show what would be removed without deleting anything.
      --llama   Also remove $LLAMA_BIN and $LLAMA_APP_DIR.
  -h, --help    Show this help.

Environment:
  REVLANG_MODEL   Model file path to remove (default: ~/.local/share/revlang/model.gguf).
EOF
}

parse_args() {
	while [ "$#" -gt 0 ]; do
		case "$1" in
		-y | --yes) ASSUME_YES=1 ;;
		-n | --dry-run) DRY_RUN=1 ;;
		--llama) REMOVE_LLAMA=1 ;;
		-h | --help)
			usage
			exit 0
			;;
		*)
			printf 'Unknown option: %s\n\n' "$1" >&2
			usage >&2
			exit 2
			;;
		esac
		shift
	done
}

preflight() {
	if [ -z "${HOME:-}" ]; then
		fail 'HOME is not set; cannot resolve install directories.'
		exit 1
	fi
	if ! command -v rm >/dev/null 2>&1; then
		fail "'rm' was not found in PATH."
		exit 1
	fi
}

show_plan() {
	printf '\nWill remove:\n' >&2
	printf '  - %s\n' "$GLOBAL_BIN" >&2
	printf '  - %s\n' "$LOCAL_BUILD" >&2
	printf '  - %s\n' "$MODEL_PATH" >&2
	printf '  - %s.part (if present)\n' "$MODEL_PATH" >&2
	if [ "$REMOVE_LLAMA" -eq 1 ]; then
		printf '  - %s\n' "$LLAMA_BIN" >&2
		printf '  - %s\n' "$LLAMA_APP_DIR" >&2
	else
		printf '\nKeeping (shared):\n  - %s\n' "$LLAMA_BIN" >&2
	fi
}

confirm() {
	[ "$ASSUME_YES" -eq 1 ] && return 0
	[ "$DRY_RUN" -eq 1 ] && return 0

	if [ ! -t 0 ]; then
		warn 'Refusing to uninstall without confirmation in a non-interactive shell.'
		info 'Re-run with --yes to proceed.'
		return 1
	fi

	local reply
	printf '\nContinue? [y/N] ' >&2
	read -r reply || return 1
	case "$reply" in
	[yY] | [yY][eE][sS]) return 0 ;;
	*) return 1 ;;
	esac
}

remove_path() {
	local path="$1" label="${2:-$1}"

	case "$path" in
	"" | "/" | "$HOME")
		fail "Refusing to remove unsafe path: '$path'"
		return
		;;
	esac

	if [ ! -e "$path" ] && [ ! -L "$path" ]; then
		info "Not found (skipped): $label"
		return
	fi

	if [ "$DRY_RUN" -eq 1 ]; then
		printf '%s[DRY]%s Would remove %s\n' "$C_INFO" "$C_OFF" "$label" >&2
		return
	fi

	if rm -rf -- "$path"; then
		ok "Removed $label"
	else
		fail "Could not remove $label ($path)"
	fi
}

cleanup_empty_dir() {
	local dir="$1"

	[ "$DRY_RUN" -eq 1 ] && return
	[ -d "$dir" ] || return

	if rmdir -- "$dir" 2>/dev/null; then
		ok "Removed empty directory $dir"
	else
		info "Kept non-empty directory: $dir"
	fi
}

summary() {
	printf '\n' >&2
	if [ "$DRY_RUN" -eq 1 ]; then
		printf '%sDry run complete; nothing was deleted.%s\n' "$C_INFO" "$C_OFF" >&2
	elif [ "$FAILED" -ne 0 ]; then
		printf '%sUninstall finished with errors (see above).%s\n' "$C_ERR" "$C_OFF" >&2
	else
		printf '%sUninstall complete.%s\n' "$C_OK" "$C_OFF" >&2
	fi

	if [ "$REMOVE_LLAMA" -eq 0 ]; then
		printf 'llama was kept. Remove it with: %s --llama\n' "$SCRIPT_DIR/uninstall.sh" >&2
	fi

	return "$FAILED"
}

main() {
	parse_args "$@"
	preflight
	show_plan
	confirm || {
		info 'Aborted; nothing was removed.'
		exit 1
	}

	remove_path "$GLOBAL_BIN" 'revlang (global binary)'
	remove_path "$LOCAL_BUILD" 'revlang (local build artifact)'
	remove_path "$MODEL_PATH" 'model'
	remove_path "${MODEL_PATH}.part" 'model (partial download)'
	cleanup_empty_dir "$MODEL_DIR"

	if [ "$REMOVE_LLAMA" -eq 1 ]; then
		remove_path "$LLAMA_BIN" 'llama binary'
		remove_path "$LLAMA_APP_DIR" 'llama.app data directory'
	fi

	summary
}

main "$@"
