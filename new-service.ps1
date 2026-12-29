param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [ValidateSet("csharp", "rust", "java", "nodejs", "python", "expo-frontend")]
    [string]$Stack,

    [ValidateSet("hexagonal", "clean", "vsa", "fcis")]
    [string]$Architecture = "hexagonal",

    [string]$BasePath = $(if ($env:SDD_PROJECTS_DIR) { $env:SDD_PROJECTS_DIR } else { "C:\Projetos\SDD-projects" }),

    [switch]$OpenVSCode
)

$ErrorActionPreference = "Stop"

# Frontend defaults to Vertical Slice Architecture (VSA / Feature-Sliced)
if ($Stack -eq "expo-frontend" -and -not $PSBoundParameters.ContainsKey("Architecture")) {
    $Architecture = "vsa"
}

$InfraPath = if ($env:SDD_INFRA_DIR) { $env:SDD_INFRA_DIR } else { $PSScriptRoot }
$ServicePath = Join-Path $BasePath $Name

Write-Host "Using Projects Root : $BasePath" -ForegroundColor DarkGray
Write-Host "Using Infra Scripts : $InfraPath" -ForegroundColor DarkGray

if (Test-Path $ServicePath) {
    Write-Error "The project directory '$ServicePath' already exists. Choose a different name."
}

# Ensure shared contracts, templates, and infra helper scripts exist on first run
$ContractsPath = Join-Path $BasePath "_shared-contracts"
if (-not (Test-Path $ContractsPath)) {
    Write-Host "Initializing shared contracts, templates, and infrastructure helpers at $ContractsPath..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Force -Path "$ContractsPath\openapi" | Out-Null
    New-Item -ItemType Directory -Force -Path "$ContractsPath\asyncapi" | Out-Null

    $OpenApiSource = Join-Path $InfraPath "openapi-template-v1.yaml"
    $OpenApiDest   = "$ContractsPath\openapi\openapi-template-v1.yaml"
    if (Test-Path $OpenApiSource) {
        Copy-Item -Path $OpenApiSource -Destination $OpenApiDest -Force
    } else {
        @"
openapi: 3.1.0
info:
  title: Service REST API Contract Template
  version: 1.0.0
  description: >
    Standard synchronous REST contract template for microservices.
    Save inside `_shared-contracts/openapi/<service-name>-v1.yaml`.

servers:
  - url: http://localhost:8080
    description: Local development server

paths:
  /api/v1/orders:
    post:
      operationId: createOrder
      summary: Create a new order
      parameters:
        - `$ref: '#/components/parameters/CorrelationIdHeader'
        - `$ref: '#/components/parameters/IdempotencyKeyHeader'
      requestBody:
        required: true
        content:
          application/json:
            schema:
              `$ref: '#/components/schemas/CreateOrderRequest'
      responses:
        '201':
          description: Order created successfully
          headers:
            X-Correlation-Id:
              schema:
                type: string
                format: uuid
          content:
            application/json:
              schema:
                `$ref: '#/components/schemas/OrderResponse'
        '400':
          description: Validation error
          content:
            application/problem+json:
              schema:
                `$ref: '#/components/schemas/ProblemDetails'

  /api/v1/orders/{orderId}:
    get:
      operationId: getOrderById
      summary: Retrieve an order by ID
      parameters:
        - `$ref: '#/components/parameters/CorrelationIdHeader'
        - name: orderId
          in: path
          required: true
          schema:
            type: string
            format: uuid
      responses:
        '200':
          description: Order details
          content:
            application/json:
              schema:
                `$ref: '#/components/schemas/OrderResponse'
        '404':
          description: Order not found
          content:
            application/problem+json:
              schema:
                `$ref: '#/components/schemas/ProblemDetails'

components:
  parameters:
    CorrelationIdHeader:
      name: X-Correlation-Id
      in: header
      required: true
      description: Distributed tracing correlation identifier
      schema:
        type: string
        format: uuid
    IdempotencyKeyHeader:
      name: Idempotency-Key
      in: header
      required: false
      description: Unique key to guarantee safe retries on mutations
      schema:
        type: string
        format: uuid

  schemas:
    CreateOrderRequest:
      type: object
      additionalProperties: false
      required:
        - customerId
        - currency
        - items
      properties:
        customerId:
          type: string
          format: uuid
        currency:
          type: string
          pattern: '^[A-Z]{3}$'
          example: BRL
        items:
          type: array
          minItems: 1
          items:
            `$ref: '#/components/schemas/OrderItemDto'

    OrderItemDto:
      type: object
      additionalProperties: false
      required:
        - sku
        - quantity
        - unitPriceCents
      properties:
        sku:
          type: string
          minLength: 1
        quantity:
          type: integer
          minimum: 1
        unitPriceCents:
          type: integer
          format: int64
          minimum: 0

    OrderResponse:
      type: object
      additionalProperties: false
      required:
        - orderId
        - customerId
        - status
        - totalAmountCents
        - currency
        - createdAt
      properties:
        orderId:
          type: string
          format: uuid
        customerId:
          type: string
          format: uuid
        status:
          type: string
          enum: [PENDING, CONFIRMED, CANCELLED]
        totalAmountCents:
          type: integer
          format: int64
        currency:
          type: string
        createdAt:
          type: string
          format: date-time

    ProblemDetails:
      type: object
      required:
        - type
        - title
        - status
      properties:
        type:
          type: string
          format: uri
        title:
          type: string
        status:
          type: integer
        detail:
          type: string
        instance:
          type: string
"@ | Set-Content -Path $OpenApiDest -Encoding UTF8
    }

    $AsyncApiSource = Join-Path $InfraPath "asyncapi-template-v1.yaml"
    $AsyncApiDest   = "$ContractsPath\asyncapi\asyncapi-template-v1.yaml"
    if (Test-Path $AsyncApiSource) {
        Copy-Item -Path $AsyncApiSource -Destination $AsyncApiDest -Force
    } else {
        @"
asyncapi: 3.0.0
info:
  title: Service Event Contract Template
  version: 1.0.0
  description: >
    Standard asynchronous event contract template for NATS / message brokers.
    Save inside `_shared-contracts/asyncapi/<domain>-events-v1.yaml`.

servers:
  localNats:
    host: localhost:4222
    protocol: nats
    description: Local NATS JetStream broker

channels:
  ordersCreated:
    address: orders.v1.created
    messages:
      OrderCreated:
        `$ref: '#/components/messages/OrderCreatedMessage'

  ordersCancelled:
    address: orders.v1.cancelled
    messages:
      OrderCancelled:
        `$ref: '#/components/messages/OrderCancelledMessage'

operations:
  publishOrderCreated:
    action: send
    channel:
      `$ref: '#/channels/ordersCreated'
    messages:
      - `$ref: '#/channels/ordersCreated/messages/OrderCreated'

  consumeOrderCreated:
    action: receive
    channel:
      `$ref: '#/channels/ordersCreated'
    messages:
      - `$ref: '#/channels/ordersCreated/messages/OrderCreated'

components:
  messages:
    OrderCreatedMessage:
      name: OrderCreated
      title: Order Created Event
      contentType: application/json
      headers:
        `$ref: '#/components/schemas/EventMetadataHeaders'
      payload:
        `$ref: '#/components/schemas/OrderCreatedEnvelope'

    OrderCancelledMessage:
      name: OrderCancelled
      title: Order Cancelled Event
      contentType: application/json
      headers:
        `$ref: '#/components/schemas/EventMetadataHeaders'
      payload:
        `$ref: '#/components/schemas/OrderCancelledEnvelope'

  schemas:
    EventMetadataHeaders:
      type: object
      required:
        - correlation-id
        - event-id
        - event-type
      properties:
        correlation-id:
          type: string
          format: uuid
        event-id:
          type: string
          format: uuid
        event-type:
          type: string
          example: orders.v1.created

    OrderCreatedEnvelope:
      type: object
      additionalProperties: false
      required:
        - eventId
        - eventType
        - occurredAt
        - correlationId
        - sourceService
        - data
      properties:
        eventId:
          type: string
          format: uuid
        eventType:
          type: string
          const: orders.v1.created
        occurredAt:
          type: string
          format: date-time
        correlationId:
          type: string
          format: uuid
        sourceService:
          type: string
          example: project-csharp
        data:
          `$ref: '#/components/schemas/OrderCreatedData'

    OrderCreatedData:
      type: object
      additionalProperties: false
      required:
        - orderId
        - customerId
        - totalAmountCents
        - currency
      properties:
        orderId:
          type: string
          format: uuid
        customerId:
          type: string
          format: uuid
        totalAmountCents:
          type: integer
          format: int64
          minimum: 0
        currency:
          type: string
          pattern: '^[A-Z]{3}$'

    OrderCancelledEnvelope:
      type: object
      additionalProperties: false
      required:
        - eventId
        - eventType
        - occurredAt
        - correlationId
        - sourceService
        - data
      properties:
        eventId:
          type: string
          format: uuid
        eventType:
          type: string
          const: orders.v1.cancelled
        occurredAt:
          type: string
          format: date-time
        correlationId:
          type: string
          format: uuid
        sourceService:
          type: string
        data:
          type: object
          additionalProperties: false
          required:
            - orderId
            - reason
          properties:
            orderId:
              type: string
              format: uuid
            reason:
              type: string
"@ | Set-Content -Path $AsyncApiDest -Encoding UTF8
    }

    # 1. Template .env apontando para a infraestrutura sdd-infra em execução
    @"
# Infraestrutura SDD compartilhada (gerenciada pelo compose.yaml principal em sdd-infra)
# Suba a infra com: podman compose --env-file .env -f compose.yaml up -d

# PostgreSQL 17 + pgvector (sdd-postgres)
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_DB=sdd_db
POSTGRES_USER=sdd_user
POSTGRES_PASSWORD=change-me

# NATS JetStream (sdd-nats)
NATS_URL=nats://127.0.0.1:4222
NATS_MONITOR_URL=http://127.0.0.1:8222

# Keycloak OIDC (sdd-keycloak)
KEYCLOAK_ISSUER_URL=http://localhost:8090/realms/sdd
KEYCLOAK_CLIENT_ID=sdd-services

# OpenTelemetry Collector (sdd-otel-collector -> Jaeger/Loki/Prometheus)
OTEL_EXPORTER_OTLP_GRPC_ENDPOINT=http://127.0.0.1:4317
OTEL_EXPORTER_OTLP_HTTP_ENDPOINT=http://127.0.0.1:4318

# Gateway de IA Local (sdd-litellm)
OPENAI_BASE_URL=http://localhost:4000/v1
"@ | Set-Content -Path "$ContractsPath\.env.example" -Encoding UTF8

    # 2. Script utilitário para criar bancos isolados no sdd-postgres sem duplicar containers
    @"
param(
    [Parameter(Mandatory = `$true)]
    [string]`$DbName,
    [string]`$PgUser = "postgres",
    [switch]`$EnableVector
)

`$CleanDb = (`$DbName -replace '[^a-zA-Z0-9_]', '_').ToLower()

if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
    Write-Error "Podman não encontrado no PATH."
}

`$Running = podman ps --filter "name=^sdd-postgres$" --format "{{.Names}}"
if (`$Running -ne "sdd-postgres") {
    Write-Error "Container 'sdd-postgres' não está em execução. Inicie a infra principal primeiro."
}

`$Exists = podman exec sdd-postgres psql -U `$PgUser -tAc "SELECT 1 FROM pg_database WHERE datname='`$CleanDb';"
if (`$Exists -ne "1") {
    Write-Host "Criando banco '`$CleanDb' em sdd-postgres..." -ForegroundColor Cyan
    podman exec sdd-postgres psql -U `$PgUser -c "CREATE DATABASE `"`$CleanDb`";" | Out-Null
} else {
    Write-Host "Banco '`$CleanDb' já existe em sdd-postgres." -ForegroundColor DarkGray
}

if (`$EnableVector) {
    podman exec sdd-postgres psql -U `$PgUser -d `$CleanDb -c "CREATE EXTENSION IF NOT EXISTS vector;" | Out-Null
    Write-Host "Extensão 'vector' habilitada em '`$CleanDb'." -ForegroundColor Green
}
"@ | Set-Content -Path "$ContractsPath\create-db.ps1" -Encoding UTF8
}

Write-Host "Scaffolding '$Name' [Stack: $Stack | Architecture: $Architecture] at $ServicePath..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $ServicePath | Out-Null

# Helper: Get Architecture Rules section for .clinerules
function Get-ArchitectureRules {
    param([string]$Arch, [string]$TargetStack)
    if ($TargetStack -eq "expo-frontend") {
        return @"
## Architecture Boundaries (Feature-Sliced / Vertical Slice for Web + Android)
- **src/app/:** Expo Router file-based routes (`_layout.tsx`, `index.tsx`, etc.). Thin route wrappers that delegate rendering to `src/features/<feature>/`.
- **src/features/<feature-name>/:** Self-contained UI vertical slices (`screens/`, `components/`, `hooks/`). Features MUST NOT import internal files from other features.
- **src/shared/api/generated/:** Auto-generated TanStack Query hooks and Zod schemas produced by Orval from `../_shared-contracts/openapi/`. **NEVER edit manually.**
- **src/shared/ui/:** Reusable cross-platform UI primitives (`Button`, `Input`, `Card`, `ScreenContainer`).
- **src/shared/lib/:** Cross-platform storage adapters, HTTP client setup (`X-Correlation-Id` injection), and formatting utilities.
"@
    }

    switch ($Arch) {
        "hexagonal" {
            return @"
## Architecture Boundaries (Hexagonal / Ports & Adapters)
- **domain:** Pure business entities, value objects, and domain errors. ZERO external framework/I/O dependencies.
- **application/ports/in:** Driving ports (Use Case interfaces).
- **application/ports/out:** Driven ports (Repository, EventPublisher, ExternalClient interfaces).
- **application/usecases:** Use case implementations orchestrating domain and output ports. Depends ONLY on `domain` and `ports`.
- **adapters/in:** Driving adapters (REST Controllers, gRPC handlers, NATS/broker consumers). Calls `ports/in`.
- **adapters/out:** Driven adapters (Postgres repositories, NATS producers, HTTP clients). Implements `ports/out`.
"@
        }
        "clean" {
            return @"
## Architecture Boundaries (Clean Architecture)
- **domain:** Pure business entities, value objects, and repository interfaces. ZERO external framework dependencies.
- **application:** Use cases and input/output DTOs. Depends ONLY on `domain`.
- **infrastructure:** Database persistence, message broker clients, external HTTP adapters. Implements `domain` interfaces.
- **presentation / api:** REST Controllers, gRPC handlers, and DI wiring. Depends ONLY on `application`.
"@
        }
        "vsa" {
            return @"
## Architecture Boundaries (Vertical Slice Architecture)
- **shared:** Cross-cutting primitives, DB connection factory, broker client wrapper, and shared domain value objects.
- **features/<feature-name>/:** Self-contained vertical slice containing endpoint/handler, request/response DTOs, validation, business logic, and data access in one cohesive folder.
- **Isolation:** Slices MUST NOT import internal files from other slices; share logic only via `shared/`.
"@
        }
        "fcis" {
            return @"
## Architecture Boundaries (Functional Core, Imperative Shell)
- **core:** 100% pure, deterministic business logic, state machines, calculations, and validations. ZERO I/O, ZERO async, ZERO database or network calls.
- **shell/api:** HTTP/gRPC endpoints receiving external requests and delegating to shell workflows.
- **shell/messaging:** Broker consumers/producers handling serialization and transport.
- **shell/persistence:** Database queries and state storage.
- **Orchestration Rule:** `shell` reads data -> passes immutable values to `core` -> persists/publishes returned results.
"@
        }
    }
}

# Helper: Create directory structure under a source root
function New-ArchDirectories {
    param([string]$SrcRoot, [string]$Arch, [bool]$PascalCase = $false)
    switch ($Arch) {
        "hexagonal" {
            if ($PascalCase) {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Domain\Entities", "$SrcRoot\Domain\ValueObjects" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Application\Ports\In", "$SrcRoot\Application\Ports\Out", "$SrcRoot\Application\UseCases" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Adapters\In\Http", "$SrcRoot\Adapters\In\Messaging" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Adapters\Out\Persistence", "$SrcRoot\Adapters\Out\Messaging" | Out-Null
            } else {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\domain" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\application\ports\in", "$SrcRoot\application\ports\out", "$SrcRoot\application\usecases" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\adapters\in", "$SrcRoot\adapters\out" | Out-Null
            }
        }
        "clean" {
            if ($PascalCase) {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Domain\Entities", "$SrcRoot\Domain\Interfaces" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Application\UseCases", "$SrcRoot\Application\DTOs" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Infrastructure\Persistence", "$SrcRoot\Infrastructure\Messaging" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Api\Controllers" | Out-Null
            } else {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\domain", "$SrcRoot\application", "$SrcRoot\infrastructure", "$SrcRoot\presentation" | Out-Null
            }
        }
        "vsa" {
            if ($PascalCase) {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Shared\Database", "$SrcRoot\Shared\Messaging" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Features" | Out-Null
            } else {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\shared", "$SrcRoot\features" | Out-Null
            }
        }
        "fcis" {
            if ($PascalCase) {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Core" | Out-Null
                New-Item -ItemType Directory -Force -Path "$SrcRoot\Shell\Api", "$SrcRoot\Shell\Messaging", "$SrcRoot\Shell\Persistence" | Out-Null
            } else {
                New-Item -ItemType Directory -Force -Path "$SrcRoot\core", "$SrcRoot\shell\api", "$SrcRoot\shell\messaging", "$SrcRoot\shell\persistence" | Out-Null
            }
        }
    }
}

# Common .clineignore setup (includes Expo/Android build artifacts)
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
.venv/
venv/
__pycache__/
.pytest_cache/
.git/
.vs/
.idea/
*.lock
"@ | Set-Content -Path "$ServicePath\.clineignore" -Encoding UTF8

$ArchRules = Get-ArchitectureRules -Arch $Architecture -TargetStack $Stack

switch ($Stack) {
    "csharp" {
        New-ArchDirectories -SrcRoot "$ServicePath\src" -Arch $Architecture -PascalCase $true
        New-Item -ItemType Directory -Force -Path "$ServicePath\tests\UnitTests" | Out-Null
        $TestCmd = "dotnet test"

        @"
bin/
obj/
.vs/
*.user
*.suo
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        $LangStandards = @"
- Use .NET 8/9+ primary constructors, `record` for DTOs/Value Objects, and pass `CancellationToken` on all async methods.
- Use `xUnit` + `FluentAssertions` for unit tests.
"@
    }

    "rust" {
        $CrateName = ($Name -replace '-', '_').ToLower()
        New-ArchDirectories -SrcRoot "$ServicePath\src" -Arch $Architecture -PascalCase $false
        New-Item -ItemType Directory -Force -Path "$ServicePath\tests" | Out-Null
        $TestCmd = "cargo test"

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

        $Mods = switch ($Architecture) {
            "hexagonal" { "pub mod domain;`npub mod application;`npub mod adapters;" }
            "clean"     { "pub mod domain;`npub mod application;`npub mod infrastructure;`npub mod presentation;" }
            "vsa"       { "pub mod shared;`npub mod features;" }
            "fcis"      { "pub mod core;`npub mod shell;" }
        }

        @"
$Mods

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    println!("$Name ($Architecture) initialized");
    Ok(())
}
"@ | Set-Content -Path "$ServicePath\src\main.rs" -Encoding UTF8

        Get-ChildItem -Path "$ServicePath\src" -Directory | ForEach-Object {
            "" | Set-Content -Path "$($_.FullName)\mod.rs" -Encoding UTF8
        }

        $LangStandards = @"
- NEVER use `.unwrap()` or `.expect()` in `src/` production code; propagate errors cleanly with `?` and `thiserror`.
- Use `tokio` for async I/O and `serde` for contract serialization.
"@
    }

    "java" {
        $PackageName = ($Name -replace '[^a-zA-Z0-9]', '').ToLower()
        $PkgPath = "$ServicePath\src\main\java\com\app\$PackageName"
        New-ArchDirectories -SrcRoot $PkgPath -Arch $Architecture -PascalCase $false
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\test\java\com\app\$PackageName" | Out-Null
        $TestCmd = "mvn test"

        @"
target/
!.mvn/wrapper/maven-wrapper.jar
.idea/
*.iml
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        $LangStandards = @"
- Use Java 21+ features (`record`, pattern matching, sealed interfaces) and strict constructor injection (no field `@Autowired`).
- Keep `domain` / `core` free of Spring annotations (`@Entity`, `@Service`, `@Component`).
- Use JUnit 5 + Mockito for tests.
"@
    }

    "nodejs" {
        $PkgSlug = $Name.ToLower()
        New-ArchDirectories -SrcRoot "$ServicePath\src" -Arch $Architecture -PascalCase $false
        New-Item -ItemType Directory -Force -Path "$ServicePath\tests" | Out-Null
        $TestCmd = "npm test"

        @"
node_modules/
dist/
coverage/
.env
*.log
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        @"
{
  "name": "$PkgSlug",
  "version": "0.1.0",
  "private": true,
  "type": "module",
  "scripts": {
    "build": "tsc",
    "test": "vitest run"
  },
  "devDependencies": {
    "typescript": "^5.7.0",
    "vitest": "^2.1.0",
    "@types/node": "^22.0.0"
  }
}
"@ | Set-Content -Path "$ServicePath\package.json" -Encoding UTF8

        @"
{
  "compilerOptions": {
    "target": "ES2023",
    "module": "NodeNext",
    "moduleResolution": "NodeNext",
    "outDir": "./dist",
    "rootDir": "./src",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true
  },
  "include": ["src/**/*"]
}
"@ | Set-Content -Path "$ServicePath\tsconfig.json" -Encoding UTF8

        @"
console.log("$Name ($Architecture) initialized");
"@ | Set-Content -Path "$ServicePath\src\index.ts" -Encoding UTF8

        $LangStandards = @"
- Use TypeScript with strict mode (`strict: true`), ESM imports, and Zod or TypeBox for contract schema validation at boundaries.
- Avoid `any`; model domain errors explicitly and use `Vitest` for unit tests.
"@
    }

    "python" {
        $ModName = ($Name -replace '-', '_').ToLower()
        New-ArchDirectories -SrcRoot "$ServicePath\src\$ModName" -Arch $Architecture -PascalCase $false
        New-Item -ItemType Directory -Force -Path "$ServicePath\tests" | Out-Null
        "" | Set-Content -Path "$ServicePath\src\$ModName\__init__.py" -Encoding UTF8
        $TestCmd = "pytest"

        @"
.venv/
venv/
__pycache__/
*.py[cod]
.pytest_cache/
dist/
.env
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        @"
[project]
name = "$ModName"
version = "0.1.0"
requires-python = ">=3.12"
dependencies = [
    "pydantic>=2.9.0",
]

[project.optional-dependencies]
dev = [
    "pytest>=8.3.0",
    "pytest-asyncio>=0.24.0",
    "ruff>=0.7.0",
]

[tool.pytest.ini_options]
pythonpath = ["src"]
testpaths = ["tests"]
"@ | Set-Content -Path "$ServicePath\pyproject.toml" -Encoding UTF8

        $LangStandards = @"
- Use Python 3.12+ with strict type hints on all functions, `dataclass(frozen=True)` for pure domain models, and `Pydantic v2` at adapter/API boundaries.
- Use `pytest` for testing and keep `domain` / `core` free of FastAPI, SQLAlchemy, or broker imports.
"@
    }

    "expo-frontend" {
        $PkgSlug = $Name.ToLower()
        $AppScheme = ($Name -replace '[^a-zA-Z0-9]', '').ToLower()
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\app" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\features" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\src\shared\api\generated", "$ServicePath\src\shared\ui", "$ServicePath\src\shared\lib" | Out-Null
        New-Item -ItemType Directory -Force -Path "$ServicePath\tests" | Out-Null
        $TestCmd = "npm run typecheck && npm test"

        @"
node_modules/
.expo/
dist/
web-build/
android/
ios/
coverage/
.env
*.jks
*.p8
*.p12
*.key
*.mobileprovision
"@ | Set-Content -Path "$ServicePath\.gitignore" -Encoding UTF8

        @"
{
  "name": "$PkgSlug",
  "version": "0.1.0",
  "private": true,
  "main": "expo-router/entry",
  "scripts": {
    "start": "expo start",
    "web": "expo start --web",
    "android": "expo start --android",
    "generate:api": "orval --config ./orval.config.ts",
    "typecheck": "tsc --noEmit",
    "test": "vitest run"
  },
  "dependencies": {
    "expo": "~52.0.0",
    "expo-router": "~4.0.0",
    "expo-status-bar": "~2.0.0",
    "react": "18.3.1",
    "react-dom": "18.3.1",
    "react-native": "0.76.5",
    "react-native-web": "~0.19.13",
    "react-native-safe-area-context": "4.12.0",
    "react-native-screens": "~4.4.0",
    "@tanstack/react-query": "^5.62.0",
    "nativewind": "^4.1.23",
    "zod": "^3.24.0"
  },
  "devDependencies": {
    "@types/react": "~18.3.12",
    "typescript": "^5.7.0",
    "tailwindcss": "^3.4.17",
    "orval": "^7.4.0",
    "vitest": "^2.1.0"
  }
}
"@ | Set-Content -Path "$ServicePath\package.json" -Encoding UTF8

        @"
{
  "expo": {
    "name": "$Name",
    "slug": "$PkgSlug",
    "version": "1.0.0",
    "scheme": "$AppScheme",
    "orientation": "portrait",
    "userInterfaceStyle": "automatic",
    "newArchEnabled": true,
    "android": {
      "package": "com.app.$AppScheme"
    },
    "web": {
      "bundler": "metro",
      "output": "single"
    },
    "plugins": [
      "expo-router"
    ]
  }
}
"@ | Set-Content -Path "$ServicePath\app.json" -Encoding UTF8

        @"
{
  "extends": "expo/tsconfig.base",
  "compilerOptions": {
    "strict": true,
    "paths": {
      "@/*": ["./src/*"]
    }
  },
  "include": ["**/*.ts", "**/*.tsx", ".expo/types/**/*.ts", "expo-env.d.ts", "nativewind-env.d.ts"]
}
"@ | Set-Content -Path "$ServicePath\tsconfig.json" -Encoding UTF8

        @"
/** @type {import('tailwindcss').Config} */
module.exports = {
  content: [
    "./src/app/**/*.{js,jsx,ts,tsx}",
    "./src/features/**/*.{js,jsx,ts,tsx}",
    "./src/shared/**/*.{js,jsx,ts,tsx}"
  ],
  presets: [require("nativewind/preset")],
  theme: {
    extend: {},
  },
  plugins: [],
};
"@ | Set-Content -Path "$ServicePath\tailwind.config.js" -Encoding UTF8

        @"
const { getDefaultConfig } = require("expo/metro-config");
const { withNativeWind } = require("nativewind/metro");

const config = getDefaultConfig(__dirname);

module.exports = withNativeWind(config, { input: "./src/app/global.css" });
"@ | Set-Content -Path "$ServicePath\metro.config.js" -Encoding UTF8

        @"
module.exports = function (api) {
  api.cache(true);
  return {
    presets: [
      ["babel-preset-expo", { jsxImportSource: "nativewind" }],
      "nativewind/babel",
    ],
  };
};
"@ | Set-Content -Path "$ServicePath\babel.config.js" -Encoding UTF8

        @"
@tailwind base;
@tailwind components;
@tailwind utilities;
"@ | Set-Content -Path "$ServicePath\src\app\global.css" -Encoding UTF8

        @"
/// <reference types="nativewind/types" />
"@ | Set-Content -Path "$ServicePath\nativewind-env.d.ts" -Encoding UTF8

        @"
import { defineConfig } from 'orval';

export default defineConfig({
  sharedApi: {
    input: {
      target: '../_shared-contracts/openapi/openapi-template-v1.yaml',
    },
    output: {
      mode: 'tags-split',
      target: './src/shared/api/generated/endpoints.ts',
      schemas: './src/shared/api/generated/model',
      client: 'react-query',
      mock: false,
    },
  },
});
"@ | Set-Content -Path "$ServicePath\orval.config.ts" -Encoding UTF8

        @"
import './global.css';
import { Stack } from 'expo-router';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';

const queryClient = new QueryClient();

export default function RootLayout() {
  return (
    <QueryClientProvider client={queryClient}>
      <Stack />
    </QueryClientProvider>
  );
}
"@ | Set-Content -Path "$ServicePath\src\app\_layout.tsx" -Encoding UTF8

        @"
import { View, Text } from 'react-native';

export default function HomeScreen() {
  return (
    <View className="flex-1 items-center justify-center bg-slate-950 px-6">
      <Text className="text-xl font-bold text-white">
        $Name
      </Text>
      <Text className="mt-2 text-sm text-slate-400">
        Browser + Android Ready (NativeWind v4 + Orval)
      </Text>
    </View>
  );
}
"@ | Set-Content -Path "$ServicePath\src\app\index.tsx" -Encoding UTF8

        $LangStandards = @"
- **Cross-Platform (Browser + Android):** Use React Native primitives (`View`, `Text`, `Pressable`, `FlatList`, `SafeAreaView`) styled with NativeWind (`className`). NEVER use raw HTML tags (`div`, `span`, `button`) or direct `window.localStorage` without a cross-platform adapter.
- **API Client Generation (Orval):** NEVER write manual `fetch` or `axios` calls for backend endpoints. Update `orval.config.ts` to point to the target file in `../_shared-contracts/openapi/` and run `npm run generate:api` to generate TanStack Query hooks and TypeScript types.
- **Strict TypeScript:** Avoid `any`; use Zod schemas for form validation.
"@
    }
}

# Write .clinerules combining Architecture + Language + Infra + Open WebUI -> Cline workflow
@"
# Cline Rules - $Name ($Stack | $Architecture)

$ArchRules

## Shared SDD Infrastructure (Host / Podman Ports)
- **Do NOT create local Docker/Podman compose files** for Postgres, NATS, Keycloak, or Observability; connect directly to the running `sdd-infra` stack:
  - **PostgreSQL 17 (`pgvector`):** `127.0.0.1:5432`
  - **NATS JetStream:** `nats://127.0.0.1:4222` (Monitor: `http://127.0.0.1:8222`)
  - **Keycloak OIDC (Realm `sdd`):** `http://localhost:8090/realms/sdd`
  - **OpenTelemetry Collector:** gRPC `http://127.0.0.1:4317` / HTTP `http://127.0.0.1:4318` (traces in Jaeger `:16686`, logs in Loki `:3100`)
  - **LiteLLM OpenAI Proxy:** `http://localhost:4000/v1`

## Coding & Verification Standards
$LangStandards
- **Microservices Contracts:** When implementing external endpoints, events, or API clients, read ONLY the specific target file in `../_shared-contracts/openapi/` or `../_shared-contracts/asyncapi/`.
- **Telemetry & Correlation:** Propagate `X-Correlation-Id` across HTTP headers and NATS message headers (`correlation-id`) and export OTel traces to `127.0.0.1:4317` (or `:4318`).

## Workflow (Open WebUI Spec -> Cline Execution)
- Specifications (`proposal.md` and `tasks.md`) are authored externally in Open WebUI. Treat `openspec/changes/<active-feature>/` as the authoritative source of truth.
- Do NOT rewrite or expand specs unless a compiler/contract blocker is found.
- Read ONLY `.clinerules`, `openspec/changes/<active-feature>/`, and the referenced file in `../_shared-contracts/`.
- Run `$TestCmd` after implementation and fix all errors before finishing.
- Keep responses concise.
"@ | Set-Content -Path "$ServicePath\.clinerules" -Encoding UTF8

# Provisionar banco de dados isolado e .env.example do serviço
$DbSlug = ($Name -replace '[^a-zA-Z0-9_]', '_').ToLower()
if ($Stack -ne "expo-frontend") {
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
"@ | Set-Content -Path "$ServicePath\.env.example" -Encoding UTF8

    $PgUser = if ($env:POSTGRES_USER) { $env:POSTGRES_USER } else { "postgres" }
    if (Get-Command podman -ErrorAction SilentlyContinue) {
        $PgRunning = podman ps --filter "name=^sdd-postgres$" --format "{{.Names}}" 2>$null
        if ($PgRunning -eq "sdd-postgres") {
            & "$ContractsPath\create-db.ps1" -DbName $DbSlug -PgUser $PgUser
        } else {
            Write-Warning "Container 'sdd-postgres' parado. Execute '$ContractsPath\create-db.ps1 -DbName $DbSlug' quando subir a infra."
        }
    }
}

# Initialize Git and OpenSpec inside the newly created project directory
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

    New-Item -ItemType Directory -Force -Path "$ServicePath\openspec" | Out-Null
    @"
# $Name ($Stack)
- Architecture: $Architecture
- Test Command: $TestCmd
- Shared Contracts Path: ../_shared-contracts/
- Workspace Mount (Open Terminal): /workspace/$Name
- Infrastructure Endpoints: Postgres (`127.0.0.1:5432` / DB: `$DbSlug`), NATS (`127.0.0.1:4222`), Keycloak (`http://localhost:8090/realms/sdd`), OTel (`127.0.0.1:4317`)
- Spec Authoring: Open WebUI + Open Terminal
- Implementation Agent: VS Code + Cline
"@ | Set-Content -Path "$ServicePath\openspec\project.md" -Encoding UTF8

    if (Get-Command git -ErrorAction SilentlyContinue) {
        git add .
        git commit -q -m "chore: initial $Stack ($Architecture) project scaffold"
    }
}
finally {
    Pop-Location
}

Write-Host "`nProject '$Name' ($Stack / $Architecture) is ready at $ServicePath!" -ForegroundColor Green

if ($OpenVSCode) {
    code $ServicePath
}
