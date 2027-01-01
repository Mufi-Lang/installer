#!/bin/sh
# Copyright 2024 Mustafif Khan, MoKa Reads. All rights reserved. GPL v2.0 license.
set -e

ANSI() {
    printf "\033[%sm" "$1"
}

RED="$(ANSI "31")"
GREEN="$(ANSI "32")"
BLUE="$(ANSI "34")"
YELLOW="$(ANSI "33")"
BOLD="$(ANSI "1")"
NC="$(ANSI "0")"

BIN_DIR="/usr/local/bin"
INSTALLER_URL="https://install.mufi-lang.org/installer.sh"
TEMP_DIR=""
STAGE_DIR=""
BACKUP_DIR=""
INSTALL_IN_PROGRESS=0
SYSTEM_INSTALL=0

print_banner() {
    if [ -t 1 ] && [ -n "${TERM:-}" ]; then clear || :; fi
    cat << "EOF"
 __  ___       ______ _  ____
|  \/  |      |  ___(_)/_   |
| .  . |_   _ | |_  | |  /  /
| |\/| | | | ||  _| | | /  /
| |  | | |_| || |   | |/  /__
\_|  |_/\__,_|\_|   |_/____/

EOF
    printf "\n%sMufiZ Manager%s - Install, Update, Remove\n\n" "$BLUE" "$NC"
}

print_usage() {
    printf "Usage: %s%s%s [--system] {install|update|remove|install-version|uninstall-version|list|list-versions}\n\n" "$BOLD" "$0" "$NC"
    printf "  --system             Use /usr/local/bin (needs sudo) instead of ~/.local/bin\n\n"
    printf "Commands:\n"
    printf "  install              Install latest MufiZ and MufiZUp\n"
    printf "  update               Update to latest version\n"
    printf "  remove               Uninstall MufiZ\n"
    printf "  install-version VER  Install specific version (e.g., 1.2.3 or v1.2.3)\n"
    printf "  list-versions        List available versions\n"
    printf "  list                 List installed toolchains\n"
    printf "  uninstall-version V  Delete an installed toolchain\n"
}

print_step() {
    printf "%s==>%s %s%s%s\n" "$BLUE" "$NC" "$BOLD" "$1" "$NC"
}

print_success() {
    printf "%s✓%s %s\n" "$GREEN" "$NC" "$1"
}

print_error() {
    printf "%s✗%s %s\n" "$RED" "$NC" "$1" >&2
}

print_warning() {
    printf "%s⚠%s %s\n" "$YELLOW" "$NC" "$1"
}

check_permissions() {
    if [ "$SYSTEM_INSTALL" -eq 1 ]; then
        if [ "$(id -u)" -ne 0 ]; then
            print_error "A system install writes to $BIN_DIR. Run it with sudo."
            exit 1
        fi
    elif [ -n "${SUDO_UID:-}" ]; then
        print_error "Run without sudo, or add --system to use /usr/local/bin."
        exit 1
    fi
}

check_dependencies() {
    local missing_deps=""
    for cmd in curl unzip grep sed awk mktemp; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing_deps="$missing_deps $cmd"
        fi
    done

    if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then
        missing_deps="$missing_deps sha256sum"
    fi

    if [ -n "$missing_deps" ]; then
        print_error "Missing dependencies:$missing_deps"
        exit 1
    fi
}

check_process_running() {
    if pgrep -x mufiz >/dev/null 2>&1; then
        print_error "Stop running MufiZ processes before changing the installation."
        exit 1
    fi
}

create_temp_dir() {
    TEMP_DIR=$(mktemp -d -t mufiz.XXXXXX) || {
        print_error "Failed to create temporary directory"
        exit 1
    }
}

create_backup() {
    local name
    BACKUP_DIR="$STAGE_DIR/backup"
    mkdir "$BACKUP_DIR" || return 1
    for name in mufiz mufizup; do
        if [ -e "$BIN_DIR/$name" ] || [ -L "$BIN_DIR/$name" ]; then
            if [ -d "$BIN_DIR/$name" ]; then
                print_error "$BIN_DIR/$name is a directory."
                return 1
            fi
            cp -Pp "$BIN_DIR/$name" "$BACKUP_DIR/$name" || return 1
        fi
    done
}

restore_backup() {
    local name failed=0
    for name in mufiz mufizup; do
        if [ -e "$BACKUP_DIR/$name" ] || [ -L "$BACKUP_DIR/$name" ]; then
            mv -f "$BACKUP_DIR/$name" "$BIN_DIR/$name" || failed=1
        else
            rm -f "$BIN_DIR/$name" || failed=1
        fi
    done
    if [ "$failed" -ne 0 ]; then
        print_error "Could not restore the installation. Remaining backups are in $BACKUP_DIR."
        return 1
    fi
    print_warning "Restored the previous installation state."
}

get_latest_version() {
    local url
    url=$(curl -fsSL --max-time 30 -o /dev/null -w '%{url_effective}' \
        "https://github.com/Mufi-Lang/MufiZ/releases/latest") || url=""
    case "${url##*/}" in
        v[0-9]*) echo "${url##*/}" ;;
        *) print_error "Could not find the latest MufiZ release." >&2
           return 1 ;;
    esac
}

validate_version_format() {
    local version="$1"

    # Remove 'v' prefix if present
    version="${version#v}"

    # Check if version matches semantic versioning pattern
    if ! echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.-]+)?$'; then
        return 1
    fi

    echo "$version"
}

check_version_exists() {
    curl -fsSL --max-time 30 -o /dev/null \
        "https://github.com/Mufi-Lang/MufiZ/releases/tag/v$1" 2>/dev/null
}

get_available_versions() {
    local api_url="https://api.github.com/repos/Mufi-Lang/MufiZ/releases?per_page=100"

    curl -fsSL --max-time 30 "$api_url" | \
    grep -o '"tag_name": "v[^"]*"' | \
    cut -d'"' -f4 | \
    sort -V || {
        print_error "Failed to fetch available versions"
        exit 1
    }
}

run_as_owner() {
    if [ -n "${SUDO_UID:-}" ]; then
        case "$SUDO_UID" in *[!0-9]*) return 1 ;; esac
        sudo -n -H -u "#$SUDO_UID" -- "$@"
    else
        "$@"
    fi
}

get_legacy_version() {
    local version
    [ -x "$BIN_DIR/mufiz" ] && ! grep -aq '^# MufiZ toolchain launcher$' "$BIN_DIR/mufiz" || return 1
    version=$(run_as_owner "$BIN_DIR/mufiz" --version 2>&1 |
        sed -n 's/^MufiZ v\([^ ]*\).*$/\1/p' | head -n 1)
    validate_version_format "$version"
}

get_current_version() {
    local version
    version=$(run_as_owner sh -c '
        [ -n "${HOME:-}" ] && [ -r "$HOME/.mufiz/default" ] &&
            cat "$HOME/.mufiz/default"
    ') || version=""
    if validate_version_format "$version" >/dev/null; then
        printf '%s\n' "$version"
    else
        get_legacy_version || printf '%s\n' not_installed
    fi
}

toolchain_is_installed() {
    run_as_owner sh -c '
        [ -n "${HOME:-}" ] || exit 1
        binary="$HOME/.mufiz/toolchains/$1/mufiz"
        [ -x "$binary" ] || exit 1
        report=$("$binary" --version 2>&1) || exit 1
        case "$report" in "MufiZ v$1 "*) exit 0 ;; *) exit 1 ;; esac
    ' sh "$1"
}

store_toolchain() {
    run_as_owner sh -c '
        set -eu
        : "${HOME:?No home directory for the toolchains}"
        directory="$HOME/.mufiz/toolchains/$1"
        mkdir -p "$directory"
        temporary=$(mktemp "$directory/.mufiz.XXXXXX")
        trap "rm -f \"\$temporary\"" EXIT
        cat > "$temporary"
        chmod 755 "$temporary"
        "$temporary" --version >/dev/null 2>&1
        mv -f "$temporary" "$directory/mufiz"
    ' sh "$1" < "$2"
}

select_toolchain() {
    run_as_owner sh -c '
        set -eu
        : "${HOME:?No home directory for the toolchains}"
        temporary=$(mktemp "$HOME/.mufiz/.default.XXXXXX")
        trap "rm -f \"\$temporary\"" EXIT
        printf "%s\n" "$1" > "$temporary"
        mv -f "$temporary" "$HOME/.mufiz/default"
    ' sh "$1"
}

stage_launcher() {
    cat > "$1" <<'LAUNCHER'
#!/bin/sh
# MufiZ toolchain launcher
if [ -n "${HOME:-}" ] && [ -r "$HOME/.mufiz/default" ] &&
    IFS= read -r version < "$HOME/.mufiz/default" &&
    printf '%s\n' "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.-]+)?$'; then
    compiler="$HOME/.mufiz/toolchains/$version/mufiz"
    if [ -x "$compiler" ]; then exec "$compiler" "$@"; fi
fi
printf '%s\n' "No MufiZ toolchain selected. Rerun the installer or run mufizup install." >&2
exit 1
LAUNCHER
    chmod 755 "$1"
}

get_target() {
    local arch libc=""
    if [ -f /etc/os-release ] && grep -q '^ID=alpine' /etc/os-release; then libc="-musl"; fi
    case "$(uname -sm)" in
        "Darwin x86_64")
            if [ "$(sysctl -in sysctl.proc_translated 2>/dev/null || :)" = "1" ]; then
                echo "aarch64-macos"
            else
                echo "x86_64-macos"
            fi
            return ;;
        "Darwin arm64") echo "aarch64-macos"; return ;;
        "Linux x86_64") arch=x86_64 ;;
        "Linux i386"|"Linux i686") arch=x86 ;;
        "Linux aarch64"|"Linux arm64") arch=aarch64 ;;
        "Linux armv6l"|"Linux armv7l")
            if [ -n "$libc" ]; then echo "arm-linux-musleabihf"; else echo "arm-linux-gnueabihf"; fi
            return ;;
        "Linux ppc64le") arch=powerpc64le ;;
        "Linux riscv64") arch=riscv64 ;;
        *)
            print_error "Unsupported platform: $(uname -sm)"
            return 1 ;;
    esac
    echo "$arch-linux$libc"
}

verify_checksum() {
    local version="$1" asset="$2" file="$3" release expected actual
    release=$(curl -fsSL --max-time 30 "https://api.github.com/repos/Mufi-Lang/MufiZ/releases/tags/v$version") || {
        print_error "Could not fetch the checksum for $asset."
        return 1
    }
    expected=$(printf '%s\n' "$release" | awk -v name="\"name\": \"$asset\"" '
        index($0, name) { found = 1 }
        found && /"digest":/ { print; exit }' |
        sed -n 's/.*"sha256:\([0-9a-f]*\)".*/\1/p')
    if [ -z "$expected" ]; then
        print_warning "No published checksum for $asset. Skipping verification."
        return 0
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum "$file")
    else
        actual=$(shasum -a 256 "$file")
    fi
    if [ "${actual%% *}" != "$expected" ]; then
        print_error "Checksum mismatch for $asset."
        return 1
    fi
    print_success "Checksum verified"
}

validate_download() {
    local file="$1"

    # Check if file exists and is not empty
    if [ ! -f "$file" ] || [ ! -s "$file" ]; then
        print_error "Downloaded file is missing or empty"
        return 1
    fi

    # Check if it's a valid zip file
    if ! unzip -t "$file" >/dev/null 2>&1; then
        print_error "Downloaded file is not a valid zip archive"
        return 1
    fi

    return 0
}

download_with_retry() {
    local url="$1"
    local output="$2"
    local max_retries=3
    local retry=0

    while [ $retry -lt $max_retries ]; do
        print_step "Downloading (attempt $((retry + 1))/$max_retries)"

        if curl --fail --location --progress-bar --max-time 300 \
               --output "$output" "$url" 2>/dev/null; then
            if validate_download "$output"; then
                return 0
            fi
            rm -f "$output"
        fi

        retry=$((retry + 1))
        if [ $retry -lt $max_retries ]; then
            print_warning "Download failed, retrying in 2 seconds..."
            sleep 2
        fi
    done

    print_error "Failed to download after $max_retries attempts"
    return 1
}

stage_manager() {
    local destination="$1"
    case "${0##*/}" in
        sh|-sh|bash|-bash|dash|-dash|zsh|-zsh|ksh|-ksh|ash|-ash)
            # A shell reading stdin has no installer file to copy.
            curl --fail --location --silent --show-error --max-time 30 \
                --output "$destination" "$INSTALLER_URL" || return 1
            ;;
        *)
            if [ ! -f "$0" ] || ! cp "$0" "$destination"; then
                print_error "Could not copy the installer from $0."
                return 1
            fi
            ;;
    esac
    [ -s "$destination" ] && grep -q '^#!.*sh' "$destination" &&
        sh -n "$destination" && chmod 755 "$destination"
}

cache_wasm_compiler() {
    local version="$1"
    local wasm="$HOME/.mufiz/compilers/$version/mufiz.wasm"
    if [ -n "${SUDO_UID:-}" ]; then
        wasm="$(run_as_owner sh -c 'printf %s "$HOME"')/.mufiz/compilers/$version/mufiz.wasm"
    fi
    local cached=0
    if [ -f "$wasm" ]; then cached=1; fi
    if ! run_as_owner sh -s -- "$version" <<'CACHE_SCRIPT'
set -eu
version="$1"
: "${HOME:?No home directory for the compiler cache}"
umask 022
cache_dir="$HOME/.mufiz/compilers/$version"
destination="$cache_dir/mufiz.wasm"

valid_wasm() {
    [ -f "$1" ] &&
        [ "$(od -An -tx1 -N8 "$1" | tr -d '[:space:]')" = "0061736d01000000" ]
}

if valid_wasm "$destination"; then exit 0; fi
mkdir -p "$cache_dir"
temporary=$(mktemp "$cache_dir/.mufiz.wasm.XXXXXX")
trap 'rm -f "$temporary"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

url="https://github.com/Mufi-Lang/MufiZ/releases/download/v$version/mufiz.wasm"
curl --fail --location --silent --show-error --retry 2 --max-time 60 --output "$temporary" "$url"
if ! valid_wasm "$temporary"; then
    printf '%s\n' 'Downloaded compiler is not a valid WASM binary.' >&2
    exit 1
fi

mv -f "$temporary" "$destination"
printf 'Cached MufiZ v%s WASM in %s\n' "$version" "$cache_dir"
CACHE_SCRIPT
    then
        print_warning "Could not cache MufiZ v$version WASM. Some releases do not publish it."
    elif [ "$cached" -eq 0 ] && ! verify_checksum "$version" mufiz.wasm "$wasm"; then
        run_as_owner rm -f "$wasm"
    fi
}

install_mufiz() {
    local version="$1" target uri temp_zip="$TEMP_DIR/mufiz.zip" binary
    if toolchain_is_installed "$version"; then
        print_step "Reusing cached MufiZ v$version"
    elif [ "$(get_legacy_version)" = "$version" ]; then
        print_step "Migrating installed MufiZ v$version into the toolchain store"
        store_toolchain "$version" "$BIN_DIR/mufiz" || return 1
    else
        target=$(get_target) || return 1
        uri="https://github.com/Mufi-Lang/MufiZ/releases/download/v${version}/mufiz_${version}_${target}.zip"

        print_step "Downloading MufiZ v${version} for ${target}"
        download_with_retry "$uri" "$temp_zip" || return 1
        verify_checksum "$version" "mufiz_${version}_${target}.zip" "$temp_zip" || return 1
        local binary_name=mufiz
        if [ "$target" = "x86_64-windows" ]; then binary_name=mufiz.exe; fi
        binary="$TEMP_DIR/$binary_name"
        if ! unzip -p "$temp_zip" "$binary_name" > "$binary" ||
           ! [ -s "$binary" ] || ! store_toolchain "$version" "$binary"; then
            print_error "Could not install the MufiZ toolchain for $target."
            return 1
        fi
    fi

    mkdir -p "$BIN_DIR" || return 1
    STAGE_DIR=$(mktemp -d "$BIN_DIR/.mufiz-install.XXXXXX") || return 1
    stage_launcher "$STAGE_DIR/mufiz" || return 1
    if ! stage_manager "$STAGE_DIR/mufizup"; then
        print_error "Could not prepare the mufizup manager. Try downloading the installer to a file first."
        return 1
    fi
    if ! create_backup; then
        print_error "Could not back up the existing installation."
        return 1
    fi

    print_step "Installing MufiZ and mufizup to $BIN_DIR"
    INSTALL_IN_PROGRESS=1
    if ! mv -f "$STAGE_DIR/mufiz" "$BIN_DIR/mufiz" ||
       ! mv -f "$STAGE_DIR/mufizup" "$BIN_DIR/mufizup" ||
       ! select_toolchain "$version"; then
        print_error "Could not complete installation."
        return 1
    fi
    INSTALL_IN_PROGRESS=0
    cache_wasm_compiler "$version"
    print_success "MufiZ v${version} and mufizup installed."
    if [ "$SYSTEM_INSTALL" -eq 0 ] && [ -e /usr/local/bin/mufizup ]; then
        print_warning "An older system install may take priority. Remove it with: sudo /usr/local/bin/mufizup remove"
    fi
    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) print_warning "Add $BIN_DIR to your PATH by putting this line in your shell profile:"
           printf '  export PATH="%s:$PATH"\n' "$BIN_DIR" ;;
    esac
}

remove_mufiz() {
    local bin_dir="$BIN_DIR"
    local removed_something=0

    if [ -f "$bin_dir/mufiz" ]; then
        if rm "$bin_dir/mufiz" 2>/dev/null; then
            print_success "MufiZ binary removed"
            removed_something=1
        else
            print_error "Failed to remove MufiZ binary (check permissions)"
            exit 1
        fi
    fi

    if [ -f "$bin_dir/mufizup" ]; then
        if rm "$bin_dir/mufizup" 2>/dev/null; then
            print_success "mufizup manager removed"
            removed_something=1
        else
            print_warning "Failed to remove mufizup manager"
        fi
    fi

    if [ $removed_something -eq 0 ]; then
        print_warning "MufiZ was not installed or already removed"
    else
        print_success "MufiZ uninstallation completed"
    fi
}

cmd_install() {
    print_step "Installing MufiZ"
    check_dependencies
    check_process_running
    create_temp_dir

    local latest_version
    latest_version=$(get_current_version)
    if [ "$latest_version" = "not_installed" ]; then
        latest_version=$(get_latest_version)
    fi
    install_mufiz "${latest_version#v}"
}

cmd_install_version() {
    local target_version="$1"

    if [ -z "$target_version" ]; then
        print_error "Version not specified. Usage: $0 install-version <version>"
        print_usage
        exit 1
    fi

    print_step "Installing MufiZ version $target_version"
    check_dependencies
    check_process_running
    create_temp_dir

    # Validate and normalize version format
    local normalized_version
    normalized_version=$(validate_version_format "$target_version") || {
        print_error "Invalid version format: $target_version"
        print_error "Expected format: X.Y.Z (e.g., 1.2.3 or v1.2.3)"
        exit 1
    }

    # Check if version exists
    print_step "Checking if version v$normalized_version exists"
    if ! toolchain_is_installed "$normalized_version" && ! check_version_exists "$normalized_version"; then
        print_error "Version v$normalized_version does not exist"
        printf "\n%sHint:%s Use '%s list-versions' to see available versions\n" "$YELLOW" "$NC" "$0"
        exit 1
    fi

    install_mufiz "$normalized_version"
}

cmd_list_versions() {
    print_step "Fetching available versions"

    local versions
    versions=$(get_available_versions)

    if [ -z "$versions" ]; then
        print_error "No versions found or failed to fetch versions"
        exit 1
    fi

    local current_version
    current_version=$(get_current_version)

    printf "\n%sAvailable MufiZ versions:%s\n" "$BOLD" "$NC"
    printf "%s==================================%s\n" "$BLUE" "$NC"

    echo "$versions" | while read -r version; do
        if [ "$current_version" != "not_installed" ] && [ "v$current_version" = "$version" ]; then
            printf "%s%s%s (currently installed)\n" "$GREEN" "$version" "$NC"
        else
            printf "%s\n" "$version"
        fi
    done

    printf "\n%sUsage:%s\n" "$BOLD" "$NC"
    printf "  %s install-version 1.2.3     # Install version 1.2.3\n" "$0"
    printf "  %s install-version v1.2.3    # Install version 1.2.3 (v prefix optional)\n" "$0"
    printf "\n"
}

cmd_update() {
    print_step "Checking for updates"
    check_dependencies
    check_process_running
    create_temp_dir

    local current_version
    current_version=$(get_current_version)
    if [ "$current_version" = "not_installed" ]; then
        print_error "MufiZ is not installed. Use 'install' command instead."
        exit 1
    fi

    local latest_version
    latest_version=$(get_latest_version)

    print_step "Updating from v${current_version} to ${latest_version}"
    install_mufiz "${latest_version#v}"
}

cmd_list() {
    run_as_owner sh -s <<'LIST_SCRIPT'
selected=$(cat "$HOME/.mufiz/default" 2>/dev/null)
found=0
for directory in "$HOME/.mufiz/toolchains"/*/; do
    [ -d "$directory" ] || continue
    version=${directory%/}
    version=${version##*/}
    found=1
    if [ "$version" = "$selected" ]; then
        echo "$version (default)"
    else
        echo "$version"
    fi
done
if [ "$found" -eq 0 ]; then echo "No toolchains installed."; fi
LIST_SCRIPT
}

cmd_uninstall_version() {
    local version
    version=$(validate_version_format "${1:-}") || {
        print_error "Usage: mufizup uninstall-version <version>"
        exit 1
    }
    run_as_owner sh -s -- "$version" <<'UNINSTALL_SCRIPT'
version="$1"
root="${HOME:?No home directory}/.mufiz"
if [ "$(cat "$root/default" 2>/dev/null)" = "$version" ]; then
    echo "$version is the default. Switch with install-version first." >&2
    exit 1
fi
if [ ! -d "$root/toolchains/$version" ] && [ ! -d "$root/compilers/$version" ]; then
    echo "$version is not installed." >&2
    exit 1
fi
rm -rf "$root/toolchains/$version" "$root/compilers/$version" && echo "Uninstalled $version."
UNINSTALL_SCRIPT
}

cmd_remove() {
    print_step "Removing MufiZ"
    check_process_running
    remove_mufiz
}

normal_cleanup() {
    if [ -n "$TEMP_DIR" ]; then rm -rf "$TEMP_DIR"; fi
    if [ "$INSTALL_IN_PROGRESS" -eq 1 ] && ! restore_backup; then return; fi
    if [ -n "$STAGE_DIR" ]; then rm -rf "$STAGE_DIR"; fi
}

trap normal_cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

main() {
    print_banner

    # A mufizup installed in /usr/local/bin keeps managing it.
    if [ "${1:-}" = "--system" ]; then
        SYSTEM_INSTALL=1
        shift
    elif [ "$0" = "/usr/local/bin/mufizup" ]; then
        SYSTEM_INSTALL=1
    fi
    if [ "$SYSTEM_INSTALL" -eq 0 ]; then
        BIN_DIR="${HOME:?No home directory}/.local/bin"
    fi

    case "${1:-}" in
        "install") check_permissions; cmd_install ;;
        "update") check_permissions; cmd_update ;;
        "remove") check_permissions; cmd_remove ;;
        "install-version") check_permissions; cmd_install_version "$2" ;;
        "list") cmd_list ;;
        "uninstall-version") cmd_uninstall_version "${2:-}" ;;
        "list-versions") check_dependencies; cmd_list_versions ;;
        -h|--help|help) print_usage ;;
        *) print_usage; exit 1 ;;
    esac

}

main "$@"
