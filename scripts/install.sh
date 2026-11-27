#!/usr/bin/env bash
#
# revlang installer for Linux.
#
# Installs llama.cpp (via llama.app), the Qwen2.5-3B-Instruct Q4_K_M model,
# and the revlang binary (globally, into ~/.local/bin).
#
# Every step is isolated and re-runnable. If something fails, the script
# explains what broke, why, and the exact command(s) to fix it manually.

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

LLAMA_INSTALL_URL="https://llama.app/install.sh"
MODEL_URL="https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf"
MODEL_DIR="${HOME:-}/.local/share/revlang"
MODEL_PATH="${REVLANG_MODEL:-$MODEL_DIR/model.gguf}"
LOCAL_BIN="${HOME:-}/.local/bin"
TOTAL_STEPS=5
FORCE=0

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

step() {
	printf '\n%s[%s/%s]%s %s\n' "$C_INFO" "$1" "$TOTAL_STEPS" "$C_OFF" "$2" >&2
}

die_step() {
	local step_name="$1" reason="$2"
	shift 2
	printf '\n%s[FAIL]%s %s\n' "$C_ERR" "$C_OFF" "$step_name" >&2
	printf '       Reason: %s\n' "$reason" >&2
	if [ "$#" -gt 0 ]; then
		printf '       Fix manually:\n' >&2
		local line
		for line in "$@"; do
			printf '         %s\n' "$line" >&2
		done
	fi
	printf '       Then re-run: %s\n' "$SCRIPT_DIR/install.sh" >&2
	exit 1
}

usage() {
	cat <<EOF
Usage: $(basename -- "$0") [options]

Installs, in order:
  1. llama.cpp (the 'llama' binary, via https://llama.app)
  2. Qwen2.5-3B-Instruct Q4_K_M model -> \${REVLANG_MODEL:-\$HOME/.local/share/revlang/model.gguf}
  3. revlang binary -> \$HOME/.local/bin/revlang

Options:
  -f, --force   Re-download the model and rebuild revlang even if present.
  -h, --help    Show this help.

Environment:
  REVLANG_MODEL   Override the model file path.
  HF_TOKEN        Passed through to curl for gated Hugging Face downloads.

Every step is idempotent; re-running is safe and resumes interrupted downloads.
EOF
}

parse_args() {
	while [ "$#" -gt 0 ]; do
		case "$1" in
		-f | --force) FORCE=1 ;;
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

hf_curl() {
	if [ -n "${HF_TOKEN:-}" ]; then
		curl -H "Authorization: Bearer $HF_TOKEN" "$@"
	else
		curl "$@"
	fi
}

preflight() {
	step 1 'Running preflight checks…'

	local os
	os="$(uname -s 2>/dev/null || echo unknown)"
	if [ "$os" != "Linux" ]; then
		die_step 'Preflight' "Unsupported OS: $os (this installer targets Linux)." \
			'Use the manual steps in todo.md, or adapt the script for your OS.'
	fi

	if [ -z "${HOME:-}" ]; then
		die_step 'Preflight' 'HOME is not set; cannot resolve install directories.' \
			'export HOME=/home/<your-user>'
	fi

	local missing=0
	if ! command -v curl >/dev/null 2>&1; then
		warn 'curl is required but was not found.'
		missing=1
	fi
	if ! command -v go >/dev/null 2>&1; then
		warn 'go is required to build revlang but was not found.'
		missing=1
	fi
	if ! command -v install >/dev/null 2>&1; then
		warn 'install (coreutils) is required but was not found.'
		missing=1
	fi

	if [ "$missing" -ne 0 ]; then
		die_step 'Preflight' 'One or more required tools are missing.' \
			'Debian/Ubuntu: sudo apt install curl golang-go coreutils' \
			'Fedora:        sudo dnf install curl golang coreutils' \
			'Arch:          sudo pacman -S curl go coreutils' \
			'Or install Go from: https://go.dev/dl/'
	fi

	ok "Linux detected; curl, go and install are available."
}

ensure_llama() {
	step 2 'Checking llama.cpp (llama)…'

	if command -v llama >/dev/null 2>&1 && llama --version >/dev/null 2>&1; then
		ok "llama already installed: $(llama --version 2>&1 | head -n 1)"
		return 0
	fi

	info 'llama not found; downloading the official installer…'

	local installer rc=0
	installer="$(mktemp)" || die_step 'llama installation' \
		'Could not create a temporary file for the installer.' \
		'curl -LsSf '"$LLAMA_INSTALL_URL"' | sh'

	if ! curl -fLsS --retry 3 --retry-delay 2 -o "$installer" "$LLAMA_INSTALL_URL"; then
		rm -f -- "$installer"
		die_step 'llama installation' "Failed to download $LLAMA_INSTALL_URL" \
			"curl -LsSf $LLAMA_INSTALL_URL | sh" \
			'If the URL is unavailable, build llama.cpp from source: https://github.com/ggml-org/llama.cpp'
	fi

	info 'Running the llama.app installer (it may download a platform-specific binary)…'
	sh "$installer" || rc=$?
	rm -f -- "$installer"

	if [ "$rc" -ne 0 ]; then
		die_step 'llama installation' \
			"The llama.app installer failed (exit $rc). It exits 111 when no prebuilt binary matches your system." \
			"curl -LsSf $LLAMA_INSTALL_URL | sh" \
			'export PATH="$HOME/.local/bin:$PATH"' \
			'If no prebuilt binary exists, compile llama.cpp from source: https://github.com/ggml-org/llama.cpp'
	fi

	# The installer places the binary in ~/.local/bin, which may not be on PATH
	# in the current shell yet.
	export PATH="$LOCAL_BIN:$PATH"

	if ! command -v llama >/dev/null 2>&1 || ! llama --version >/dev/null 2>&1; then
		die_step 'llama installation' \
			"The installer finished but 'llama' is still not runnable." \
			'export PATH="$HOME/.local/bin:$PATH"' \
			'Verify with: llama --version' \
			'If missing, install llama.cpp from source: https://github.com/ggml-org/llama.cpp'
	fi

	ok "llama installed: $(llama --version 2>&1 | head -n 1)"
}

remote_model_size() {
	hf_curl -fsSIL --retry 2 --max-time 30 "$MODEL_URL" 2>/dev/null |
		tr -d '\r' |
		awk 'tolower($1) == "content-length:" { v = $2 } END { print v }'
}

model_is_valid() {
	local file="$1" expected="${2:-}"

	[ -s "$file" ] || return 1

	local magic
	magic="$(head -c 4 -- "$file" 2>/dev/null)" || return 1
	[ "$magic" = "GGUF" ] || return 1

	if [ -n "$expected" ]; then
		local actual
		actual="$(stat -c %s -- "$file" 2>/dev/null)" || return 1
		[ "$actual" = "$expected" ] || return 1
	fi

	return 0
}

ensure_model() {
	step 3 'Installing the Qwen2.5-3B-Instruct model…'

	local dir
	dir="$(dirname -- "$MODEL_PATH")"
	if ! mkdir -p -- "$dir"; then
		die_step 'model installation' "Could not create directory $dir" \
			"mkdir -p \"$dir\""
	fi

	local expected
	expected="$(remote_model_size || true)"
	if [ -z "$expected" ]; then
		warn 'Could not determine the remote model size; validating GGUF header only.'
	fi

	if [ "$FORCE" -eq 0 ] && model_is_valid "$MODEL_PATH" "$expected"; then
		ok "Model already present: $MODEL_PATH"
		return 0
	fi

	if [ -e "$MODEL_PATH" ] && [ "$FORCE" -eq 0 ]; then
		warn "Existing model at $MODEL_PATH failed validation; re-downloading."
	fi

	local part="${MODEL_PATH}.part"
	if [ "$FORCE" -eq 1 ]; then
		rm -f -- "$part"
	fi

	local curl_args=(-fL --retry 3 --retry-delay 2 --progress-bar -o "$part")
	if [ -s "$part" ]; then
		info "Resuming partial download: $part"
		curl_args+=(-C -)
	fi

	info "Downloading ~2.0 GB from Hugging Face…"
	local rc=0
	hf_curl "${curl_args[@]}" "$MODEL_URL" || rc=$?

	if [ "$rc" -ne 0 ]; then
		die_step 'model installation' \
			"Download failed (curl exit $rc). Partial file kept at $part for resuming." \
			"mkdir -p \"$dir\"" \
			"curl -L -o \"$MODEL_PATH\" \"$MODEL_URL\"" \
			"Or resume: curl -C - -L -o \"$part\" \"$MODEL_URL\""
	fi

	if ! model_is_valid "$part" "$expected"; then
		local actual
		actual="$(stat -c %s -- "$part" 2>/dev/null || echo unknown)"
		die_step 'model installation' \
			"Downloaded file failed validation (expected GGUF, size ${expected:-unknown}, got ${actual})." \
			"rm -f \"$part\"" \
			"curl -L -o \"$MODEL_PATH\" \"$MODEL_URL\""
	fi

	if ! mv -f -- "$part" "$MODEL_PATH"; then
		die_step 'model installation' "Could not move $part into place." \
			"mv \"$part\" \"$MODEL_PATH\""
	fi

	ok "Model installed: $MODEL_PATH ($(du -h -- "$MODEL_PATH" 2>/dev/null | cut -f 1))"
}

build_revlang() {
	step 4 'Building revlang…'

	local out="$PROJECT_DIR/revlang"
	if ! (cd -- "$PROJECT_DIR" && go build -o "$out" .); then
		die_step 'revlang build' 'go build failed.' \
			"cd \"$PROJECT_DIR\"" \
			'go build -o revlang .' \
			'Check your toolchain with: go version'
	fi

	if [ ! -x "$out" ]; then
		die_step 'revlang build' "Build finished but $out is not executable." \
			"cd \"$PROJECT_DIR\" && go build -o revlang ."
	fi

	ok "Built $out"
}

install_revlang() {
	step 5 'Installing revlang globally…'

	if ! mkdir -p -- "$LOCAL_BIN"; then
		die_step 'revlang install' "Could not create $LOCAL_BIN" \
			"mkdir -p \"$LOCAL_BIN\""
	fi

	if ! install -m 0755 "$PROJECT_DIR/revlang" "$LOCAL_BIN/revlang"; then
		die_step 'revlang install' "Could not install to $LOCAL_BIN/revlang" \
			"install -m 0755 \"$PROJECT_DIR/revlang\" \"$LOCAL_BIN/revlang\""
	fi

	ok "Installed $LOCAL_BIN/revlang"

	case ":$PATH:" in
	*":$LOCAL_BIN:"*) ;;
	*)
		warn "$LOCAL_BIN is not on your PATH. Add it with:"
		printf '         export PATH="$HOME/.local/bin:$PATH"\n' >&2
		;;
	esac
}

summary() {
	printf '\n%sInstallation complete%s\n' "$C_OK" "$C_OFF" >&2
	printf '  llama:  %s\n' "$(llama --version 2>&1 | head -n 1)" >&2
	printf '  model:  %s\n' "$MODEL_PATH" >&2
	printf '  binary: %s\n' "$LOCAL_BIN/revlang" >&2
	printf '\nTry it:\n  revlang %s\n' "$PROJECT_DIR/sample.txt" >&2
}

main() {
	parse_args "$@"
	preflight
	ensure_llama
	ensure_model
	build_revlang
	install_revlang
	summary
}

main "$@"
