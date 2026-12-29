#!/usr/bin/env bash
set -u

CHECK_CONTAINER=false
for arg in "$@"; do
    case "$arg" in
        --check-container) CHECK_CONTAINER=true ;;
        -h|--help)
            echo "Usage: $(basename "$0") [--check-container]"
            exit 0
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECTS_DIR="${SDD_PROJECTS_DIR:-}"
INFRA_DIR="${SDD_INFRA_DIR:-$SCRIPT_DIR}"

print_status() {
    local label="$1"
    local status="$2"
    local detail="${3:-}"
    local color="\033[0m"

    case "$status" in
        OK)      color="\033[32m" ;;
        WARN)    color="\033[33m" ;;
        MISSING) color="\033[31m" ;;
    esac

    if [[ -n "$detail" ]]; then
        printf "${color}[%-7s]\033[0m %-28s -> %s\n" "$status" "$label" "$detail"
    else
        printf "${color}[%-7s]\033[0m %-28s\n" "$status" "$label"
    fi
}

echo -e "\033[36m=== SDD Local AI Environment Check (Linux / WSL2) ===\033[0m"

# 1. Environment Variables & Directories
echo -e "\n\033[1m1. Environment Variables & Paths\033[0m"
if [[ -n "$PROJECTS_DIR" ]]; then
    if [[ -d "$PROJECTS_DIR" ]]; then
        print_status "SDD_PROJECTS_DIR" "OK" "$PROJECTS_DIR"
    else
        print_status "SDD_PROJECTS_DIR" "WARN" "$PROJECTS_DIR (defined, directory not created yet)"
    fi
else
    print_status "SDD_PROJECTS_DIR" "MISSING" "Not set. Add 'export SDD_PROJECTS_DIR=\"\$HOME/projetos/SDD-projects\"' to ~/.bashrc"
fi

if [[ -n "${SDD_INFRA_DIR:-}" ]]; then
    if [[ -d "$INFRA_DIR" ]]; then
        print_status "SDD_INFRA_DIR" "OK" "$INFRA_DIR"
    else
        print_status "SDD_INFRA_DIR" "WARN" "$INFRA_DIR (defined, directory not found)"
    fi
else
    print_status "SDD_INFRA_DIR" "WARN" "Not set (falling back to $SCRIPT_DIR)"
fi

SH_SCRIPT="$INFRA_DIR/new-service.sh"
if [[ -f "$SH_SCRIPT" ]]; then
    if [[ -x "$SH_SCRIPT" ]]; then
        print_status "new-service.sh" "OK" "$SH_SCRIPT (executable)"
    else
        print_status "new-service.sh" "WARN" "$SH_SCRIPT (missing +x permission; run chmod +x)"
    fi
else
    print_status "new-service.sh" "MISSING" "Expected at $SH_SCRIPT"
fi

if [[ -n "$PROJECTS_DIR" && -d "$PROJECTS_DIR/_shared-contracts" ]]; then
    print_status "_shared-contracts" "OK" "$PROJECTS_DIR/_shared-contracts"
else
    print_status "_shared-contracts" "WARN" "Will be created automatically on first new-service.sh run"
fi

# 2. Core CLIs
echo -e "\n\033[1m2. Core Tooling & CLIs\033[0m"
for tool in git node npm openspec code; do
    if command -v "$tool" >/dev/null 2>&1; then
        ver="$("$tool" --version 2>/dev/null | head -n 1)"
        print_status "$tool" "OK" "$ver"
    else
        print_status "$tool" "MISSING" "Not found in PATH"
    fi
done

RUNTIME=""
if command -v podman >/dev/null 2>&1; then
    RUNTIME="podman"
    ver="$(podman --version 2>/dev/null | head -n 1)"
    print_status "podman" "OK" "$ver"
fi
if command -v docker >/dev/null 2>&1; then
    [[ -z "$RUNTIME" ]] && RUNTIME="docker"
    ver="$(docker --version 2>/dev/null | head -n 1)"
    print_status "docker" "OK" "$ver"
fi
if [[ -z "$RUNTIME" ]]; then
    print_status "container-runtime" "MISSING" "Neither podman nor docker found in PATH"
fi

# 3. Language Toolchains
echo -e "\n\033[1m3. Language Toolchains (Optional per Stack)\033[0m"
check_lang() {
    local label="$1"
    local cmd="$2"
    local flag="$3"
    if command -v "$cmd" >/dev/null 2>&1; then
        ver="$("$cmd" "$flag" 2>&1 | head -n 1)"
        print_status "$label" "OK" "$ver"
    else
        print_status "$label" "WARN" "Not installed (needed only if using this stack)"
    fi
}

check_lang "C# (.NET SDK)" "dotnet" "--version"
check_lang "Rust (cargo)"  "cargo"  "--version"
check_lang "Java (java)"   "java"   "-version"
check_lang "Maven (mvn)"   "mvn"    "--version"
check_lang "Python"        "python3" "--version"
check_lang "Pytest"        "pytest" "--version"

# 4. Optional Open Terminal Container Mount Verification
if [[ "$CHECK_CONTAINER" == "true" && -n "$RUNTIME" ]]; then
    echo -e "\n\033[1m4. Open Terminal Container Mount (/workspace)\033[0m"
    OT_CONTAINER="$($RUNTIME ps --format '{{.Names}}' 2>/dev/null | grep -i 'terminal' | head -n 1 || true)"
    if [[ -n "$OT_CONTAINER" ]]; then
        if $RUNTIME exec "$OT_CONTAINER" ls -la /workspace >/dev/null 2>&1; then
            print_status "Container ($OT_CONTAINER)" "OK" "/workspace is mounted and accessible"
        else
            print_status "Container ($OT_CONTAINER)" "MISSING" "Running, but /workspace is not accessible"
        fi
    else
        print_status "Open Terminal" "WARN" "No running container matching '*terminal*' found"
    fi
fi

echo -e "\n\033[36mCheck complete.\033[0m"
