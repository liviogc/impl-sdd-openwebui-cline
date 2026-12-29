param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [ValidateSet("csharp", "rust", "java")]
    [string]$Stack,

    [string]$BasePath = $(if ($env:SDD_PROJECTS_DIR) { $env:SDD_PROJECTS_DIR } else { Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "SDD-projects" }),

    [switch]$OpenVSCode
)

$ErrorActionPreference = "Stop"

# Resolve paths dynamically without hardcoded drive letters
$InfraPath = if ($env:SDD_INFRA_DIR) { $env:SDD_INFRA_DIR } else { $PSScriptRoot }
$ServicePath = Join-Path $BasePath $Name

Write-Host "Using Projects Root : $BasePath" -ForegroundColor DarkGray
Write-Host "Using Infra Scripts : $InfraPath" -ForegroundColor DarkGray

if (Test-Path $ServicePath) {
    Write-Error "The service directory '$ServicePath' already exists. Choose a different name."
}

# Ensure shared contracts and base compose.yaml exist on first run
$ContractsPath = Join-Path $BasePath "_shared-contracts"
if (-not (Test-Path $ContractsPath)) {
    Write-Host "Initializing shared contracts and infrastructure at $ContractsPath..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Force -Path "$ContractsPath\openapi" | Out-Null
    New-Item -ItemType Directory -Force -Path "$ContractsPath\asyncapi" | Out-Null

    @"
openapi: 3.1.0
info:
  title: Shared Service Contracts
  version: 1.0.0
paths: {}
"@ | Set-Content -Path "$ContractsPath\openapi\README.yaml" -Encoding UTF8

    @"
services:
  postgres:
    image: postgres:17-alpine
    container_name: sdd-postgres
    environment:
      POSTGRES_USER: dev
      POSTGRES_PASSWORD: dev
      POSTGRES_DB: app_db
    ports:
      - "5432:5432"
    volumes:
      - pgdata:/var/lib/postgresql/data

  nats:
    image: nats:2.10-alpine
    container_name: sdd-nats
    command: ["--jetstream", "--http_port", "8222"]
    ports:
      - "4222:4222"
      - "8222:8222"

volumes:
  pgdata:
"@ | Set-Content -Path "$ContractsPath\compose.yaml" -Encoding UTF8
}

Write-Host "Scaffolding new $Stack service '$Name' at $ServicePath..." -ForegroundColor Cyan

# Common .clineignore setup
@"
bin/
obj/
target/
.git/
.vs/
.idea/
*.lock
"@ | Set-Content -Path "$ServicePath\.clineignore" -Encoding UTF8

switch ($Stack) {
    "csharp" {
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\Domain\Entities", "$ServicePath\src\Domain\Interfaces" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\Application\UseCases", "$ServicePath\src\Application\DTOs" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\Infrastructure\Persistence", "$ServicePath\src\Infrastructure\Messaging" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\Api\Controllers" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\tests\UnitTests" | Out-Null

        @"
bin/
obj/
.vs/
*.user
*.suo
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        @"
# Cline Rules - $Name (C# / Clean Architecture)

## Architecture Boundaries
- **Domain:** Pure C# entities, value objects, and repository interfaces. ZERO external NuGet dependencies.
- **Application:** Use cases and DTOs (`record`). Depends ONLY on `Domain`.
- **Infrastructure:** EF Core / Dapper, message broker clients, external HTTP. Implements `Domain` interfaces.
- **Api:** Minimal APIs or Controllers. Depends ONLY on `Application` and DI setup.

## Coding & Verification Standards
- Use primary constructors, `record` for DTOs, and pass `CancellationToken` on all async methods.
- **Microservices Contracts:** When implementing external endpoints or events, read ONLY the specific target file in `../_shared-contracts/openapi/` or `../_shared-contracts/asyncapi/`.

## Workflow (Open WebUI Spec -> Cline Execution)
- Specifications (`proposal.md` and `tasks.md`) are authored externally in Open WebUI. Treat `openspec/changes/<active-feature>/` as the authoritative source of truth.
- Do NOT rewrite or expand specs unless a compiler/contract blocker is found.
- Read ONLY `.clinerules`, `openspec/changes/<active-feature>/`, and the referenced file in `../_shared-contracts/`.
- Run `dotnet test` after implementation and fix all errors before finishing.
- Keep responses concise.
"@ | Set-Content -Path "$ServicePath\.clinerules" -Encoding UTF8
    }

    "rust" {
        $CrateName = ($Name -replace '-', '_').ToLower()
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\domain", "$ServicePath\src\application", "$ServicePath\src\infrastructure", "$ServicePath\src\presentation", "$ServicePath\tests" | Out-Null

        @"
/target
**/*.rs.bk
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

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
"@ | Set-Content -Path "$ServicePath\Cargo.toml" -Encoding UTF8

        @"
pub mod domain;
pub mod application;
pub mod infrastructure;
pub mod presentation;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    println!("$Name initialized");
    Ok(())
}
"@ | Set-Content -Path "$ServicePath\src\main.rs" -Encoding UTF8

        "" | Set-Content -Path "$ServicePath\src\domain\mod.rs" -Encoding UTF8
        "" | Set-Content -Path "$ServicePath\src\application\mod.rs" -Encoding UTF8
        "" | Set-Content -Path "$ServicePath\src\infrastructure\mod.rs" -Encoding UTF8
        "" | Set-Content -Path "$ServicePath\src\presentation\mod.rs" -Encoding UTF8

        @"
# Cline Rules - $Name (Rust / Clean Architecture)

## Architecture Boundaries
- **domain:** Pure Rust structs, traits (repositories), and `thiserror` domain errors. No framework/I/O crates.
- **application:** Use cases orchestrating domain traits and DTOs. Depends ONLY on `domain`.
- **infrastructure:** Database, broker, and HTTP client implementations of `domain` traits.
- **presentation:** HTTP/gRPC handlers and DI wiring. Uses `anyhow` at boundary.

## Coding & Verification Standards
- NEVER use `.unwrap()` or `.expect()` in `src/` production code; propagate errors cleanly with `?`.
- **Microservices Contracts:** When implementing external endpoints or events, read ONLY the specific target file in `../_shared-contracts/openapi/` or `../_shared-contracts/asyncapi/`.

## Workflow (Open WebUI Spec -> Cline Execution)
- Specifications (`proposal.md` and `tasks.md`) are authored externally in Open WebUI. Treat `openspec/changes/<active-feature>/` as the authoritative source of truth.
- Do NOT rewrite or expand specs unless a compiler/contract blocker is found.
- Read ONLY `.clinerules`, `openspec/changes/<active-feature>/`, and the referenced file in `../_shared-contracts/`.
- Run `cargo test` after implementation and fix all compiler/clippy errors before finishing.
- Keep responses concise.
"@ | Set-Content -Path "$ServicePath\.clinerules" -Encoding UTF8
    }

    "java" {
        $PackageName = ($Name -replace '[^a-zA-Z0-9]', '').ToLower()
        $PkgPath = "$ServicePath\src\main\java\com\app\$PackageName"
        New-Item -ItemType Directory -Force -Path "$PkgPath\domain", "$PkgPath\application", "$PkgPath\infrastructure", "$PkgPath\presentation" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\test\java\com\app\$PackageName" | Out-Null

        @"
target/
!.mvn/wrapper/maven-wrapper.jar
.idea/
*.iml
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        @"
# Cline Rules - $Name (Java / Clean Architecture)

## Architecture Boundaries
- **domain:** Pure Java entities, value objects (`record`), and repository interfaces. ZERO Spring annotations (`@Entity`, `@Service`, etc.).
- **application:** Use cases and input/output DTOs. Depends ONLY on `domain`.
- **infrastructure:** Spring Data JPA, messaging adapters, external HTTP clients. Implements `domain` interfaces.
- **presentation:** REST Controllers and Spring `@Configuration` bean wiring. Depends ONLY on `application`.

## Coding & Verification Standards
- Use Java 21+ features (`record`, pattern matching) and strict constructor injection (no field `@Autowired`).
- **Microservices Contracts:** When implementing external endpoints or events, read ONLY the specific target file in `../_shared-contracts/openapi/` or `../_shared-contracts/asyncapi/`.

## Workflow (Open WebUI Spec -> Cline Execution)
- Specifications (`proposal.md` and `tasks.md`) are authored externally in Open WebUI. Treat `openspec/changes/<active-feature>/` as the authoritative source of truth.
- Do NOT rewrite or expand specs unless a compiler/contract blocker is found.
- Read ONLY `.clinerules`, `openspec/changes/<active-feature>/`, and the referenced file in `../_shared-contracts/`.
- Run `mvn test` after implementation and fix all errors before finishing.
- Keep responses concise.
"@ | Set-Content -Path "$ServicePath\.clinerules" -Encoding UTF8
    }
}

# Initialize Git and OpenSpec inside the newly created service directory
Push-Location $ServicePath
try {
    if (Get-Command git -ErrorAction SilentlyContinue) {
        Write-Host "Initializing Git repository..." -ForegroundColor Yellow
        git init -q
    } else {
        Write-Warning "Git not found in PATH. Skipping 'git init'."
    }

    if (Get-Command openspec -ErrorAction SilentlyContinue) {
        Write-Host "Initializing OpenSpec for Cline..." -ForegroundColor Yellow
        openspec init --tools cline
    } else {
        Write-Warning "OpenSpec CLI not found in PATH. Creating fallback folders."
        New-Item -ItemType Directory -Force -Path "$ServicePath\openspec\specs" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\openspec\changes" | Out-Null
    }

    # Write/update openspec/project.md with architecture context
    New-Item -ItemType Directory -Force -Path "$ServicePath\openspec" | Out-Null
    @"
# $Name ($Stack)
- Architecture: Clean Architecture (Domain -> Application -> Infrastructure -> Presentation/Api)
- Shared Contracts Path: ../_shared-contracts/
- Spec Authoring: Open WebUI + Open Terminal
- Implementation Agent: VS Code + Cline
"@ | Set-Content -Path "$ServicePath\openspec\project.md" -Encoding UTF8

    if (Get-Command git -ErrorAction SilentlyContinue) {
        git add .
        git commit -q -m "chore: initial $Stack service scaffold with OpenSpec and Cline rules"
    }
}
finally {
    Pop-Location
}

Write-Host "`nService '$Name' ($Stack) is ready at $ServicePath!" -ForegroundColor Green

if ($OpenVSCode) {
    code $ServicePath
}
