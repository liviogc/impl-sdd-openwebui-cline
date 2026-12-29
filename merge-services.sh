#!/usr/bin/env bash
set -euo pipefail

NAME=""
MODE=""
TARGET_STACK="rust"
SOURCES=()
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_BASE="$(dirname "$(dirname "$SCRIPT_DIR")")/SDD-projects"
BASE_PATH="${SDD_PROJECTS_DIR:-$DEFAULT_BASE}"
OPEN_VSCODE=false

usage() {
    cat <<EOF
Usage: $(basename "$0") --name <monolith-name> --mode <modular-monolith|tauri-app> --sources <proj1,proj2,...> [options]

Required:
  -n, --name <name>             Target consolidated project name (e.g., app-standalone)
  -m, --mode <mode>             modular-monolith | tauri-app
  -s, --sources <p1,p2,...>     Comma-separated list of source project folders inside \$SDD_PROJECTS_DIR

Optional:
  -t, --target-stack <stack>    csharp | rust | java | nodejs | python (default: rust; forced to rust for tauri-app)
  -b, --base-path <path>        Root directory for projects (default: \$SDD_PROJECTS_DIR)
  -o, --open                    Open target project in VS Code
  -h, --help                    Show this help message
EOF
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--name)
            NAME="$2"
            shift 2
            ;;
        -m|--mode)
            MODE="$2"
            shift 2
            ;;
        -s|--sources)
            IFS=',' read -r -a SOURCES <<< "$2"
            shift 2
            ;;
        -t|--target-stack)
            TARGET_STACK="$2"
            shift 2
            ;;
        -b|--base-path)
            BASE_PATH="$2"
            shift 2
            ;;
        -o|--open)
            OPEN_VSCODE=true
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage
            ;;
    esac
done

if [[ -z "$NAME" || -z "$MODE" || ${#SOURCES[@]} -eq 0 ]]; then
    echo "Error: --name, --mode, and --sources are required." >&2
    usage
fi

case "$MODE" in
    modular-monolith|tauri-app) ;;
    *)
        echo "Error: Invalid mode '$MODE'. Allowed: modular-monolith, tauri-app" >&2
        exit 1
        ;;
esac

if [[ "$MODE" == "tauri-app" ]]; then
    TARGET_STACK="rust"
fi

TARGET_PATH="$BASE_PATH/$NAME"
CONTRACTS_PATH="$BASE_PATH/_shared-contracts"

echo -e "\033[90mUsing Projects Root : $BASE_PATH\033[0m"
echo -e "\033[36mTarget Monolith     : $TARGET_PATH [Mode: $MODE | Stack: $TARGET_STACK]\033[0m"

if [[ -e "$TARGET_PATH" ]]; then
    echo "Error: Target directory '$TARGET_PATH' already exists." >&2
    exit 1
fi

for src in "${SOURCES[@]}"; do
    if [[ ! -d "$BASE_PATH/$src" ]]; then
        echo "Error: Source project '$src' not found at '$BASE_PATH/$src'." >&2
        exit 1
    fi
done

mkdir -p "$TARGET_PATH"

cat <<'EOF' > "$TARGET_PATH/.clineignore"
bin/
obj/
target/
node_modules/
dist/
build/
.expo/
android/
ios/
web-build/
src-tauri/target/
src-tauri/gen/
.venv/
venv/
__pycache__/
.pytest_cache/
.git/
.vs/
.idea/
*.lock
EOF

TEST_CMD=""

if [[ "$MODE" == "modular-monolith" ]]; then
    mkdir -p "$TARGET_PATH/src/shared/event_bus" "$TARGET_PATH/src/shared/persistence" "$TARGET_PATH/tests/integration"
    for src in "${SOURCES[@]}"; do
        mod_slug="$(echo "$src" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
        mkdir -p "$TARGET_PATH/src/modules/$mod_slug"
    done

    case "$TARGET_STACK" in
        csharp) TEST_CMD="dotnet test" ;;
        rust)   TEST_CMD="cargo test" ;;
        java)   TEST_CMD="mvn test" ;;
        nodejs) TEST_CMD="npm test" ;;
        python) TEST_CMD="pytest" ;;
    esac

    if [[ "$TARGET_STACK" == "rust" ]]; then
        CRATE_NAME="$(echo "$NAME" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
        cat <<EOF > "$TARGET_PATH/Cargo.toml"
[package]
name = "$CRATE_NAME"
version = "0.1.0"
edition = "2021"

[dependencies]
tokio = { version = "1", features = ["full"] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
thiserror = "2"
anyhow = "1"
async-trait = "0.1"
EOF

        MOD_DECLS=""
        for src in "${SOURCES[@]}"; do
            mod_slug="$(echo "$src" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
            MOD_DECLS+="    pub mod ${mod_slug};"$'\n'
        done

        cat <<EOF > "$TARGET_PATH/src/main.rs"
pub mod shared;
pub mod modules {
$MOD_DECLS}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    println!("Modular Monolith '$NAME' initialized");
    Ok(())
}
EOF
        : > "$TARGET_PATH/src/shared/mod.rs"
    fi

    cat <<EOF > "$TARGET_PATH/.clinerules"
# Cline Rules - $NAME (Modular Monolith | $TARGET_STACK)

## Architecture Boundaries (Modular Monolith)
- **src/modules/<module-name>/:** Each former microservice lives as an isolated domain module (\`domain\`, \`application/ports\`, \`application/usecases\`, \`adapters\`).
- **Strict Module Encapsulation:** Modules MUST NOT access another module's internal entities or database tables directly. Cross-module calls go ONLY through public \`ports/in\` interfaces or \`src/shared/event_bus/\`.
- **In-Process Replacement:** Replace HTTP clients and external NATS pub/sub from \`../_shared-contracts/\` with direct in-memory trait calls and \`InMemoryEventBus\` inside \`src/shared/\`.

## Workflow (Consolidation Spec -> Cline Execution)
- Read \`openspec/changes/merge-initial/\` (\`proposal.md\`, \`tasks.md\`, and \`source-manifest.md\`) before coding.
- When porting code from a source service, read ONLY the specific source folder \`../<source-service>/src/\` for the module currently being migrated. Do NOT load all source services simultaneously.
- Run \`$TEST_CMD\` after completing each module and fix all errors before moving to the next.
- Keep responses concise.
EOF

elif [[ "$MODE" == "tauri-app" ]]; then
    TEST_CMD="npm run typecheck && cargo test --manifest-path src-tauri/Cargo.toml"
    mkdir -p "$TARGET_PATH/src/app" "$TARGET_PATH/src/features" "$TARGET_PATH/src/shared/ipc"
    mkdir -p "$TARGET_PATH/src-tauri/src/commands" "$TARGET_PATH/src-tauri/src/modules" "$TARGET_PATH/src-tauri/src/shared/sqlite"

    PKG_SLUG="$(echo "$NAME" | tr '[:upper:]' '[:lower:]')"
    cat <<EOF > "$TARGET_PATH/package.json"
{
  "name": "$PKG_SLUG",
  "version": "0.1.0",
  "private": true,
  "scripts": {
    "dev": "vite",
    "build": "tsc && vite build",
    "typecheck": "tsc --noEmit",
    "tauri": "tauri",
    "tauri:dev": "tauri dev",
    "tauri:build": "tauri build",
    "tauri:android": "tauri android dev"
  },
  "dependencies": {
    "@tauri-apps/api": "^2.2.0",
    "react": "^18.3.1",
    "react-dom": "^18.3.1",
    "@tanstack/react-query": "^5.62.0",
    "zod": "^3.24.0"
  },
  "devDependencies": {
    "@tauri-apps/cli": "^2.2.0",
    "@types/react": "^18.3.12",
    "@types/react-dom": "^18.3.1",
    "typescript": "^5.7.0",
    "vite": "^6.0.0"
  }
}
EOF

    CRATE_NAME="$(echo "$NAME" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
    cat <<EOF > "$TARGET_PATH/src-tauri/Cargo.toml"
[package]
name = "$CRATE_NAME"
version = "0.1.0"
edition = "2021"

[lib]
name = "${CRATE_NAME}_lib"
crate-type = ["staticlib", "cdylib", "rlib"]

[dependencies]
tauri = { version = "2", features = [] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
tokio = { version = "1", features = ["full"] }
thiserror = "2"
anyhow = "1"
async-trait = "0.1"
EOF

    cat <<'EOF' > "$TARGET_PATH/src-tauri/src/lib.rs"
pub mod commands;
pub mod modules;
pub mod shared;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
EOF

    cat <<EOF > "$TARGET_PATH/.clinerules"
# Cline Rules - $NAME (Tauri v2 Standalone App: Windows / Linux / Android)

## Architecture Boundaries (Frontend UI + Embedded Rust Core)
- **src/ (Frontend TypeScript/React):** UI screens (\`src/features/\`), routing (\`src/app/\`), and typed Tauri IPC wrappers (\`src/shared/ipc/\`).
- **src-tauri/src/commands/:** Thin \`#[tauri::command]\` IPC handlers replacing REST endpoints from \`../_shared-contracts/openapi/\`.
- **src-tauri/src/modules/:** Embedded business logic ported from source backend services (\`domain\`, \`application\`, \`adapters\`).
- **src-tauri/src/shared/sqlite/:** Embedded SQLite persistence replacing external Postgres/NATS dependencies for offline-first execution on Windows, Linux, and Android.

## Coding & Verification Standards
- NEVER use \`.unwrap()\` or \`.expect()\` in \`src-tauri/src/\` production code; map domain errors to serializable IPC error payloads.
- Replace HTTP \`fetch\` / Orval hooks from the source frontend with typed \`invoke<T>(...)\` wrappers inside \`src/shared/ipc/\`.

## Workflow (Consolidation Spec -> Cline Execution)
- Read \`openspec/changes/merge-initial/\` (\`proposal.md\`, \`tasks.md\`, and \`source-manifest.md\`) before coding.
- Migrate one source project at a time by reading ONLY the specific files needed from \`../<source-project>/\`.
- Run \`$TEST_CMD\` after implementation and fix all TypeScript and Rust compiler/test errors before finishing.
- Keep responses concise.
EOF
fi

# Collect specs and contracts from source projects into openspec/changes/merge-initial/
MERGE_CHANGE_DIR="$TARGET_PATH/openspec/changes/merge-initial"
mkdir -p "$MERGE_CHANGE_DIR/imported-specs" "$MERGE_CHANGE_DIR/imported-contracts"

SOURCES_JOINED="$(IFS=', '; echo "${SOURCES[*]}")"
MANIFEST_FILE="$MERGE_CHANGE_DIR/source-manifest.md"

cat <<EOF > "$MANIFEST_FILE"
# Consolidation Source Manifest

- **Target Project:** $NAME
- **Consolidation Mode:** $MODE
- **Target Stack:** $TARGET_STACK
- **Source Projects:** $SOURCES_JOINED

## Imported Specifications & Source Paths
EOF

for src in "${SOURCES[@]}"; do
    src_path="$BASE_PATH/$src"
    echo "- **$src** (\`../$src/\`)" >> "$MANIFEST_FILE"

    if [[ -f "$src_path/openspec/project.md" ]]; then
        cp -f "$src_path/openspec/project.md" "$MERGE_CHANGE_DIR/imported-specs/${src}-project.md"
        echo "  - Copied \`openspec/project.md\` -> \`imported-specs/${src}-project.md\`" >> "$MANIFEST_FILE"
    fi

    if [[ -d "$src_path/openspec/specs" ]]; then
        for spec_file in "$src_path/openspec/specs"/*.md; do
            if [[ -f "$spec_file" ]]; then
                base_spec="$(basename "$spec_file")"
                cp -f "$spec_file" "$MERGE_CHANGE_DIR/imported-specs/${src}-${base_spec}"
                echo "  - Copied \`openspec/specs/${base_spec}\` -> \`imported-specs/${src}-${base_spec}\`" >> "$MANIFEST_FILE"
            fi
        done
    fi
done

if [[ -d "$CONTRACTS_PATH/openapi" ]]; then
    for contract in "$CONTRACTS_PATH/openapi"/*.yaml; do
        if [[ -f "$contract" && "$(basename "$contract")" != *-template-* ]]; then
            base_c="$(basename "$contract")"
            cp -f "$contract" "$MERGE_CHANGE_DIR/imported-contracts/openapi-${base_c}"
            echo "- Contract: \`imported-contracts/openapi-${base_c}\`" >> "$MANIFEST_FILE"
        fi
    done
fi

if [[ -d "$CONTRACTS_PATH/asyncapi" ]]; then
    for contract in "$CONTRACTS_PATH/asyncapi"/*.yaml; do
        if [[ -f "$contract" && "$(basename "$contract")" != *-template-* ]]; then
            base_c="$(basename "$contract")"
            cp -f "$contract" "$MERGE_CHANGE_DIR/imported-contracts/asyncapi-${base_c}"
            echo "- Contract: \`imported-contracts/asyncapi-${base_c}\`" >> "$MANIFEST_FILE"
        fi
    done
fi

# Initialize Git and OpenSpec
(
    cd "$TARGET_PATH"
    if command -v git >/dev/null 2>&1; then
        git init -q
    fi
    if command -v openspec >/dev/null 2>&1; then
        openspec init --tools cline
    else
        mkdir -p "$TARGET_PATH/openspec/specs"
    fi

    cat <<EOF > "$TARGET_PATH/openspec/project.md"
# $NAME ($MODE | $TARGET_STACK)
- Mode: $MODE
- Consolidated From: $SOURCES_JOINED
- Test Command: $TEST_CMD
- Spec Authoring: Open WebUI + Open Terminal
- Implementation Agent: VS Code + Cline
EOF

    if command -v git >/dev/null 2>&1; then
        git add .
        git commit -q -m "chore: initial $MODE scaffold consolidating $SOURCES_JOINED"
    fi
)

echo -e "\n\033[32mConsolidation workspace '$NAME' ($MODE) created at $TARGET_PATH!\033[0m"
echo -e "\033[33mNext step: Ask Open WebUI (with Open Terminal) to author proposal.md & tasks.md in /workspace/$NAME/openspec/changes/merge-initial/\033[0m"

if [[ "$OPEN_VSCODE" == "true" ]] && command -v code >/dev/null 2>&1; then
    code "$TARGET_PATH"
fi
