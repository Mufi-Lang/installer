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
    printf "Usage: %s%s%s {install|update|remove|install-version|list-versions}\n\n" "$BOLD" "$0" "$NC"
    printf "Commands:\n"
    printf "  install              Install latest MufiZ and MufiZUp\n"
    printf "  update               Update to latest version\n"
    printf "  remove               Uninstall MufiZ\n"
    printf "  install-version VER  Install specific version (e.g., 1.2.3 or v1.2.3)\n"
    printf "  list-versions        List available versions\n"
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

check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        print_error "This command needs permission to write to $BIN_DIR. Run it with sudo."
        exit 1
    fi
}

check_dependencies() {
    local missing_deps=""
    for cmd in curl unzip grep sed mktemp; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing_deps="$missing_deps $cmd"
        fi
    done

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
    local version
    version=$(curl -fsSL --max-time 30 https://api.github.com/repos/Mufi-Lang/MufiZ/releases/latest |
    grep -o '"tag_name": "v[^"]*' | cut -d'"' -f4) || {
        print_error "Failed to fetch latest version from GitHub"
        exit 1
    }

    if ! validate_version_format "$version" >/dev/null; then
        print_error "Could not determine latest version"
        exit 1
    fi

    echo "$version"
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
    local version="$1"
    local api_url="https://api.github.com/repos/Mufi-Lang/MufiZ/releases"

    # Add 'v' prefix if not present
    if ! echo "$version" | grep -q '^v'; then
        version="v$version"
    fi

    local exists
    exists=$(curl -fsSL --max-time 30 "$api_url" | grep -o "\"tag_name\": \"$version\"" | head -1) || {
        print_error "Failed to check version availability"
        exit 1
    }

    if [ -z "$exists" ]; then
        return 1
    fi

    return 0
}

get_available_versions() {
    local api_url="https://api.github.com/repos/Mufi-Lang/MufiZ/releases"

    curl -fsSL --max-time 30 "$api_url" | \
    grep -o '"tag_name": "v[^"]*"' | \
    cut -d'"' -f4 | \
    sort -V || {
        print_error "Failed to fetch available versions"
        exit 1
    }
}

get_current_version() {
    if [ ! -x "$BIN_DIR/mufiz" ]; then
        printf '%s\n' not_installed
        return
    fi
    local version
    version=$("$BIN_DIR/mufiz" --version 2>&1 |
        sed -n 's/^MufiZ v\([^ ]*\).*$/\1/p' | head -n 1)
    printf '%s\n' "${version:-unknown}"
}

get_target() {
    if [ "$OS" = "Windows_NT" ]; then
        echo "x86_64-windows"
        return
    fi

    case $(uname -sm) in
        "Darwin x86_64")
            if [ "$(sysctl -in sysctl.proc_translated 2>/dev/null || :)" = "1" ]; then
                echo "aarch64-macos"
            else
                echo "x86_64-macos"
            fi ;;
        "Darwin arm64") echo "aarch64-macos" ;;
        "Linux aarch64")
            if grep -q "ID=alpine" "/etc/os-release" 2>/dev/null; then
                echo "aarch64-linux-musl"
            else
                echo "aarch64-linux"
            fi ;;
        "Linux armv6l") echo "arm-linux-gnueabihf" ;;
        "Linux armv7l") echo "arm-linux-gnueabihf" ;;
        "Linux s390x") echo "s390x-linux" ;;
        "Linux ppc64le") echo "powerpc64le-linux" ;;
        "Linux riscv64") echo "riscv64-linux" ;;
        *)
            if grep -q "ID=alpine" "/etc/os-release" 2>/dev/null; then
                echo "x86_64-linux-musl"
            else
                echo "x86_64-linux"
            fi ;;
    esac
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

install_mufiz() {
    local version="$1" target uri temp_zip="$TEMP_DIR/mufiz.zip" binary
    target=$(get_target)
    uri="https://github.com/Mufi-Lang/MufiZ/releases/download/v${version}/mufiz_${version}_${target}.zip"

    print_step "Downloading MufiZ v${version} for ${target}"
    download_with_retry "$uri" "$temp_zip" || return 1
    local binary_name=mufiz
    if [ "$target" = "x86_64-windows" ]; then binary_name=mufiz.exe; fi
    binary="$TEMP_DIR/$binary_name"
    if ! unzip -p "$temp_zip" "$binary_name" > "$binary"; then
        print_error "Failed to extract $binary_name from the release archive."
        return 1
    fi
    if [ ! -s "$binary" ] || ! chmod 755 "$binary" ||
       ! "$binary" --version >/dev/null 2>&1; then
        print_error "The MufiZ binary for $target is missing or cannot run on this system."
        return 1
    fi

    mkdir -p "$BIN_DIR" || return 1
    STAGE_DIR=$(mktemp -d "$BIN_DIR/.mufiz-install.XXXXXX") || return 1
    cp "$binary" "$STAGE_DIR/mufiz" || return 1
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
       ! mv -f "$STAGE_DIR/mufizup" "$BIN_DIR/mufizup"; then
        print_error "Could not complete installation."
        return 1
    fi
    INSTALL_IN_PROGRESS=0
    print_success "MufiZ v${version} and mufizup installed."
    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) print_warning "Add $BIN_DIR to your shell PATH to run mufiz and mufizup." ;;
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
    latest_version=$(get_latest_version)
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
    if ! check_version_exists "$normalized_version"; then
        print_error "Version v$normalized_version does not exist"
        printf "\n%sHint:%s Use '%s list-versions' to see available versions\n" "$YELLOW" "$NC" "$0"
        exit 1
    fi

    local current_version
    current_version=$(get_current_version)
    if [ "$current_version" = "$normalized_version" ] && [ -x "$BIN_DIR/mufizup" ]; then
        print_success "MufiZ v$normalized_version and mufizup are already installed."
        return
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

    if [ "v$current_version" = "$latest_version" ] && [ -x "$BIN_DIR/mufizup" ]; then
        print_success "MufiZ is already up to date (v${current_version})"
        exit 0
    fi

    print_step "Updating from v${current_version} to ${latest_version}"
    install_mufiz "${latest_version#v}"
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

    case "$1" in
        "install") check_root; cmd_install ;;
        "update") check_root; cmd_update ;;
        "remove") check_root; cmd_remove ;;
        "install-version") check_root; cmd_install_version "$2" ;;
        "list-versions") check_dependencies; cmd_list_versions ;;
        -h|--help|help) print_usage ;;
        *) print_usage; exit 1 ;;
    esac

}

main "$@"
