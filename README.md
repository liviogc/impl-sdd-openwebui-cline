# Implementation SDD — Open WebUI (Spec Creation) + VS Code + Cline (Planning & Development)

Local, privacy-first **Specification-Driven Development (SDD)** workflow:

```
 ┌─────────────────────────────┐      ┌──────────────────────────────────────────┐
 │  Open WebUI                │      │  VS Code + Cline                        │
 │  (Qwen3 35B-A3B local)     │─────▶│  (Ollama provider)                       │
 │  ROLE: spec creation        │ docs │  ROLE: planning & development             │
 │  requirements → specs       │ files│  specs → plan → tasks → code → tests      │
 └──────────────┬──────────────┘      └───────────────┬──────────────────────────┘
                │                                     │
                └─────────────┬─────────────────────────┘
                              ▼
                   Ollama server (single model store)
                   qwen4:35b-a3b  ·  RTX 3090 24 GB  ·  60 GB RAM
```

**Hardware baseline**

| Component | Spec | Impact on this workflow |
|---|---|---|
| GPU | NVIDIA RTX 3090 — 24 GB VRAM | Fits the MoE model fully in VRAM at Q4/Q5 quantization → fast generation for both chat and code |
| System RAM | 60 GB | Extra headroom for KV cache, long contexts, speculative decoding, and multiple concurrent requests (Open WebUI + Cline) |
| Model | `qwen4:35b-a3b` (new MoE, ~35B total / ~3B active params) | Active-parameter count gives LLM-class latency at a fraction of the compute of a dense 35B; ideal for interactive use in both UI and VS Code |

---

## Table of contents

1. [Architecture overview](#1-architecture-overview)
2. [Prerequisites](#2-prerequisites)
3. [Model installation & sizing](#3-model-installation--sizing)
4. [Open WebUI setup (spec-creation station)](#4-open-webui-setup-spec-creation-station)
5. [VS Code + Cline setup (planning & development station)](#5-vs-code--cline-setup-planning--development-station)
6. [The SDD workflow (step by step)](#6-the-sdd-workflow-step-by-step)
7. [Prompt packs](#7-prompt-packs)
8. [Spec document templates](#8-spec-document-templates)
9. [Ollama tuning for 24 GB VRAM / 60 GB RAM](#9-ollama-tuning-for-24-gb-vram--60-gb-ram)
10. [Concurrency: sharing one model between Open WebUI and Cline](#10-concurrency-sharing-one-model-between-open-webui-and-cline)
11. [Troubleshooting](#11-troubleshooting)
12. [Security & hygiene checklist](#12-security--hygiene-checklist)
13. [Quick reference (cheat sheet)](#13-quick-reference-cheat-sheet)

---

## 1. Architecture overview

SDD splits the work into two phases with two different interfaces optimized for each:

| Phase | Tool | Why this tool |
|---|---|---|
| **Specification** (what & why) | Open WebUI | Great chat UX, prompt library, document upload, system prompts per model, easy long-form writing; keeps non-developers able to contribute specs |
| **Planning & Development** (how) | VS Code + Cline | Cline can read/write files, run terminal commands, execute tests, and iterate against the repo — specs live in-repo as markdown so they are versioned and reviewable |

Both phases call the **same local model** (`qwen4:35b-a3b`) through **one Ollama instance** (`http://localhost:11434`). This keeps a single model store, a single warm KV cache, and consistent behavior.

**Golden rule of the workflow:** *The spec is the contract. Cline never writes code that the spec does not authorize, and never edits code without a matching spec section.*

---

## 2. Prerequisites

- Linux (WSL2 is fine), Python 3.10+, Node.js 18+ (only if building Open WebUI from source), git.
- NVIDIA driver ≥ 550 and CUDA-capable setup verified with `nvidia-smi`.
- Disk: ~25–40 GB free for model weights (depending on quantization) + space for the Open WebUI image/volumes.

Install Ollama:

```bash
curl -fsSL https://ollama.com/install.sh | sh
```

Verify GPU visibility:

```bash
nvidia-smi          # should show the RTX 3090
ollama ps           # after first load, should show ~100% GPU split
```

> **Note on the model name:** the documentation uses `qwen4:35b-a3b` as given. In Ollama the name after the colon is a *tag* of a repository; if the official library name differs (e.g. a `qwen3` family tag), just substitute the correct tag everywhere below — everything else in this document is unchanged. If you self-serve a custom Modelfile, name it exactly `qwen4:35b-a3b` so Open WebUI, Cline, and the scripts agree.

---

## 3. Model installation & sizing

```bash
# Pull the model (skip if already available via your registry)
ollama pull qwen4:35b-a3b

# Verify it loads on the GPU
ollama run qwen4:35b-a3b "Reply with OK"
ollama ps   # expect: PROCESSOR=100% GPU
```

### Quantization guidance for a 24 GB RTX 3090

The model is a **Mixture-of-Experts (MoE)** with ~35B total but only ~3B *active* parameters per token. That means:

- **VRAM requirement ≈ full weight size + KV cache.** At Q4_K_M a ~35B total-parameter MoE is roughly 20–22 GB → fits in 24 GB with a moderate context. If it doesn't fit, Ollama offloads layers to the 60 GB system RAM — the MoE design keeps this cheap because only active experts run per token.
- Recommended order of preference:
  1. **Q4_K_M** — best quality/size balance; fits mostly in VRAM.
  2. **Q5_K_M** — if the variant fits within ~24 GB after trimming `num_ctx`; better reasoning for specs.
  3. **Q8_0** — possible only if you keep context small (`num_ctx` ≤ 8k); highest quality, useful for the *spec* phase where accuracy matters most.

Create a pinned custom tag so both tools always use identical parameters:

```bash
cat > Modelfile-qwen4 <<'EOF'
FROM qwen4:35b-a3b
PARAMETER num_ctx 16384
PARAMETER temperature 0.3
PARAMETER num_gpu 999
EOF

ollama create qwen4:35b-a3b -f Modelfile-qwen4
```

---

## 4. Open WebUI setup (spec-creation station)

### 4.1 Install

```bash
# Recommended: Docker (CPU/GPU passthrough handled by Ollama on host)
docker run -d -p 3000:8080 \
  --add-host=host.docker.internal:host-gateway \
  -v open-webui:/app/backend/data \
  --name open-webui --restart always \
  ghcr.io/open-webui/open-webui:main
```

Open `http://localhost:3000`, create the admin account.

### 4.2 Connect to Ollama

- **Settings → Connections → Ollama API**: Base URL `http://host.docker.internal:11434` (Docker) or `http://localhost:11434` (native install).
- Confirm `qwen4:35b-a3b` appears in the model picker.

### 4.3 Workspace configuration for spec writing

Create a **dedicated model configuration** (Workspace → Models → `qwen4:35b-a3b` → Editor) with a system prompt tuned for *specification work*:

```
You are a senior software analyst producing implementation specifications.
Rules:
- Ask clarifying questions BEFORE writing a spec when requirements are ambiguous.
- Output specs in structured Markdown with the sections defined in the project's
  spec template (overview, users, user stories, functional requirements with IDs,
  non-functional requirements, data model, API contract, acceptance criteria,
  out-of-scope, risks).
- Every functional requirement gets a stable ID (FR-001, FR-002, ...).
- Never write implementation code in a spec; describe behavior and contracts only.
- Prefer tables and checklists; keep language precise and testable.
```

Set defaults for this workspace: `temperature 0.2–0.3`, context as large as the box allows (see §9).

### 4.4 Knowledge for specs (optional but powerful)

- Upload domain documents (existing API docs, compliance rules, glossaries) to Open WebUI **Knowledge Bases** and attach them to the `qwen4:35b-a3b` model configuration. Specs then cite real constraints instead of hallucinating them.

### 4.5 Prompts library

Save the prompts from §7 into **Workspace → Functions/Models → Prompts** so spec authors can invoke them from the chat `>` command menu with one keystroke.

---

## 5. VS Code + Cline setup (planning & development station)

### 5.1 Install

1. VS Code (≥ 1.85).
2. Extension: **Cline** (from the marketplace, publisher `saoudrizwan` or the current official vendor).

### 5.2 Point Cline at Ollama

Cline → gear icon (Settings) → API Provider: **Ollama**

| Setting | Value |
|---|---|
| Base URL | `http://localhost:11434` |
| Model | `qwen4:35b-a3b` |
| Context window / Ollama context | `16384` (raise to `32768` only if `ollama ps` still shows 100% GPU) |
| Ollama keep alive | `10m` |
| Enable Ollama keep-alive toggle | on |

> Cline talks to Ollama's OpenAI-compatible endpoint at `http://localhost:11434/v1`; no API key is required locally (put a dummy value if the field forces one).

### 5.3 Cline rules file (project-level guardrails)

Create `.clinerules` at the repo root:

```markdown
# SDD rules for Cline

1. The specification is the single source of truth. It lives in `specs/`.
2. Before writing code for any feature: read the relevant spec file and list the
   FR IDs it satisfies. Do not implement anything not covered by a spec.
3. Workflow per feature: spec → plan (create `specs/<feature>/plan.md`) →
   task checklist → implement in small, testable steps → run tests → update spec
   status header (`Status: implemented`).
4. Always write/update tests alongside code. Never mark a task complete with
   failing tests.
5. Keep diffs small; explain each change in terms of FR IDs.
6. If implementation reveals a spec gap, STOP and ask; do not invent requirements.
7. Commit style: `feat(<feature>): FR-012 add endpoint` referencing spec IDs.
```

### 5.4 Recommended VS Code extensions to pair with Cline

- **Markdown All in One** (spec editing ergonomics)
- **GitLens** (trace who/when a spec or code change happened)
- Any linter/formatter for your stack — Cline will invoke them from the terminal.

---

## 6. The SDD workflow (step by step)

### Phase 0 — Repo scaffolding (once per project)

```
project/
├── specs/
│   ├── _templates/
│   │   ├── feature-spec.md
│   │   └── plan.md
│   ├── 001-user-auth/
│   │   ├── spec.md          # written in Open WebUI, pasted/committed here
│   │   ├── plan.md          # written by Cline
│   │   └── tasks.md         # Cline task checklist
│   └── 002-invoicing/
│       └── spec.md
├── src/
└── tests/
```

```bash
mkdir -p specs/_templates && git init && code .
```

### Phase 1 — Specification (Open WebUI)

1. Open a new chat with `qwen4:35b-a3b`, system prompt from §4.3 active.
2. Use the **spec-authoring prompt** (§7.1). Answer Cline/analyst clarifying questions in follow-up turns.
3. Iterate until acceptance criteria are unambiguous.
4. Export the Markdown (copy from chat, or use Open WebUI docs export) into `specs/00X-*/spec.md`.
5. Review, add FR IDs, commit: `docs(spec): 002 invoicing initial spec`.

> Tip: keep one Open WebUI chat **per feature** so conversation context accumulates into a coherent spec instead of fragmenting.

### Phase 2 — Planning (Cline)

1. Open the repo in VS Code with Cline visible.
2. First message pattern:

   ```
   Read specs/002-invoicing/spec.md. Produce specs/002-invoicing/plan.md with:
   - architecture outline and affected modules
   - ordered task list (each task references FR IDs and has a verification step)
   - test strategy (unit/integration per FR)
   - risks and open questions that must be resolved in the spec, if any
   Do NOT write code yet.
   ```
3. Review `plan.md` yourself (or ask the model to critique it in a second pass). Resolve ambiguities by editing the spec in Open WebUI and re-running planning.

### Phase 3 — Development (Cline)

1. Work the plan **task by task**. Prompt pattern per task:

   ```
   Implement task 4 from specs/002-invoicing/plan.md (FR-007, FR-008).
   Write the tests first, run them (they must fail), then implement until they pass.
   ```
2. Approve each file edit / terminal command Cline proposes; never bulk-approve early in a project — you are building trust in the model's behavior on *your* codebase.
3. After each green task: commit referencing FR IDs.

### Phase 4 — Verification & traceability

- Every FR ID must map to ≥1 test. Ask Cline periodically:

  ```
  Produce a traceability matrix table: FR ID → implementing file(s) → test file(s) → status.
  Save it to specs/002-invoicing/traceability.md. Flag any FR without tests.
  ```
- Update the spec header (`Status: implemented · tests: passing · date`) and tag the release.

### Phase 5 — Maintenance loop

Changes start again at Phase 1: amend the spec in Open WebUI → new/updated `plan.md` via Cline → implementation. The spec never silently diverges from the code.

---

## 7. Prompt packs

Save these in Open WebUI (spec phase) and as Cline custom instructions (dev phase).

### 7.1 Spec authoring (Open WebUI)

```
Act as a meticulous business analyst. I will describe a feature. Your job:

1. First, list up to 7 clarifying questions grouped by theme (scope, data,
   integration, edge cases, security). Wait for my answers.
2. Then produce a specification in Markdown with exactly these sections:
   Overview · Goals · Non-Goals · Users & Personas · User Stories ·
   Functional Requirements (table: ID, description, priority, acceptance criteria) ·
   Non-Functional Requirements · Data Model · API/Interface Contract ·
   Error handling · Out of Scope · Open Questions · Risks.
3. Use stable requirement IDs FR-### and make every acceptance criterion binary
   (pass/fail testable).
```

### 7.2 Spec challenge (Open WebUI) — adversarial review pass

```
Review the following specification as a hostile QA lead. List: ambiguous
requirements, missing edge cases, contradictions, unverifiable acceptance
criteria, and security gaps. For each issue propose concrete spec text.
```

### 7.3 Feature kickoff (Cline)

```
Read specs/NNN-*/spec.md fully. Output: (a) understanding summary with FR ID
mapping, (b) plan.md proposal, (c) questions blocking implementation. No code yet.
```

### 7.4 Task execution (Cline)

```
Implement task N from plan.md (FR-###). Steps: write failing test → implement →
run full test suite → fix until green → summarize changed files and FR IDs covered.
```

### 7.5 Traceability audit (Cline)

```
Build specs/NNN-*/traceability.md mapping every FR ID to code and tests.
Flag unimplemented or untested FRs. Do not modify source code.
```

---

## 8. Spec document templates

`specs/_templates/feature-spec.md`:

```markdown
---
id: NNN
title: <Feature name>
status: draft | approved | implemented
owner: <who>
model: qwen4:35b-a3b
created: YYYY-MM-DD
---

# <Feature>

## Overview
## Goals / Non-Goals
## Users & Personas
## User Stories
## Functional Requirements
| ID | Description | Priority | Acceptance criteria |
|----|-------------|----------|----------------------|
| FR-001 | | Must/Should/Could | |
## Non-Functional Requirements
## Data Model
## API / Interface Contract
## Error Handling
## Out of Scope
## Open Questions
## Risks
```

`specs/_templates/plan.md`:

```markdown
# Plan — <Feature> (spec NNN)

## Architecture impact
## Ordered tasks
| # | Task | FR IDs | Verification |
## Test strategy
## Open questions (blocking)
## Done criteria
```

---

## 9. Ollama tuning for 24 GB VRAM / 60 GB RAM

Environment for the Ollama service (e.g. `/etc/systemd/system/ollama.service.d/override.conf`):

```ini
[Service]
Environment="OLLAMA_KEEP_ALIVE=10m"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_NUM_PARALLEL=2"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
```

Then `sudo systemctl daemon-reload && sudo systemctl restart ollama`.

| Knob | Value | Why |
|---|---|---|
| `OLLAMA_NUM_PARALLEL=2` | 2 concurrent requests | Lets Open WebUI (spec chat) and Cline run simultaneously; MoE models tolerate this well. Raise to 4 only if VRAM allows — watch `nvidia-smi`. |
| `OLLAMA_KV_CACHE_TYPE=q8_0` | Quantized KV cache | Halves cache memory → bigger effective context inside 24 GB with negligible quality loss. |
| `OLLAMA_FLASH_ATTENTION=1` | Flash attention | Lower memory & faster long-context inference. |
| `OLLAMA_KEEP_ALIVE=10m` | Keep model resident | Avoids cold-load latency when switching between Open WebUI and Cline. |

Context budget rule of thumb: **VRAM_left ≈ (weights + KV cache)**. If `ollama ps` shows anything other than 100% GPU, reduce `num_ctx` or drop to a smaller quant before blaming the model.

Benchmark sanity check:

```bash
# generation speed should be in the tens of tokens/s for an MoE with ~3B active params
ollama run qwen4:35b-a3b --verbose "Write a 300-word spec outline for a invoicing API."
```

If throughput is far below expectations, check: driver/CUDA OK (`nvidia-smi` during generation shows the 3090 busy), quantization size vs VRAM, and that you didn't set `num_gpu 0`.

---

## 10. Concurrency: sharing one model between Open WebUI and Cline

- Single Ollama instance, single loaded model → shared warm KV cache and no double VRAM use.
- With `OLLAMA_NUM_PARALLEL=2`, a long spec-generation in Open WebUI won't deadlock Cline; expect mutual slowdown under simultaneous heavy load — that's normal and acceptable for a solo workflow.
- Practical etiquette: don't run Cline's *bulk file generation* while Open WebUI is mid-spec; serialize the heavy phases, parallelize only light requests.

---

## 11. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `ollama ps` shows CPU/GPU split, slow gen | Model + context > 24 GB VRAM | Lower `num_ctx` (16384→8192), use q4 instead of q5/q8, keep `OLLAMA_KV_CACHE_TYPE=q8_0` |
| Cline: "connection refused" | Ollama down or wrong base URL | `curl http://localhost:11434/api/tags`; check Cline Base URL |
| Open WebUI in Docker can't see Ollama | `localhost` inside container ≠ host | Use `--add-host=host.docker.internal:host-gateway` and base URL `http://host.docker.internal:11434` |
| Cline truncates specs / forgets earlier tasks | Context window too small for the spec | Raise Ollama context to 32768 and verify 100% GPU; or split spec into per-feature files and have Cline read only the relevant one |
| Model answers in wrong language or ignores system prompt | Temperature too high / prompt overridden | temperature ≤ 0.3 for specs; keep the `.clinerules` and system prompt short and imperative |
| VRAM leaks after long sessions | Multiple contexts cached | `OLLAMA_KEEP_ALIVE=10m`; restart Ollama if `nvidia-smi` shows stale memory |
| First token after idle is slow | Model was evicted | Increase keep-alive or send a 1-token warm-up request |

---

## 12. Security & hygiene checklist

- [ ] Ollama bound to localhost only (default) — never expose `11434` publicly without auth/reverse proxy.
- [ ] Open WebUI behind auth; strong admin password; disable open signups.
- [ ] Specs contain no real secrets, customer PII, or production credentials — redact before feeding to any model, even local (they end up in chat logs under `open-webui` volume).
- [ ] `.clinerules` enforces "no code without spec" — keeps the audit trail honest.
- [ ] Git history is your source of truth: every code commit references FR IDs.
- [ ] Periodic traceability audit (§7.5) to catch spec drift.
- [ ] Back up the Open WebUI data volume and `specs/` together (they belong to the same lifecycle).

---

## 13. Quick reference (cheat sheet)

```bash
# --- one-time ---
curl -fsSL https://ollama.com/install.sh | sh
ollama pull qwen4:35b-a3b
ollama create qwen4:35b-a3b -f Modelfile-qwen4        # pinned params
docker run -d -p 3000:8080 --add-host=host.docker.internal:host-gateway \
  -v open-webui:/app/backend/data --name open-webui --restart always \
  ghcr.io/open-webui/open-webui:main

# --- daily ---
nvidia-smi -l 5                       # watch the 3090
ollama ps                              # must show 100% GPU
# Open WebUI  → write/amend spec (system prompt §4.3, prompts §7)
# Cline       → plan from spec (§7.3), execute tasks (§7.4), audit (§7.5)

# --- phase gates ---
# 1. spec.md approved            (Open WebUI → repo)
# 2. plan.md reviewed            (Cline, no code)
# 3. tasks green + traceability  (Cline + tests)
# 4. spec status = implemented   (commit + tag)
```

**Model:** `qwen4:35b-a3b` everywhere. **Specs:** Open WebUI. **Code:** Cline. **Traceability:** FR IDs in every commit.
