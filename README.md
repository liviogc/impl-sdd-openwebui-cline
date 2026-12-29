# SDD (Spec-Driven Development) Workflow: Open WebUI + Open Terminal + VS Code Cline

An end-to-end local AI workflow for solo full-stack & microservices development (**C#, Rust, Java, Node.js, Python, and Expo Web + Android**) on **Windows (PowerShell)** and **Linux / WSL2 (Bash)**, supporting multiple architectural patterns (**Hexagonal, Clean, Vertical Slice, and Functional Core / Imperative Shell**) as well as **service consolidation into Modular Monoliths or Standalone Tauri v2 Apps (Windows, Linux, Android)**:
- **Open WebUI + Open Terminal:** Authors shared contracts (`OpenAPI` / `AsyncAPI`), writes OpenSpec delta files (`proposal.md` + `tasks.md`), and generates consolidation plans directly onto the filesystem.
- **VS Code + Cline:** Opens a single target project folder, reads the pre-authored spec, implements code according to the project's chosen architecture, and runs automated typechecks and tests.

---

## 1. Environment Variables Setup (Run Once)

Configure two environment variables (`SDD_PROJECTS_DIR` and `SDD_INFRA_DIR`) so all scripts, containers, and paths stay portable across Windows, Linux, and WSL2 without hardcoded directories.

### Option A: Windows (PowerShell)
Run once in PowerShell (user scope, no admin required):

```powershell
[Environment]::SetEnvironmentVariable("SDD_PROJECTS_DIR", "C:\Projetos\SDD-projects", "User")
[Environment]::SetEnvironmentVariable("SDD_INFRA_DIR", "C:\Projetos\Infraestrutura-geral\impl-sdd-openwebui-cline", "User")
```

> **Note:** Restart your terminal and VS Code after setting these variables so they are loaded into your session.

#### Optional: PowerShell Profile Shortcuts (`$PROFILE`)
Add these helper functions to your PowerShell profile (`notepad $PROFILE`) to scaffold or consolidate projects from any folder:

```powershell
function sdd-new {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidateSet("csharp", "rust", "java", "nodejs", "python", "expo-frontend")][string]$Stack,
        [ValidateSet("hexagonal", "clean", "vsa", "fcis")][string]$Architecture = "hexagonal",
        [switch]$Open
    )
    if ($PSBoundParameters.ContainsKey("Architecture")) {
        & "$env:SDD_INFRA_DIR\new-service.ps1" -Name $Name -Stack $Stack -Architecture $Architecture -OpenVSCode:$Open
    } else {
        & "$env:SDD_INFRA_DIR\new-service.ps1" -Name $Name -Stack $Stack -OpenVSCode:$Open
    }
}

function sdd-merge {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string[]]$Sources,
        [Parameter(Mandatory = $true)][ValidateSet("modular-monolith", "tauri-app")][string]$Mode,
        [ValidateSet("csharp", "rust", "java", "nodejs", "python")][string]$TargetStack = "rust",
        [switch]$Open
    )
    & "$env:SDD_INFRA_DIR\merge-services.ps1" -Name $Name -Sources $Sources -Mode $Mode -TargetStack $TargetStack -OpenVSCode:$Open
}
```

### Option B: Linux / WSL2 (Bash / Zsh)
Append the variables and helper functions to `~/.bashrc` (or `~/.zshrc`) and grant execute permissions to the `.sh` scripts:

```bash
cat <<'EOF' >> ~/.bashrc

# SDD Local AI Workflow Paths
export SDD_PROJECTS_DIR="$HOME/projetos/SDD-projects"
export SDD_INFRA_DIR="$HOME/projetos/Infraestrutura-geral/impl-sdd-openwebui-cline"

sdd-new() {
    "$SDD_INFRA_DIR/new-service.sh" "$@"
}

sdd-merge() {
    "$SDD_INFRA_DIR/merge-services.sh" "$@"
}
EOF

source ~/.bashrc
chmod +x "$SDD_INFRA_DIR/new-service.sh" "$SDD_INFRA_DIR/merge-services.sh" "$SDD_INFRA_DIR/check-env.sh"
```

---

## 2. Architecture Selection Guide (Local AI Optimization)

Both `new-service.ps1` and `new-service.sh` support four architectural styles (`-Architecture` / `--architecture`). Choosing the right pattern reduces local context window (VRAM) consumption and prevents cross-layer hallucinations:

| Architecture (`-Architecture` / `--architecture`) | Folder Layout | Context (VRAM) Cost | Best Fit & Language Pairing |
| :--- | :--- | :--- | :--- |
| **`hexagonal`** *(Default Backend)* | `domain/`, `application/ports/{in,out}`, `application/usecases/`, `adapters/{in,out}` | Medium | **Java (Spring)**, **C#**, and **Node.js** microservices integrating multiple brokers/APIs. Explicitly separates driving vs. driven adapters. |
| **`vsa`** *(Vertical Slice / Default Frontend)* | `shared/`, `features/<feature-name>/` (plus `app/` for Expo Router) | **Very Low** | **Expo (Web + Android)**, **C# (Minimal APIs)**, **Node.js**, and **Python (FastAPI)**. Cline opens only one feature folder per task, minimizing token usage. |
| **`fcis`** *(Functional Core / Imperative Shell)* | `core/` (100% pure, 0 I/O), `shell/{api,messaging,persistence}` | Low | **Rust** and **Python**. Eliminates mock-heavy tests and avoids complex async trait/lifetime friction in core logic. |
| **`clean`** *(Clean Architecture)* | `domain/`, `application/`, `infrastructure/`, `presentation/` (`Api/`) | Medium-High | Standardized enterprise structure across **C#, Rust, Java, Node.js, and Python**. |

---

## 3. Supported Stacks & Test Verification Commands

| Stack (`-Stack` / `--stack`) | Target Domain | Generated Config / Tooling | Auto-Verification Command in `.clinerules` |
| :--- | :--- | :--- | :--- |
| **`csharp`** | Backend Microservice | `src/`, `tests/UnitTests/` | `dotnet test` |
| **`rust`** | Backend Microservice | `Cargo.toml`, `src/main.rs`, `tests/` | `cargo test` |
| **`java`** | Backend Microservice | `src/main/java/com/app/<pkg>/`, `src/test/` | `mvn test` |
| **`nodejs`** | Backend Microservice | `package.json`, `tsconfig.json`, `src/index.ts` | `npm test` (Vitest) |
| **`python`** | Backend Microservice | `pyproject.toml`, `src/<pkg>/`, `tests/` | `pytest` |
| **`expo-frontend`** | **Browser + Android App** | `app.json`, `orval.config.ts`, `tailwind.config.js`, `metro.config.js`, `babel.config.js`, Expo Router, NativeWind v4, TanStack Query | `npm run typecheck && npm test` |

---

## 4. Directory Layout

```text
<SDD_INFRA_DIR>/                          # Automation & documentation repository
├── new-service.ps1                       # Windows PowerShell scaffolding script
├── new-service.sh                        # Linux / WSL2 Bash scaffolding script
├── merge-services.ps1                    # Windows PowerShell monolith/Tauri consolidation script
├── merge-services.sh                     # Linux / WSL2 Bash monolith/Tauri consolidation script
├── check-env.ps1                         # Windows PowerShell environment diagnostic script
├── check-env.sh                          # Linux / WSL2 Bash environment diagnostic script
├── openapi-template-v1.yaml              # Optional source template (embedded fallback in scripts)
├── asyncapi-template-v1.yaml             # Optional source template (embedded fallback in scripts)
└── README.md                             # This guide

<SDD_PROJECTS_DIR>/                       # Mounted as /workspace inside Open Terminal
├── _shared-contracts/                    # Auto-initialized on first run of new-service
│   ├── compose.yaml                      # Shared local infrastructure (Postgres, NATS)
│   ├── openapi/
│   │   └── openapi-template-v1.yaml      # OpenAPI 3.1.0 blueprint (consumed by backend & Orval)
│   └── asyncapi/
│       └── asyncapi-template-v1.yaml     # AsyncAPI 3.0.0 blueprint (NATS JetStream envelopes)
├── project-csharp/                       # C# Service (Opened individually in VS Code)
├── project-rust/                         # Rust Service (Opened individually in VS Code)
├── project-java/                         # Java Service (Opened individually in VS Code)
├── project-nodejs/                       # Node.js / TypeScript Service
├── project-python/                       # Python Service
├── project-frontend/                     # Expo (Browser + Android) App (Opened individually in VS Code)
└── app-standalone/                       # Consolidated Modular Monolith or Tauri v2 App (via merge-services)
```

---

## 5. Prerequisites, Verification & Tool Configuration

### A. Install OpenSpec CLI
```bash
npm install -g @fission-ai/openspec@latest
```

### B. Verify Environment Setup (`check-env`)
Run the diagnostic script to validate environment variables, installed CLIs (`git`, `openspec`, `node`, `podman`/`docker`, language SDKs), and the Open Terminal `/workspace` container mount:

```powershell
# Windows PowerShell
& "$env:SDD_INFRA_DIR\check-env.ps1" -CheckContainerMount
```

```bash
# Linux / WSL2 Bash
"$SDD_INFRA_DIR/check-env.sh" --check-container
```

### C. Open Terminal Container Volume
In your Open WebUI / Open Terminal `compose.yaml`, mount `${SDD_PROJECTS_DIR}` to `/workspace` so Open WebUI can read and write contracts and specs directly on disk without copy-pasting:

```yaml
services:
  open-terminal:
    # ... existing image & config ...
    volumes:
      - ${SDD_PROJECTS_DIR}:/workspace
```

### D. Open WebUI Model Preset (Full-Stack & Consolidation Architect)
Create a custom **Model / Workspace Preset** in Open WebUI with **Open Terminal** enabled and paste this **System Prompt**:

```markdown
You are a Principal Full-Stack Software Architect specializing in Spec-Driven Development (SDD) for microservices (C#, Rust, Java, Node.js, Python), cross-platform frontends (Expo React Native + Web with TypeScript, NativeWind v4, and Orval), and monolith consolidation (Modular Monoliths & Tauri v2 standalone apps).
You have filesystem access via Open Terminal to `/workspace` (mapped to the host's SDD_PROJECTS_DIR).

## Your Responsibilities
1. **Contract-First Design (Using Standard Templates):**
   - Before writing backend or frontend specs for API-backed features, inspect or create/update the target contract in `/workspace/_shared-contracts/openapi/<name>-v1.yaml` or `/workspace/_shared-contracts/asyncapi/<name>-events-v1.yaml`.
   - Use `/workspace/_shared-contracts/openapi/openapi-template-v1.yaml` and `/workspace/_shared-contracts/asyncapi/asyncapi-template-v1.yaml` as structural blueprints (preserve `X-Correlation-Id`, integer cents for currency, `ProblemDetails`, and standardized event envelopes).
2. **Backend & Frontend OpenSpec Delta Authoring:**
   - Read `/workspace/<project-name>/openspec/project.md` and `/workspace/<project-name>/.clinerules` first to match the project's stack and architecture (`hexagonal`, `clean`, `vsa`, `fcis`, or `expo-frontend`).
   - Create feature change folders directly at `/workspace/<project-name>/openspec/changes/<feat-id>/`.
   - Write ONLY two concise, high-signal files per feature:
     - `proposal.md`: Scope, architectural/UI impact (screens, navigation routes, states: loading/empty/error/success), contract references, and Delta sections (`## ADDED`, `## MODIFIED`, `## REMOVED`).
     - `tasks.md`: Atomic, verifiable checklist grouped strictly by the project's folders (for `expo-frontend`: Orval API generation -> `src/shared/ui` -> `src/features/<feature>` -> `src/app/` routes -> `tests/`).
3. **Microservice Consolidation Planning (`merge-initial`):**
   - When consolidating services into a `modular-monolith` or `tauri-app`, read `/workspace/<target>/openspec/changes/merge-initial/source-manifest.md`, `imported-specs/`, and `imported-contracts/`.
   - Author `proposal.md` and `tasks.md` inside `/workspace/<target>/openspec/changes/merge-initial/` explicitly mapping:
     - Which REST/AsyncAPI network calls become in-memory `ports/in` calls or `InMemoryEventBus` events (for `modular-monolith`), or typed Tauri `#[tauri::command]` IPC calls + SQLite storage (for `tauri-app`).
     - Module-by-module migration order so Cline migrates one source module per step without exceeding local context limits.
4. **Token & Context Hygiene:**
   - Keep `proposal.md` and `tasks.md` short, concrete, and unambiguous so a local coding agent (Cline) can execute them with minimal context overhead.
   - Do NOT write full application source code; your output is strictly contracts and OpenSpec files on disk.
```

### E. Cline Local Provider Settings (VS Code)
Configure Cline in VS Code (gear icon) for optimal local inference speed and accuracy:
- **API Provider:** `Ollama` (`http://localhost:11434`) or `OpenAI Compatible` (`http://localhost:1234/v1` for LM Studio / `http://localhost:8080/v1` for `llama-server`).
- **Context Window Size (`num_ctx`):** `32768` or `65536` (also set this on your server if using LM Studio or `llama-server`, alongside Flash Attention and `q8_0` KV cache).
- **Temperature:** `0.1`
- **Auto-Approve:** Enable **Read project files** and **Execute safe commands** (`dotnet test`, `cargo test`, `mvn test`, `npm test`, `npm run typecheck`, `npm run generate:api`, `pytest`).

---

## 6. Creating Projects & Microservices

Run `new-service.ps1` (Windows) or `new-service.sh` (Linux/WSL2) using your environment variables. On the first execution, it automatically creates `_shared-contracts`, copies/generates `openapi-template-v1.yaml` and `asyncapi-template-v1.yaml`, and creates a base `compose.yaml` (PostgreSQL + NATS).

### Windows (PowerShell)
```powershell
# Backend Microservices
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-java -Stack java
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-csharp -Stack csharp -Architecture hexagonal
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-rust -Stack rust -Architecture fcis
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-nodejs -Stack nodejs -Architecture vsa
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-python -Stack python -Architecture vsa

# Cross-Platform Frontend (Browser + Android via Expo, NativeWind v4 & Orval)
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-frontend -Stack expo-frontend

# Or using the PowerShell profile shortcut (with -Open to launch VS Code immediately)
sdd-new -Name project-frontend -Stack expo-frontend -Open
```

### Linux / WSL2 (Bash)
```bash
# Backend Microservices
"$SDD_INFRA_DIR/new-service.sh" --name project-java --stack java
"$SDD_INFRA_DIR/new-service.sh" --name project-csharp --stack csharp --architecture hexagonal
"$SDD_INFRA_DIR/new-service.sh" --name project-rust --stack rust --architecture fcis
"$SDD_INFRA_DIR/new-service.sh" --name project-nodejs --stack nodejs --architecture vsa
"$SDD_INFRA_DIR/new-service.sh" --name project-python --stack python --architecture vsa

# Cross-Platform Frontend (Browser + Android via Expo, NativeWind v4 & Orval)
"$SDD_INFRA_DIR/new-service.sh" --name project-frontend --stack expo-frontend

# Or using the shell shortcut (with --open to launch VS Code immediately)
sdd-new --name project-frontend --stack expo-frontend --open
```

---

## 7. Consolidating Microservices into a Monolith or Standalone App

Use `merge-services.ps1` (Windows) or `merge-services.sh` (Linux/WSL2) to combine existing projects into a single deployable unit while preserving clean boundaries:

| Consolidation Mode (`-Mode` / `--mode`) | Use Case | What It Generates |
| :--- | :--- | :--- |
| **`modular-monolith`** | Combine 2+ backend microservices into a single process/binary | `src/modules/<source>/` per service + `src/shared/event_bus/` (replaces NATS/HTTP with in-memory calls) |
| **`tauri-app`** | Combine `expo-frontend` + Rust backend into an offline-first standalone app for **Windows, Linux, and Android** | React/TypeScript frontend + `src-tauri/` Rust core with `#[tauri::command]` IPC and embedded SQLite |

### Step 1: Scaffold Consolidation Workspace & Import Specs
```powershell
# Windows PowerShell: Combine two Rust backend services into one Modular Monolith
& "$env:SDD_INFRA_DIR\merge-services.ps1" -Name monolith-core -Sources @("orders-rust", "billing-rust") -Mode modular-monolith -TargetStack rust

# Windows PowerShell: Combine Frontend + Rust Backend into a standalone Windows/Linux/Android Tauri v2 App
& "$env:SDD_INFRA_DIR\merge-services.ps1" -Name app-standalone -Sources @("project-frontend", "project-rust") -Mode tauri-app -OpenVSCode
```

```bash
# Linux / WSL2 Bash: Combine two Rust backend services into one Modular Monolith
"$SDD_INFRA_DIR/merge-services.sh" --name monolith-core --sources "orders-rust,billing-rust" --mode modular-monolith --target-stack rust

# Linux / WSL2 Bash: Combine Frontend + Rust Backend into a standalone Windows/Linux/Android Tauri v2 App
"$SDD_INFRA_DIR/merge-services.sh" --name app-standalone --sources "project-frontend,project-rust" --mode tauri-app --open
```

The script automatically collects `openspec/project.md`, `openspec/specs/*.md`, and non-template contracts from `_shared-contracts/` into `<target>/openspec/changes/merge-initial/`.

### Step 2: Generate Consolidation Plan in Open WebUI
In Open WebUI (with **Open Terminal** active):
> *"Inspect `/workspace/app-standalone/openspec/changes/merge-initial/source-manifest.md`, `imported-specs/`, and `imported-contracts/`. Write `proposal.md` and `tasks.md` inside `/workspace/app-standalone/openspec/changes/merge-initial/` to merge `project-frontend` and `project-rust` into a standalone Tauri v2 app using SQLite and typed IPC commands."*

### Step 3: Execute Migration in VS Code + Cline
1. Open **only** `<SDD_PROJECTS_DIR>/app-standalone` in VS Code.
2. In Cline (**Act Mode**), run `/opsx:apply merge-initial`. Cline migrates one source module at a time, runs tests, and archives the spec via `/opsx:archive merge-initial`.

---

## 8. Daily Feature Development Cycle (Full-Stack)

### Step 1: Author Contracts & Specs in Open WebUI
In Open WebUI (with **Open Terminal** active and your **Full-Stack & Consolidation Architect** preset selected):
> *"Create feature `feat-01-order-creation` across backend and frontend:*
> *1. Define `POST /api/v1/orders` in `/workspace/_shared-contracts/openapi/orders-v1.yaml` using `openapi-template-v1.yaml`.*
> *2. Write `proposal.md` and `tasks.md` in `/workspace/project-rust/openspec/changes/feat-01-order-creation/`.*
> *3. Write `proposal.md` and `tasks.md` in `/workspace/project-frontend/openspec/changes/feat-01-order-creation/` for the Web + Android order form and list screens."*

### Step 2: Implement Backend in VS Code + Cline
1. Open **only** `<SDD_PROJECTS_DIR>/project-rust` in VS Code.
2. In Cline (**Act Mode**), run `/opsx:apply feat-01-order-creation`, verify tests pass, run `/opsx:archive feat-01-order-creation`, commit, and click **New Task**.

### Step 3: Implement Frontend (Browser + Android) in VS Code + Cline
1. Open **only** `<SDD_PROJECTS_DIR>/project-frontend` in VS Code.
2. In Cline (**Act Mode**), run `/opsx:apply feat-01-order-creation`.
   - Cline updates `orval.config.ts` (if needed), runs `npm run generate:api` to sync types/hooks from `orders-v1.yaml`, builds the cross-platform UI using NativeWind `className` utilities in `src/features/orders/` and `src/app/`, and runs `npm run typecheck && npm test`.
3. Archive the spec (`/opsx:archive feat-01-order-creation`), commit, and click **New Task**.
