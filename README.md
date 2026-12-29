# SDD (Spec-Driven Development) Workflow: Open WebUI + Open Terminal + VS Code Cline

An end-to-end local AI workflow for solo microservices development (**C#, Rust, and Java**) following **Clean Architecture**:
- **Open WebUI + Open Terminal:** Authors shared contracts (`OpenAPI` / `AsyncAPI`) and OpenSpec delta files (`proposal.md` + `tasks.md`) directly onto the filesystem.
- **VS Code + Cline:** Opens a single target microservice folder, reads the pre-authored spec, implements code across Clean Architecture layers, and runs automated tests.

---

## 1. Environment Variables Setup (Run Once)

To keep all scripts, containers, and paths portable without hardcoded directories, configure two user-level environment variables in PowerShell:

```powershell
[Environment]::SetEnvironmentVariable("SDD_PROJECTS_DIR", "C:\projects\SDD-projects", "User")
[Environment]::SetEnvironmentVariable("SDD_INFRA_DIR", "C:\projects\impl-sdd-openwebui-cline", "User")
```

> **Note:** Restart your terminal and VS Code after setting these variables so they are loaded into your session.

### Optional: PowerShell Profile Shortcut
Add a helper function to your PowerShell `$PROFILE` (`notepad $PROFILE`) to scaffold services from any directory:

```powershell
function sdd-new {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidateSet("csharp", "rust", "java")][string]$Stack,
        [switch]$Open
    )
    & "$env:SDD_INFRA_DIR\new-service.ps1" -Name $Name -Stack $Stack -OpenVSCode:$Open
}
```

---

## 2. Directory Layout

```text
<SDD_INFRA_DIR>\                     # Automation & documentation repository
├── new-service.ps1                  # Generic on-demand scaffolding script
└── README.md                        # This guide

<SDD_PROJECTS_DIR>\                  # Mounted as /workspace inside Open Terminal
├── _shared-contracts\               # Written by Open WebUI; read-only reference for Cline
│   ├── compose.yaml                 # Shared local infrastructure (Postgres, NATS)
│   ├── openapi\                     # Synchronous REST contracts
│   └── asyncapi\                    # Asynchronous event contracts
├── project-csharp\                  # C# Service (Opened individually in VS Code)
│   ├── .clinerules                  # Execution-focused rules for Cline
│   ├── .clineignore                 # Binary exclusions to save context tokens
│   ├── openspec\
│   │   ├── project.md
│   │   ├── specs\
│   │   └── changes\                 # Written directly by Open WebUI via Open Terminal
│   └── src\ ...
├── project-rust\                    # Rust Service (Opened individually in VS Code)
│   └── ...
└── project-java\                    # Java Service (Opened individually in VS Code)
    └── ...
```

---

## 3. Prerequisites & Tool Configuration

### A. Install OpenSpec CLI
```bash
npm install -g @fission-ai/openspec@latest
```

### B. Open Terminal Container Volume
In your Open WebUI / Open Terminal `compose.yaml`, mount `${SDD_PROJECTS_DIR}` to `/workspace` so Open WebUI can read and write specs directly on disk without copy-pasting:

```yaml
services:
  open-terminal:
    # ... existing image & config ...
    volumes:
      - ${SDD_PROJECTS_DIR}:/workspace
```

### C. Open WebUI Model Preset (Architect & Spec Author)
Create a custom **Model / Workspace Preset** in Open WebUI with **Open Terminal** enabled and set the following **System Prompt**:

```markdown
You are a Principal Software Architect specializing in Spec-Driven Development (SDD) and Clean Architecture for microservices (C#, Rust, Java).
You have filesystem access via Open Terminal to `/workspace` (mapped to the host's SDD_PROJECTS_DIR).

## Your Responsibilities
1. **Contract-First Design:**
   - Before writing service specs for cross-service features, inspect or create/update the target contract in `/workspace/_shared-contracts/openapi/<name>.yaml` or `/workspace/_shared-contracts/asyncapi/<name>.yaml`.
2. **OpenSpec Delta Authoring:**
   - Create feature change folders directly at `/workspace/<service-name>/openspec/changes/<feat-id>/`.
   - Write ONLY two concise, high-signal files per feature:
     - `proposal.md`: Scope, architectural impact, contract references, and Delta sections (`## ADDED`, `## MODIFIED`, `## REMOVED`).
     - `tasks.md`: Atomic, verifiable checklist grouped strictly by Clean Architecture layers (`Domain` -> `Application` -> `Infrastructure` -> `Api`/`Presentation` -> `Tests`).
3. **Token & Context Hygiene:**
   - Keep `proposal.md` and `tasks.md` short, concrete, and unambiguous so a local coding agent (Cline) can execute them with minimal context overhead.
   - Read `/workspace/<service-name>/openspec/project.md` and relevant files in `/workspace/_shared-contracts/` before drafting specs.
   - Do NOT write full application source code; your output is strictly contracts and OpenSpec files on disk.
```

### D. Cline Local Provider Settings (VS Code)
Configure Cline in VS Code (gear icon) for optimal local inference speed and accuracy:
- **API Provider:** `Ollama` (`http://localhost:11434`) or `OpenAI Compatible` (`http://localhost:1234/v1` for LM Studio / `http://localhost:8080/v1` for `llama-server`).
- **Context Window Size (`num_ctx`):** `32768` or `65536` (also set this on your server if using LM Studio or `llama-server`, alongside Flash Attention and `q8_0` KV cache).
- **Temperature:** `0.1`
- **Auto-Approve:** Enable **Read project files** and **Execute safe commands** (`dotnet test`, `cargo test`, `mvn test`).

---

## 4. Creating New Microservices

Run `new-service.ps1` using your environment variables. On the first execution, it automatically creates `_shared-contracts` and a base `compose.yaml` (PostgreSQL + NATS).

```powershell
# Using environment variables directly
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-csharp -Stack csharp
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-rust -Stack rust
& "$env:SDD_INFRA_DIR\new-service.ps1" -Name project-java -Stack java

# Or using the PowerShell profile shortcut (with -Open to launch VS Code immediately)
sdd-new -Name payment-rust -Stack rust -Open
```

### Start Shared Local Infrastructure
```powershell
docker compose -f "$env:SDD_PROJECTS_DIR\_shared-contracts\compose.yaml" up -d
```
*(Or replace `docker` with `podman` if using Podman).*

---

## 5. Daily Feature Development Cycle

### Step 1: Author Contracts & Specs in Open WebUI
In Open WebUI (with **Open Terminal** active and your **Architect & Spec Author** preset selected):
> *"Create feature `feat-01-order-processing` for `project-rust`. First, define the `OrderCreated` event schema in `/workspace/_shared-contracts/asyncapi/order-events.yaml`. Then, write `proposal.md` and `tasks.md` inside `/workspace/project-rust/openspec/changes/feat-01-order-processing/`."*

Open Terminal writes all files directly into `$env:SDD_PROJECTS_DIR`.

### Step 2: Implement & Test in VS Code + Cline
1. Open **only the target microservice folder** in VS Code (never the parent folder):
   ```powershell
   code "$env:SDD_PROJECTS_DIR\project-rust"
   ```
2. Switch Cline to **Act Mode** and execute:
   ```text
   /opsx:apply feat-01-order-processing
   ```
3. Cline reads `.clinerules`, `openspec/changes/feat-01-order-processing/`, and the specific contract file in `../_shared-contracts/`, implements the code across Clean Architecture layers, and runs `dotnet test`, `cargo test`, or `mvn test` until all tests pass.

### Step 3: Archive, Commit & Reset Context
1. Archive the completed delta spec in Cline:
   ```text
   /opsx:archive feat-01-order-processing
   ```
2. Commit your changes in Git:
   ```bash
   git add .
   git commit -m "feat: implement order processing"
   ```
3. Click **New Task** in Cline to clear the conversation history and reset the context window before starting the next feature.