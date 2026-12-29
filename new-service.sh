#!/usr/bin/env bash
set -euo pipefail

# Default values
NAME=""
STACK=""
ARCHITECTURE=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_PATH="${SDD_INFRA_DIR:-$SCRIPT_DIR}"
DEFAULT_BASE="/mnt/c/Projetos/SDD-projects"
BASE_PATH="${SDD_PROJECTS_DIR:-$DEFAULT_BASE}"
OPEN_VSCODE=false

usage() {
    cat <<EOF
Usage: $(basename "$0") --name <project-name> --stack <stack> [options]

Required:
  -n, --name <name>           Project or microservice name (e.g., project-rust)
  -s, --stack <stack>         csharp | rust | java | nodejs | python | expo-frontend

Optional:
  -a, --architecture <arch>   hexagonal | clean | vsa | fcis (default: hexagonal, or vsa for expo-frontend)
  -b, --base-path <path>      Root directory for projects (default: \$SDD_PROJECTS_DIR or $DEFAULT_BASE)
  -o, --open                  Open project in VS Code after scaffolding
  -h, --help                  Show this help message
EOF
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--name)
            NAME="$2"
            shift 2
            ;;
        -s|--stack)
            STACK="$2"
            shift 2
            ;;
        -a|--architecture)
            ARCHITECTURE="$2"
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

if [[ -z "$NAME" || -z "$STACK" ]]; then
    echo "Error: --name and --stack are required." >&2
    usage
fi

case "$STACK" in
    csharp|rust|java|nodejs|python|expo-frontend) ;;
    *)
        echo "Error: Invalid stack '$STACK'. Allowed: csharp, rust, java, nodejs, python, expo-frontend" >&2
        exit 1
        ;;
esac

if [[ -z "$ARCHITECTURE" ]]; then
    if [[ "$STACK" == "expo-frontend" ]]; then
        ARCHITECTURE="vsa"
    else
        ARCHITECTURE="hexagonal"
    fi
fi

case "$ARCHITECTURE" in
    hexagonal|clean|vsa|fcis) ;;
    *)
        echo "Error: Invalid architecture '$ARCHITECTURE'. Allowed: hexagonal, clean, vsa, fcis" >&2
        exit 1
        ;;
esac

SERVICE_PATH="$BASE_PATH/$NAME"

echo -e "\033[90mUsing Projects Root : $BASE_PATH\033[0m"
echo -e "\033[90mUsing Infra Scripts : $INFRA_PATH\033[0m"

if [[ -e "$SERVICE_PATH" ]]; then
    echo "Error: The project directory '$SERVICE_PATH' already exists. Choose a different name." >&2
    exit 1
fi

# Ensure shared contracts, templates, and infra helper scripts exist on first run
CONTRACTS_PATH="$BASE_PATH/_shared-contracts"
if [[ ! -d "$CONTRACTS_PATH" ]]; then
    echo -e "\033[36mInitializing shared contracts, templates, and infrastructure helpers at $CONTRACTS_PATH...\033[0m"
    mkdir -p "$CONTRACTS_PATH/openapi" "$CONTRACTS_PATH/asyncapi"

    OPENAPI_SRC="$INFRA_PATH/openapi-template-v1.yaml"
    OPENAPI_DEST="$CONTRACTS_PATH/openapi/openapi-template-v1.yaml"
    if [[ -f "$OPENAPI_SRC" ]]; then
        cp -f "$OPENAPI_SRC" "$OPENAPI_DEST"
    else
        cat <<'EOF' > "$OPENAPI_DEST"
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
        - $ref: '#/components/parameters/CorrelationIdHeader'
        - $ref: '#/components/parameters/IdempotencyKeyHeader'
      requestBody:
        required: true
        content:
          application/json:
            schema:
              $ref: '#/components/schemas/CreateOrderRequest'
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
                $ref: '#/components/schemas/OrderResponse'
        '400':
          description: Validation error
          content:
            application/problem+json:
              schema:
                $ref: '#/components/schemas/ProblemDetails'

  /api/v1/orders/{orderId}:
    get:
      operationId: getOrderById
      summary: Retrieve an order by ID
      parameters:
        - $ref: '#/components/parameters/CorrelationIdHeader'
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
                $ref: '#/components/schemas/OrderResponse'
        '404':
          description: Order not found
          content:
            application/problem+json:
              schema:
                $ref: '#/components/schemas/ProblemDetails'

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
            $ref: '#/components/schemas/OrderItemDto'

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
EOF
    fi

    ASYNCAPI_SRC="$INFRA_PATH/asyncapi-template-v1.yaml"
    ASYNCAPI_DEST="$CONTRACTS_PATH/asyncapi/asyncapi-template-v1.yaml"
    if [[ -f "$ASYNCAPI_SRC" ]]; then
        cp -f "$ASYNCAPI_SRC" "$ASYNCAPI_DEST"
    else
        cat <<'EOF' > "$ASYNCAPI_DEST"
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
        $ref: '#/components/messages/OrderCreatedMessage'

  ordersCancelled:
    address: orders.v1.cancelled
    messages:
      OrderCancelled:
        $ref: '#/components/messages/OrderCancelledMessage'

operations:
  publishOrderCreated:
    action: send
    channel:
      $ref: '#/channels/ordersCreated'
    messages:
      - $ref: '#/channels/ordersCreated/messages/OrderCreated'

  consumeOrderCreated:
    action: receive
    channel:
      $ref: '#/channels/ordersCreated'
    messages:
      - $ref: '#/channels/ordersCreated/messages/OrderCreated'

components:
  messages:
    OrderCreatedMessage:
      name: OrderCreated
      title: Order Created Event
      contentType: application/json
      headers:
        $ref: '#/components/schemas/EventMetadataHeaders'
      payload:
        $ref: '#/components/schemas/OrderCreatedEnvelope'

    OrderCancelledMessage:
      name: OrderCancelled
      title: Order Cancelled Event
      contentType: application/json
      headers:
        $ref: '#/components/schemas/EventMetadataHeaders'
      payload:
        $ref: '#/components/schemas/OrderCancelledEnvelope'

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
          $ref: '#/components/schemas/OrderCreatedData'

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
EOF
    fi

    # 1. Template .env apontando para a infraestrutura sdd-infra em execução
    cat <<'EOF' > "$CONTRACTS_PATH/.env.example"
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
EOF

    # 2. Script utilitário para criar bancos isolados no sdd-postgres sem duplicar containers
    cat <<'EOF' > "$CONTRACTS_PATH/create-db.sh"
#!/usr/bin/env bash
set -euo pipefail

DB_NAME="${1:-}"
PG_USER="${POSTGRES_USER:-postgres}"
ENABLE_VECTOR="${2:-false}"

if [[ -z "$DB_NAME" ]]; then
    echo "Uso: $0 <nome_do_banco> [--vector]" >&2
    exit 1
fi

CLEAN_DB="$(echo "$DB_NAME" | tr -cs '[:alnum:]_' '_' | tr '[:upper:]' '[:lower:]' | sed 's/^_//;s/_$//')"

if ! command -v podman >/dev/null 2>&1; then
    echo "Erro: Podman não encontrado no PATH." >&2
    exit 1
fi

if [[ "$(podman ps --filter "name=^sdd-postgres$" --format "{{.Names}}")" != "sdd-postgres" ]]; then
    echo "Erro: Container 'sdd-postgres' não está em execução. Inicie a infra principal primeiro." >&2
    exit 1
fi

EXISTS="$(podman exec sdd-postgres psql -U "$PG_USER" -tAc "SELECT 1 FROM pg_database WHERE datname='$CLEAN_DB';")"
if [[ "$EXISTS" != "1" ]]; then
    echo -e "\033[36mCriando banco '$CLEAN_DB' em sdd-postgres...\033[0m"
    podman exec sdd-postgres psql -U "$PG_USER" -c "CREATE DATABASE \"$CLEAN_DB\";" >/dev/null
else
    echo -e "\033[90mBanco '$CLEAN_DB' já existe em sdd-postgres.\033[0m"
fi

if [[ "$ENABLE_VECTOR" == "--vector" || "$ENABLE_VECTOR" == "true" ]]; then
    podman exec sdd-postgres psql -U "$PG_USER" -d "$CLEAN_DB" -c "CREATE EXTENSION IF NOT EXISTS vector;" >/dev/null
    echo -e "\033[32mExtensão 'vector' habilitada em '$CLEAN_DB'.\033[0m"
fi
EOF
    chmod +x "$CONTRACTS_PATH/create-db.sh"
fi

echo -e "\033[36mScaffolding '$NAME' [Stack: $STACK | Architecture: $ARCHITECTURE] at $SERVICE_PATH...\033[0m"

mkdir -p "$SERVICE_PATH"

# Common .clineignore
cat <<'EOF' > "$SERVICE_PATH/.clineignore"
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
EOF

get_arch_rules() {
    local arch="$1"
    local stack="$2"
    if [[ "$stack" == "expo-frontend" ]]; then
        cat <<'EOF'
## Architecture Boundaries (Feature-Sliced / Vertical Slice for Web + Android)
- **src/app/:** Expo Router file-based routes (`_layout.tsx`, `index.tsx`, etc.). Thin route wrappers that delegate rendering to `src/features/<feature>/`.
- **src/features/<feature-name>/:** Self-contained UI vertical slices (`screens/`, `components/`, `hooks/`). Features MUST NOT import internal files from other features.
- **src/shared/api/generated/:** Auto-generated TanStack Query hooks and Zod schemas produced by Orval from `../_shared-contracts/openapi/`. **NEVER edit manually.**
- **src/shared/ui/:** Reusable cross-platform UI primitives (`Button`, `Input`, `Card`, `ScreenContainer`).
- **src/shared/lib/:** Cross-platform storage adapters, HTTP client setup (`X-Correlation-Id` injection), and formatting utilities.
EOF
        return
    fi

    case "$arch" in
        hexagonal)
            cat <<'EOF'
## Architecture Boundaries (Hexagonal / Ports & Adapters)
- **domain:** Pure business entities, value objects, and domain errors. ZERO external framework/I/O dependencies.
- **application/ports/in:** Driving ports (Use Case interfaces).
- **application/ports/out:** Driven ports (Repository, EventPublisher, ExternalClient interfaces).
- **application/usecases:** Use case implementations orchestrating domain and output ports. Depends ONLY on `domain` and `ports`.
- **adapters/in:** Driving adapters (REST Controllers, gRPC handlers, NATS/broker consumers). Calls `ports/in`.
- **adapters/out:** Driven adapters (Postgres repositories, NATS producers, HTTP clients). Implements `ports/out`.
EOF
            ;;
        clean)
            cat <<'EOF'
## Architecture Boundaries (Clean Architecture)
- **domain:** Pure business entities, value objects, and repository interfaces. ZERO external framework dependencies.
- **application:** Use cases and input/output DTOs. Depends ONLY on `domain`.
- **infrastructure:** Database persistence, message broker clients, external HTTP adapters. Implements `domain` interfaces.
- **presentation / api:** REST Controllers, gRPC handlers, and DI wiring. Depends ONLY on `application`.
EOF
            ;;
        vsa)
            cat <<'EOF'
## Architecture Boundaries (Vertical Slice Architecture)
- **shared:** Cross-cutting primitives, DB connection factory, broker client wrapper, and shared domain value objects.
- **features/<feature-name>/:** Self-contained vertical slice containing endpoint/handler, request/response DTOs, validation, business logic, and data access in one cohesive folder.
- **Isolation:** Slices MUST NOT import internal files from other slices; share logic only via `shared/`.
EOF
            ;;
        fcis)
            cat <<'EOF'
## Architecture Boundaries (Functional Core, Imperative Shell)
- **core:** 100% pure, deterministic business logic, state machines, calculations, and validations. ZERO I/O, ZERO async, ZERO database or network calls.
- **shell/api:** HTTP/gRPC endpoints receiving external requests and delegating to shell workflows.
- **shell/messaging:** Broker consumers/producers handling serialization and transport.
- **shell/persistence:** Database queries and state storage.
- **Orchestration Rule:** `shell` reads data -> passes immutable values to `core` -> persists/publishes returned results.
EOF
            ;;
    esac
}

create_arch_dirs() {
    local src_root="$1"
    local arch="$2"
    local pascal="$3"

    case "$arch" in
        hexagonal)
            if [[ "$pascal" == "true" ]]; then
                mkdir -p "$src_root/Domain/Entities" "$src_root/Domain/ValueObjects"
                mkdir -p "$src_root/Application/Ports/In" "$src_root/Application/Ports/Out" "$src_root/Application/UseCases"
                mkdir -p "$src_root/Adapters/In/Http" "$src_root/Adapters/In/Messaging"
                mkdir -p "$src_root/Adapters/Out/Persistence" "$src_root/Adapters/Out/Messaging"
            else
                mkdir -p "$src_root/domain"
                mkdir -p "$src_root/application/ports/in" "$src_root/application/ports/out" "$src_root/application/usecases"
                mkdir -p "$src_root/adapters/in" "$src_root/adapters/out"
            fi
            ;;
        clean)
            if [[ "$pascal" == "true" ]]; then
                mkdir -p "$src_root/Domain/Entities" "$src_root/Domain/Interfaces"
                mkdir -p "$src_root/Application/UseCases" "$src_root/Application/DTOs"
                mkdir -p "$src_root/Infrastructure/Persistence" "$src_root/Infrastructure/Messaging"
                mkdir -p "$src_root/Api/Controllers"
            else
                mkdir -p "$src_root/domain" "$src_root/application" "$src_root/infrastructure" "$src_root/presentation"
            fi
            ;;
        vsa)
            if [[ "$pascal" == "true" ]]; then
                mkdir -p "$src_root/Shared/Database" "$src_root/Shared/Messaging" "$src_root/Features"
            else
                mkdir -p "$src_root/shared" "$src_root/features"
            fi
            ;;
        fcis)
            if [[ "$pascal" == "true" ]]; then
                mkdir -p "$src_root/Core" "$src_root/Shell/Api" "$src_root/Shell/Messaging" "$src_root/Shell/Persistence"
            else
                mkdir -p "$src_root/core" "$src_root/shell/api" "$src_root/shell/messaging" "$src_root/shell/persistence"
            fi
            ;;
    esac
}

ARCH_RULES="$(get_arch_rules "$ARCHITECTURE" "$STACK")"
TEST_CMD=""
LANG_STANDARDS=""

case "$STACK" in
    csharp)
        create_arch_dirs "$SERVICE_PATH/src" "$ARCHITECTURE" "true"
        mkdir -p "$SERVICE_PATH/tests/UnitTests"
        TEST_CMD="dotnet test"

        cat <<'EOF' > "$SERVICE_PATH/.gitignore"
bin/
obj/
.vs/
*.user
*.suo
EOF

        LANG_STANDARDS='- Use .NET 8/9+ primary constructors, `record` for DTOs/Value Objects, and pass `CancellationToken` on all async methods.
- Use `xUnit` + `FluentAssertions` for unit tests.'
        ;;

    rust)
        CRATE_NAME="$(echo "$NAME" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
        create_arch_dirs "$SERVICE_PATH/src" "$ARCHITECTURE" "false"
        mkdir -p "$SERVICE_PATH/tests"
        TEST_CMD="cargo test"

        cat <<'EOF' > "$SERVICE_PATH/.gitignore"
/target
**/*.rs.bk
EOF

        cat <<EOF > "$SERVICE_PATH/Cargo.toml"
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

        case "$ARCHITECTURE" in
            hexagonal) MODS=$'pub mod domain;\npub mod application;\npub mod adapters;' ;;
            clean)     MODS=$'pub mod domain;\npub mod application;\npub mod infrastructure;\npub mod presentation;' ;;
            vsa)       MODS=$'pub mod shared;\npub mod features;' ;;
            fcis)      MODS=$'pub mod core;\npub mod shell;' ;;
        esac

        cat <<EOF > "$SERVICE_PATH/src/main.rs"
$MODS

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    println!("$NAME ($ARCHITECTURE) initialized");
    Ok(())
}
EOF

        for dir in "$SERVICE_PATH/src"/*/; do
            [[ -d "$dir" ]] && : > "${dir}mod.rs"
        done

        LANG_STANDARDS='- NEVER use `.unwrap()` or `.expect()` in `src/` production code; propagate errors cleanly with `?` and `thiserror`.
- Use `tokio` for async I/O and `serde` for contract serialization.'
        ;;

    java)
        PACKAGE_NAME="$(echo "$NAME" | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')"
        PKG_PATH="$SERVICE_PATH/src/main/java/com/app/$PACKAGE_NAME"
        create_arch_dirs "$PKG_PATH" "$ARCHITECTURE" "false"
        mkdir -p "$SERVICE_PATH/src/test/java/com/app/$PACKAGE_NAME"
        TEST_CMD="mvn test"

        cat <<'EOF' > "$SERVICE_PATH/.gitignore"
target/
!.mvn/wrapper/maven-wrapper.jar
.idea/
*.iml
EOF

        LANG_STANDARDS='- Use Java 21+ features (`record`, pattern matching, sealed interfaces) and strict constructor injection (no field `@Autowired`).
- Keep `domain` / `core` free of Spring annotations (`@Entity`, `@Service`, `@Component`).
- Use JUnit 5 + Mockito for tests.'
        ;;

    nodejs)
        PKG_SLUG="$(echo "$NAME" | tr '[:upper:]' '[:lower:]')"
        create_arch_dirs "$SERVICE_PATH/src" "$ARCHITECTURE" "false"
        mkdir -p "$SERVICE_PATH/tests"
        TEST_CMD="npm test"

        cat <<'EOF' > "$SERVICE_PATH/.gitignore"
node_modules/
dist/
coverage/
.env
*.log
EOF

        cat <<EOF > "$SERVICE_PATH/package.json"
{
  "name": "$PKG_SLUG",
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
EOF

        cat <<'EOF' > "$SERVICE_PATH/tsconfig.json"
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
EOF

        cat <<EOF > "$SERVICE_PATH/src/index.ts"
console.log("$NAME ($ARCHITECTURE) initialized");
EOF

        LANG_STANDARDS='- Use TypeScript with strict mode (`strict: true`), ESM imports, and Zod or TypeBox for contract schema validation at boundaries.
- Avoid `any`; model domain errors explicitly and use `Vitest` for unit tests.'
        ;;

    python)
        MOD_NAME="$(echo "$NAME" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
        create_arch_dirs "$SERVICE_PATH/src/$MOD_NAME" "$ARCHITECTURE" "false"
        mkdir -p "$SERVICE_PATH/tests"
        : > "$SERVICE_PATH/src/$MOD_NAME/__init__.py"
        TEST_CMD="pytest"

        cat <<'EOF' > "$SERVICE_PATH/.gitignore"
.venv/
venv/
__pycache__/
*.py[cod]
.pytest_cache/
dist/
.env
EOF

        cat <<EOF > "$SERVICE_PATH/pyproject.toml"
[project]
name = "$MOD_NAME"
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
EOF

        LANG_STANDARDS='- Use Python 3.12+ with strict type hints on all functions, `dataclass(frozen=True)` for pure domain models, and `Pydantic v2` at adapter/API boundaries.
- Use `pytest` for testing and keep `domain` / `core` free of FastAPI, SQLAlchemy, or broker imports.'
        ;;

    expo-frontend)
        PKG_SLUG="$(echo "$NAME" | tr '[:upper:]' '[:lower:]')"
        APP_SCHEME="$(echo "$NAME" | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')"
        mkdir -p "$SERVICE_PATH/src/app" "$SERVICE_PATH/src/features"
        mkdir -p "$SERVICE_PATH/src/shared/api/generated" "$SERVICE_PATH/src/shared/ui" "$SERVICE_PATH/src/shared/lib"
        mkdir -p "$SERVICE_PATH/tests"
        TEST_CMD="npm run typecheck && npm test"

        cat <<'EOF' > "$SERVICE_PATH/.gitignore"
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
EOF

        cat <<EOF > "$SERVICE_PATH/package.json"
{
  "name": "$PKG_SLUG",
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
EOF

        cat <<EOF > "$SERVICE_PATH/app.json"
{
  "expo": {
    "name": "$Name",
    "slug": "$PKG_SLUG",
    "version": "1.0.0",
    "scheme": "$APP_SCHEME",
    "orientation": "portrait",
    "userInterfaceStyle": "automatic",
    "newArchEnabled": true,
    "android": {
      "package": "com.app.$APP_SCHEME"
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
EOF

        cat <<'EOF' > "$SERVICE_PATH/tsconfig.json"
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
EOF

        cat <<'EOF' > "$SERVICE_PATH/tailwind.config.js"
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
EOF

        cat <<'EOF' > "$SERVICE_PATH/metro.config.js"
const { getDefaultConfig } = require("expo/metro-config");
const { withNativeWind } = require("nativewind/metro");

const config = getDefaultConfig(__dirname);

module.exports = withNativeWind(config, { input: "./src/app/global.css" });
EOF

        cat <<'EOF' > "$SERVICE_PATH/babel.config.js"
module.exports = function (api) {
  api.cache(true);
  return {
    presets: [
      ["babel-preset-expo", { jsxImportSource: "nativewind" }],
      "nativewind/babel",
    ],
  };
};
EOF

        cat <<'EOF' > "$SERVICE_PATH/src/app/global.css"
@tailwind base;
@tailwind components;
@tailwind utilities;
EOF

        cat <<'EOF' > "$SERVICE_PATH/nativewind-env.d.ts"
/// <reference types="nativewind/types" />
EOF

        cat <<'EOF' > "$SERVICE_PATH/orval.config.ts"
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
EOF

        cat <<'EOF' > "$SERVICE_PATH/src/app/_layout.tsx"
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
EOF

        cat <<EOF > "$SERVICE_PATH/src/app/index.tsx"
import { View, Text } from 'react-native';

export default function HomeScreen() {
  return (
    <View className="flex-1 items-center justify-center bg-slate-950 px-6">
      <Text className="text-xl font-bold text-white">
        $NAME
      </Text>
      <Text className="mt-2 text-sm text-slate-400">
        Browser + Android Ready (NativeWind v4 + Orval)
      </Text>
    </View>
  );
}
EOF

        LANG_STANDARDS='- **Cross-Platform (Browser + Android):** Use React Native primitives (`View`, `Text`, `Pressable`, `FlatList`, `SafeAreaView`) styled with NativeWind (`className`). NEVER use raw HTML tags (`div`, `span`, `button`) or direct `window.localStorage` without a cross-platform adapter.
- **API Client Generation (Orval):** NEVER write manual `fetch` or `axios` calls for backend endpoints. Update `orval.config.ts` to point to the target file in `../_shared-contracts/openapi/` and run `npm run generate:api` to generate TanStack Query hooks and TypeScript types.
- **Strict TypeScript:** Avoid `any`; use Zod schemas for form validation.'
        ;;
esac

# Write .clinerules combining Architecture + Language + Infra + Open WebUI -> Cline workflow
cat <<EOF > "$SERVICE_PATH/.clinerules"
# Cline Rules - $NAME ($STACK | $ARCHITECTURE)

$ARCH_RULES

## Shared SDD Infrastructure (Host / Podman Ports)
- **Do NOT create local Docker/Podman compose files** for Postgres, NATS, Keycloak, or Observability; connect directly to the running \`sdd-infra\` stack:
  - **PostgreSQL 17 (\`pgvector\`):** \`127.0.0.1:5432\`
  - **NATS JetStream:** \`nats://127.0.0.1:4222\` (Monitor: \`http://127.0.0.1:8222\`)
  - **Keycloak OIDC (Realm \`sdd\`):** \`http://localhost:8090/realms/sdd\`
  - **OpenTelemetry Collector:** gRPC \`http://127.0.0.1:4317\` / HTTP \`http://127.0.0.1:4318\` (traces in Jaeger \`:16686\`, logs in Loki \`:3100\`)
  - **LiteLLM OpenAI Proxy:** \`http://localhost:4000/v1\`

## Coding & Verification Standards
$LangStandards
- **Microservices Contracts:** When implementing external endpoints, events, or API clients, read ONLY the specific target file in \`../_shared-contracts/openapi/\` or \`../_shared-contracts/asyncapi/\`.
- **Telemetry & Correlation:** Propagate \`X-Correlation-Id\` across HTTP headers and NATS message headers (\`correlation-id\`) and export OTel traces to \`127.0.0.1:4317\` (or \`:4318\`).

## Workflow (Open WebUI Spec -> Cline Execution)
- Specifications (\`proposal.md\` and \`tasks.md\`) are authored externally in Open WebUI. Treat \`openspec/changes/<active-feature>/\` as the authoritative source of truth.
- Do NOT rewrite or expand specs unless a compiler/contract blocker is found.
- Read ONLY \`.clinerules\`, \`openspec/changes/<active-feature>/\`, and the referenced file in \`../_shared-contracts/\`.
- Run \`$TEST_CMD\` after implementation and fix all errors before finishing.
- Keep responses concise.
EOF

# Provisionar banco de dados isolado e .env.example do serviço
DB_SLUG="$(echo "$NAME" | tr -cs '[:alnum:]_' '_' | tr '[:upper:]' '[:lower:]' | sed 's/^_//;s/_$//')"
if [[ "$STACK" != "expo-frontend" ]]; then
    cat <<EOF > "$SERVICE_PATH/.env.example"
OTEL_SERVICE_NAME=$NAME
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_DB=$DB_SLUG
POSTGRES_USER=sdd_user
POSTGRES_PASSWORD=change-me
NATS_URL=nats://127.0.0.1:4222
KEYCLOAK_ISSUER_URL=http://localhost:8090/realms/sdd
OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4317
EOF

    if command -v podman >/dev/null 2>&1 && [[ "$(podman ps --filter "name=^sdd-postgres$" --format "{{.Names}}" 2>/dev/null)" == "sdd-postgres" ]]; then
        "$CONTRACTS_PATH/create-db.sh" "$DB_SLUG"
    else
        echo "Warning: Container 'sdd-postgres' parado. Execute '$CONTRACTS_PATH/create-db.sh $DB_SLUG' quando subir a infra." >&2
    fi
fi

# Initialize Git and OpenSpec inside the newly created project directory
(
    cd "$SERVICE_PATH"

    if command -v git >/dev/null 2>&1; then
        echo -e "\033[33mInitializing Git repository...\033[0m"
        git init -q
    else
        echo "Warning: Git not found in PATH. Skipping 'git init'." >&2
    fi

    if command -v openspec >/dev/null 2>&1; then
        echo -e "\033[33mInitializing OpenSpec for Cline...\033[0m"
        openspec init --tools cline
    else
        echo "Warning: OpenSpec CLI not found in PATH. Creating fallback folders." >&2
        mkdir -p "$SERVICE_PATH/openspec/specs" "$SERVICE_PATH/openspec/changes"
    fi

    mkdir -p "$SERVICE_PATH/openspec"
    cat <<EOF > "$SERVICE_PATH/openspec/project.md"
# $NAME ($STACK)
- Architecture: $ARCHITECTURE
- Test Command: $TEST_CMD
- Shared Contracts Path: ../_shared-contracts/
- Workspace Mount (Open Terminal): /workspace/$Name
- Infrastructure Endpoints: Postgres (\`127.0.0.1:5432\` / DB: \`$DB_SLUG\`), NATS (\`127.0.0.1:4222\`), Keycloak (\`http://localhost:8090/realms/sdd\`), OTel (\`127.0.0.1:4317\`)
- Spec Authoring: Open WebUI + Open Terminal
- Implementation Agent: VS Code + Cline
EOF

    if command -v git >/dev/null 2>&1; then
        git add .
        git commit -q -m "chore: initial $STACK ($ARCHITECTURE) project scaffold"
    fi
)

echo -e "\n\033[32mProject '$NAME' ($STACK / $ARCHITECTURE) is ready at $SERVICE_PATH!\033[0m"

if [[ "$OPEN_VSCODE" == "true" ]] && command -v code >/dev/null 2>&1; then
    code "$SERVICE_PATH"
fi
