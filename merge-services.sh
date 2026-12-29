param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [string[]]$Sources,

    [Parameter(Mandatory = $true)]
    [ValidateSet("modular-monolith", "tauri-app")]
    [string]$Mode,

    [ValidateSet("csharp", "rust", "java", "nodejs", "python")]
    [string]$TargetStack = "rust",

    [string]$BasePath = $(if ($env:SDD_PROJECTS_DIR) { $env:SDD_PROJECTS_DIR } else { "C:\Projetos\SDD-projects" }),

    [switch]$OpenVSCode
)

$ErrorActionPreference = "Stop"

if ($Mode -eq "tauri-app") {
    $TargetStack = "rust"
}

$TargetPath = Join-Path $BasePath $Name
$ContractsPath = Join-Path $BasePath "_shared-contracts"

Write-Host "Using Projects Root : $BasePath" -ForegroundColor DarkGray
Write-Host "Target Monolith     : $TargetPath [Mode: $Mode | Stack: $TargetStack]" -ForegroundColor Cyan

if (Test-Path $TargetPath) {
    Write-Error "Target directory '$TargetPath' already exists. Choose a different name."
}

# Validate all source projects exist
foreach ($src in $Sources) {
    $srcPath = Join-Path $BasePath $src
    if (-not (Test-Path $srcPath)) {
        Write-Error "Source project '$src' not found at '$srcPath'."
    }
}

New-Item -ItemType Directory -Force -Path $TargetPath | Out-Null

# Common .clineignore
@"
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
"@ | Set-Content -Path "$TargetPath\.clineignore" -Encoding UTF8

# Common .gitignore
@"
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
.env
"@ | Set-Content -Path "$TargetPath\.gitignore" -Encoding UTF8

$DbSlug = ($Name -replace '[^a-zA-Z0-9_]', '_').ToLower()

if ($Mode -eq "modular-monolith") {
    New-Item -ItemType Directory -Force -Path "$TargetPath\src\shared\event_bus", "$TargetPath\src\shared\persistence" | Out-Null
    foreach ($src in $Sources) {
        $modSlug = ($src -replace '-', '_').ToLower()
        New-Item -ItemType Directory -Force -Path "$TargetPath\src\modules\$modSlug" | Out-Null
    }
    New-Item -ItemType Directory -Force -Path "$TargetPath\tests\integration" | Out-Null

    $TestCmd = switch ($TargetStack) {
        "csharp" { "dotnet test" }
        "rust"   { "cargo test" }
        "java"   { "mvn test" }
        "nodejs" { "npm test" }
        "python" { "pytest" }
    }

    if ($TargetStack -eq "rust") {
        $CrateName = ($Name -replace '-', '_').ToLower()
        @"
[package]
name = "$CrateName"
version = "0.1.0"
edition = "2021"

[dependencies]
tokio = { version = "1", features = ["full"] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
thiserror = "2"
anyhow = "1"
async-trait = "0.1"
"@ | Set-Content -Path "$TargetPath\Cargo.toml" -Encoding UTF8

        $modDecls = ($Sources | ForEach-Object { "    pub mod $(($_ -replace '-', '_').ToLower());" }) -join "`n"
        @"
pub mod shared;
pub mod modules {
$modDecls
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    println!("Modular Monolith '$Name' initialized");
    Ok(())
}
"@ | Set-Content -Path "$TargetPath\src\main.rs" -Encoding UTF8
        "" | Set-Content -Path "$TargetPath\src\shared\mod.rs" -Encoding UTF8
    }

    # .env.example and isolated database provisioning in sdd-postgres
    @"
OTEL_SERVICE_NAME=$Name
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_DB=$DbSlug
POSTGRES_USER=sdd_user
POSTGRES_PASSWORD=change-me
NATS_URL=nats://127.0.0.1:4222
KEYCLOAK_ISSUER_URL=http://localhost:8090/realms/sdd
OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4317
"@ | Set-Content -Path "$TargetPath\.env.example" -Encoding UTF8

    $PgUser = if ($env:POSTGRES_USER) { $env:POSTGRES_USER } else { "postgres" }
    if ((Test-Path "$ContractsPath\create-db.ps1") -and (Get-Command podman -ErrorAction SilentlyContinue)) {
        $PgRunning = podman ps --filter "name=^sdd-postgres$" --format "{{.Names}}" 2>$null
        if ($PgRunning -eq "sdd-postgres") {
            & "$ContractsPath\create-db.ps1" -DbName $DbSlug -PgUser $PgUser
        } else {
            Write-Warning "Container 'sdd-postgres' parado. Execute '$ContractsPath\create-db.ps1 -DbName $DbSlug' quando subir a infra."
        }
    }

    @"
# Cline Rules - $Name (Modular Monolith | $TargetStack)

## Architecture Boundaries (Modular Monolith)
- **src/modules/<module-name>/:** Each former microservice lives as an isolated domain module (`domain`, `application/ports`, `application/usecases`, `adapters`).
- **Strict Module Encapsulation:** Modules MUST NOT access another module's internal entities or database tables directly. Cross-module calls go ONLY through public `ports/in` interfaces or `src/shared/event_bus/`.
- **In-Process Replacement:** Replace HTTP clients and external NATS pub/sub from `../_shared-contracts/` with direct in-memory trait calls and `InMemoryEventBus` inside `src/shared/`.

## Shared SDD Infrastructure (Host / Podman Ports)
- **Do NOT create local Docker/Podman compose files**; connect directly to the running `sdd-infra` stack:
  - **PostgreSQL 17 (`pgvector`):** `127.0.0.1:5432` (Database: `$DbSlug`)
  - **NATS JetStream:** `nats://127.0.0.1:4222` (for external domain events)
  - **Keycloak OIDC (Realm `sdd`):** `http://localhost:8090/realms/sdd`
  - **OpenTelemetry Collector:** gRPC `http://127.0.0.1:4317` / HTTP `http://127.0.0.1:4318`

## Workflow (Consolidation Spec -> Cline Execution)
- Read `openspec/changes/merge-initial/` (`proposal.md`, `tasks.md`, and `source-manifest.md`) before coding.
- When porting code from a source service, read ONLY the specific source folder `../<source-service>/src/` for the module currently being migrated. Do NOT load all source services simultaneously.
- Run `$TestCmd` after completing each module and fix all errors before moving to the next.
- Keep responses concise.
"@ | Set-Content -Path "$TargetPath\.clinerules" -Encoding UTF8
}
elseif ($Mode -eq "tauri-app") {
    $TestCmd = "npm run typecheck && cargo test --manifest-path src-tauri/Cargo.toml"
    New-Item -ItemType Directory -Force -Path "$TargetPath\src\app", "$TargetPath\src\features", "$TargetPath\src\shared\ipc" | Out-Null
    New-Item -ItemType Directory -Force -Path "$TargetPath\src-tauri\src\commands", "$TargetPath\src-tauri\src\modules", "$TargetPath\src-tauri\src\shared\sqlite" | Out-Null

    $PkgSlug = $Name.ToLower()
    @"
{
  "name": "$PkgSlug",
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
"@ | Set-Content -Path "$TargetPath\package.json" -Encoding UTF8

    $CrateName = ($Name -replace '-', '_').ToLower()
    @"
[package]
name = "$CrateName"
version = "0.1.0"
edition = "2021"

[lib]
name = "${CrateName}_lib"
crate-type = ["staticlib", "cdylib", "rlib"]

[dependencies]
tauri = { version = "2", features = [] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
tokio = { version = "1", features = ["full"] }
thiserror = "2"
anyhow = "1"
async-trait = "0.1"
"@ | Set-Content -Path "$TargetPath\src-tauri\Cargo.toml" -Encoding UTF8

    @"
pub mod commands;
pub mod modules;
pub mod shared;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
"@ | Set-Content -Path "$TargetPath\src-tauri\src\lib.rs" -Encoding UTF8

    @"
# Cline Rules - $Name (Tauri v2 Standalone App: Windows / Linux / Android)

## Architecture Boundaries (Frontend UI + Embedded Rust Core)
- **src/ (Frontend TypeScript/React):** UI screens (`src/features/`), routing (`src/app/`), and typed Tauri IPC wrappers (`src/shared/ipc/`).
- **src-tauri/src/commands/:** Thin `#[tauri::command]` IPC handlers replacing REST endpoints from `../_shared-contracts/openapi/`.
- **src-tauri/src/modules/:** Embedded business logic ported from source backend services (`domain`, `application`, `adapters`).
- **src-tauri/src/shared/sqlite/:** Embedded SQLite persistence replacing external Postgres/NATS dependencies for offline-first execution on Windows, Linux, and Android.

## Coding & Verification Standards
- NEVER use `.unwrap()` or `.expect()` in `src-tauri/src/` production code; map domain errors to serializable IPC error payloads.
- Replace HTTP `fetch` / Orval hooks from the source frontend with typed `invoke<T>(...)` wrappers inside `src/shared/ipc/`.

## Workflow (Consolidation Spec -> Cline Execution)
- Read `openspec/changes/merge-initial/` (`proposal.md`, `tasks.md`, and `source-manifest.md`) before coding.
- Migrate one source project at a time by reading ONLY the specific files needed from `../<source-project>/`.
- Run `$TestCmd` after implementation and fix all TypeScript and Rust compiler/test errors before finishing.
- Keep responses concise.
"@ | Set-Content -Path "$TargetPath\.clinerules" -Encoding UTF8
}

# Collect specs and contracts from source projects into openspec/changes/merge-initial/
$MergeChangeDir = "$TargetPath\openspec\changes\merge-initial"
New-Item -ItemType Directory -Force -Path "$MergeChangeDir\imported-specs", "$MergeChangeDir\imported-contracts" | Out-Null

$ManifestLines = @(
    "# Consolidation Source Manifest",
    "",
    "- **Target Project:** $Name",
    "- **Consolidation Mode:** $Mode",
    "- **Target Stack:** $TargetStack",
    "- **Source Projects:** $($Sources -join ', ')",
    "",
    "## Imported Specifications & Source Paths"
)

foreach ($src in $Sources) {
    $srcPath = Join-Path $BasePath $src
    $ManifestLines += "- **$src** (`../$src/`)"

    $srcProjMd = Join-Path $srcPath "openspec\project.md"
    if (Test-Path $srcProjMd) {
        Copy-Item -Path $srcProjMd -Destination "$MergeChangeDir\imported-specs\${src}-project.md" -Force
        $ManifestLines += "  - Copied `openspec/project.md` -> `imported-specs/${src}-project.md`"
    }

    $srcSpecsDir = Join-Path $srcPath "openspec\specs"
    if (Test-Path $srcSpecsDir) {
        Get-ChildItem -Path $srcSpecsDir -Filter "*.md" -File | ForEach-Object {
            Copy-Item -Path $_.FullName -Destination "$MergeChangeDir\imported-specs\${src}-$($_.Name)" -Force
            $ManifestLines += "  - Copied `openspec/specs/$($_.Name)` -> `imported-specs/${src}-$($_.Name)`"
        }
    }
}

# Copy non-template contracts from _shared-contracts
if (Test-Path $ContractsPath) {
    Get-ChildItem -Path "$ContractsPath\openapi" -Filter "*.yaml" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "*-template-*" } |
        ForEach-Object {
            Copy-Item -Path $_.FullName -Destination "$MergeChangeDir\imported-contracts\openapi-$($_.Name)" -Force
            $ManifestLines += "- Contract: `imported-contracts/openapi-$($_.Name)`"
        }

    Get-ChildItem -Path "$ContractsPath\asyncapi" -Filter "*.yaml" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "*-template-*" } |
        ForEach-Object {
            Copy-Item -Path $_.FullName -Destination "$MergeChangeDir\imported-contracts\asyncapi-$($_.Name)" -Force
            $ManifestLines += "- Contract: `imported-contracts/asyncapi-$($_.Name)`"
        }
}

$ManifestLines -join "`n" | Set-Content -Path "$MergeChangeDir\source-manifest.md" -Encoding UTF8

# Initialize Git and OpenSpec
Push-Location $TargetPath
try {
    if (Get-Command git -ErrorAction SilentlyContinue) {
        git init -q
    }
    if (Get-Command openspec -ErrorAction SilentlyContinue) {
        openspec init --tools cline
    } else {
        New-Item -ItemType Directory -Force -Path "$TargetPath\openspec\specs" | Out-Null
    }

    $InfraNote = if ($Mode -eq "modular-monolith") {
        "- Infrastructure Endpoints: Postgres (`127.0.0.1:5432` / DB: `$DbSlug`), NATS (`127.0.0.1:4222`), Keycloak (`http://localhost:8090/realms/sdd`), OTel (`127.0.0.1:4317`)"
    } else {
        "- Storage & Runtime: Offline-first embedded SQLite + Tauri v2 IPC commands"
    }

    @"
# $Name ($Mode | $TargetStack)
- Mode: $Mode
- Consolidated From: $($Sources -join ', ')
- Test Command: $TestCmd
- Workspace Mount (Open Terminal): /workspace/$Name
$InfraNote
- Spec Authoring: Open WebUI + Open Terminal
- Implementation Agent: VS Code + Cline
"@ | Set-Content -Path "$TargetPath\openspec\project.md" -Encoding UTF8

    if (Get-Command git -ErrorAction SilentlyContinue) {
        git add .
        git commit -q -m "chore: initial $Mode scaffold consolidating $($Sources -join ', ')"
    }
}
finally {
    Pop-Location
}

Write-Host "`nConsolidation workspace '$Name' ($Mode) created at $TargetPath!" -ForegroundColor Green
Write-Host "Next step: Ask Open WebUI (with Open Terminal) to author proposal.md & tasks.md in /workspace/$Name/openspec/changes/merge-initial/" -ForegroundColor Yellow

if ($OpenVSCode) {
    code $TargetPath
}
