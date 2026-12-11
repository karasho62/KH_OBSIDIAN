# Private Multi-PC Local AI & LLMOps Lab (`Qwen4-35B-A3B` + Basalt v0.7.3 + Modular Docker Stack)

A production-hardened, zero-trust private AI workstation & multi-device LLMOps platform built on **Windows 11 Pro**, **RTX 5060 Ti 16GB (PCIe 5.0 x8)**, **AMD Ryzen 5 9600X (AVX-512)**, and **32GB DDR5-5600**.

Designed to serve **multiple computers across LAN & remote WAN over Tailscale (`100.x.y.z`)** simultaneously for:
1. **Agentic Coding & Tool Calling** — Cursor, Claude Code, OpenCode, Cherry Studio (`131,072`-token context + Vision + parallel function calling + session-affinity KV routing).
2. **Bilingual Academic Research (English + Chinese)** — ArXiv, OpenAlex, PubMed, Crossref, Semantic Scholar, Google Scholar, and CNKI/Bing literature search (`SearXNG` JSON API) + **0-VRAM CPU multilingual PDF RAG** (`Open WebUI`) + **Zotero 7 / 8 & Jasminum (茉莉花)** integration.
3. **AI Engineer / LLMOps Portfolio Development** — Per-device virtual API keys & spend tracking (`LiteLLM`), local vector database (`PostgreSQL 16 + pgvector`), OpenTelemetry LLM tracing (`Arize Phoenix` on-demand + 0-RAM `Langfuse Cloud`), and agentic workflows (`n8n`).

---

## 1. System Architecture

```mermaid
flowchart LR
    subgraph Clients["Multi-PC Clients (LAN & Tailscale Mesh 100.64.0.0/10)"]
        IDE["Cursor / Claude Code / Cherry Studio"]
        ZOT["Zotero 7/8 + Jasminum (Vision + AI Reader)"]
        WEB["Browser Workspace (:3000)"]
    end

    subgraph Host["Windows 11 Host (RTX 5060 Ti 16GB + Ryzen 5 9600X AVX-512 + 32GB DDR5)"]
        FW["Zero-Trust Firewall\nAllow ONLY 127.0.0.1, 100.64.0.0/10, 172.16.0.0/12\n+ UDP 41641 WireGuard P2P"]

        subgraph NativeGPU["Native Windows GPU Engine (100% VRAM Dedicated)"]
            BASALT["Basalt v0.7.3 (:8080/v1)\nQwen4-35B-A3B (STQ-3.0bpw-16GB / NVFP4)\n4x 128K NVFP4-KV Slots | Vision Dynamic | PLE Direct NVMe"]
        end

        subgraph WSL2["Modular Docker Stack on D:\\ai-lab (6GB Cap, 0 GPU VRAM)"]
            LITE["LiteLLM Gateway (:4000/v1)\nqwen4-35b-a3b (Reasoning) + qwen4-fast (No-Think)\nVirtual API Keys + Header Affinity"]
            OWUI["Open WebUI (:3000)\n0-VRAM CPU Multilingual RAG\n(paraphrase-multilingual-MiniLM-L12-v2)"]
            SXNG["SearXNG (127.0.0.1:8888)\nJSON + HTML Meta-Search\nArXiv / OpenAlex / PubMed / Crossref / Bing"]
            PG["PostgreSQL 16 + pgvector\n(127.0.0.1:5432 -> litellm & rag_dev)"]
            PHX["Arize Phoenix (:6006 / OTLP :4317)\nOn-Demand LLM Tracing & Evals"]
            N8N["n8n (:5678)\nAgentic Workflows (Asia/Hong_Kong)"]
        end
    end

    IDE --> FW --> LITE
    ZOT --> FW --> LITE
    WEB --> FW --> OWUI
    OWUI --> LITE
    OWUI --> SXNG
    LITE --> PG
    LITE -->|"host.docker.internal:8080/v1"| BASALT
    LITE -.->|"Optional OTel"| PHX
    N8N -.-> LITE
```

---

## 2. Hardware Baseline & Measured `Qwen4-35B-A3B` Benchmarks

| Component | Specification & Tuning |
| :--- | :--- |
| **GPU** | NVIDIA GeForce RTX 5060 Ti **16 GB** (`sm_120` Blackwell, CUDA 13.3, PCIe 5.0 x8 measured **`28.7 GB/s`** Host-to-Device) |
| **CPU** | AMD Ryzen 5 9600X (6C/12T, **AVX-512 enabled**, `pool=5` CPU expert workers + 1 host thread) |
| **Memory** | **32 GB DDR5-5600** (`2x16 GB` dual-channel) + **`24–32 GB` NVMe Pagefile** (`55.12 GiB` Windows Commit Limit) |
| **Storage** | 1 TB PCIe NVMe SSD (`--ple-io direct` 4 KiB unbuffered reads for 20B n-gram PLE lookup table; Defender excluded) |

### Quantization Mode Comparison (`Basalt v0.7.3`, `131,072` Max Context, `NVFP4` KV Cache)

| Metric | `STQ-3.000bpw-16GB` (**Daily Multi-PC + Docker Default**) | `NVFP4` (**`api-only` Max-Precision Solo Mode**) |
| :--- | :--- | :--- |
| **VRAM Expert Slots** | **`8,653 – 9,061` / 10,240 (`84% – 88%` in GPU VRAM)** | `5,773` / 10,240 (`56%` in GPU VRAM) |
| **Measured VRAM Hit Rate** | **`95.1% – 96.0%`** | `79.3% – 91.7%` |
| **Decode Throughput** | **`180 – 190 tok/s`** | `103 – 151 tok/s` |
| **Pinned Host RAM Experts** | **`1.7 GiB`** (`resident-budget-gib: 3`, **`0.0 GiB` SSD spill**) | `11.0 – 13.4 GiB` (trips 32GB RAM floor if Docker runs) |
| **Concurrent 128K Slots** | **`4` concurrent slots** (`max-running: 4`, elastic NVFP4 KV `+0.18 GiB`) | `2` concurrent slots (`max-running: 2`) |
| **Free Physical RAM** | **`~13.7 GiB` free** before Docker (`~10–11 GiB` free with Docker `daily`) | `~4.6 GiB` free (requires `.\stack.ps1 api-only` / `wsl --shutdown`) |

---

## 3. Key Systems & LLMOps Engineering Highlights

### 1. Solving the Windows WDDM CUDA Commit-Charge Trap (`33 GiB` -> `55.12 GiB`)
On Windows WDDM, the NVIDIA CUDA driver charges **all GPU VRAM allocations (`~12.4 GiB`) + virtual KV reservations + page-locked host VMM buffers** against the **Windows Commit Limit (`Physical RAM + Pagefile`)** — even when 15+ GiB of physical RAM is completely unused.
- With a small 2 GB default pagefile (`33.12 GiB` Commit Limit), running Basalt (`~18.6 GiB` commit) alongside Docker/WSL2 triggers Windows `Resource-Exhaustion-Detector` Event `2004` (`CUDA_ERROR_OUT_OF_MEMORY`).
- [`setup-admin-prereqs.ps1`](setup-admin-prereqs.ps1) and [`fix-commit-limit-now.ps1`](fix-commit-limit-now.ps1) configure a boot-guaranteed `24–32 GiB` NVMe pagefile (and invoke `ntdll!NtCreatePagingFile` via P/Invoke for zero-reboot live expansion), raising the Commit Limit to **`55.12+ GiB`**.

### 2. Preventing CUDA Host Page-Lock Starvation (`resident-budget-gib: 3` + Docker-First Ordering)
When started cold on an idle 32 GB machine (`~22.9 GiB` RAM free), an uncapped MoE engine greedily page-locks up to `11.7 GiB` of lendable host RAM (`17.45 GiB` non-pageable Working Set), leaving `<6.5 GiB` for Windows + Hyper-V WSL2 (`memory=6GB`).
- Setting `"resident-budget-gib": 3` in [`basalt/config.stq16g.json`](basalt/config.stq16g.json) keeps **100% of non-VRAM experts pinned in RAM (`1.7 GiB`, `0.0 GiB` SSD spill)** while cutting Basalt's Working Set from `17.45 GiB` to **`9.66 GiB`** (`~13.75 GiB` free RAM).
- [`stack/start-daily-all.ps1`](stack/start-daily-all.ps1) always boots the lightweight Docker stack (`~2.2 GiB` RAM) **first** and Basalt **second**, with bounded `WaitForExit` timeouts and automatic `WSLService` UAC self-healing ([`stack/reset-wsl-service.ps1`](stack/reset-wsl-service.ps1)).

### 3. Dual-Alias LiteLLM Routing (`qwen4-35b-a3b` vs `qwen4-fast`)
Reasoning models waste 5–10 seconds generating `<think>` tokens on background tasks such as Open WebUI auto-titling or generating SearXNG search queries.
- [`stack/litellm_config.yaml`](stack/litellm_config.yaml) exposes **two** aliases backed by the same single GPU engine:
  - **`qwen4-35b-a3b`** *(and `local-qwen4`)*: full deep reasoning + Vision (`supports_vision: true`) + Function Calling (`supports_function_calling: true`) + `forward_client_headers_to_llm_api: true` for IDE KV-cache session affinity.
  - **`qwen4-fast`**: forces `reasoning_effort: "none"` (`enable_thinking: false`), pre-wired to Open WebUI's `TASK_MODEL` / `TASK_MODEL_EXTERNAL` so web-search query generation executes with **`0` reasoning tokens**.

### 4. Zero `C:`-Drive Leakage & Zero-VRAM Bilingual RAG
- Docker WSL2 storage (`--wsl-default-data-root="D:\ai-lab\docker-data"`), WSL2 swap (`D:\ai-lab\wsl\swap.vhdx`), Basalt 16 GiB NVMe parked conversation cache (`D:\ai-lab\basalt\cache\*`), and 100% of container persistence (`D:\ai-lab\stack\data\*` bind mounts; **`0` named/anonymous Docker volumes**) stay strictly on `D:\ai-lab`.
- Open WebUI runs **`sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2`** strictly on CPU (`CUDA_VISIBLE_DEVICES=""`, `HF_ENDPOINT=https://hf-mirror.com`), delivering cross-lingual **Chinese (CNKI) + English (ArXiv)** PDF RAG while taking **0 MiB of GPU VRAM** away from Basalt.

### 5. Real-Time & Persisted Open WebUI Speed / TTFT / 128K Context Telemetry
- [`stack/open-webui-functions/ailab_telemetry_filter.py`](stack/open-webui-functions/ailab_telemetry_filter.py) (auto-installed into `webui.db` as an active Global Filter by [`stack/install-webui-telemetry.ps1`](stack/install-webui-telemetry.ps1) on `.\stack.ps1 daily`) injects `stream_options.include_usage=True`, captures true first-token latency (`TTFT`), Basalt hardware decode `tok/s` (`predicted_per_second`), KV prefix-cache hits (`cached_tokens`), reasoning vs output tokens, and `X / 131,072 (%)` context usage.
- Emits a native Open WebUI `status` badge (`⚡ 188.3 tok/s | 首字 0.27s | Token: 入 37 (缓 33) + 出 46 (思 33) | 上下文: 83 / 131,072 (0.06%)`) persisted in `statusHistory` **without mutating assistant message text or invalidating KV prefix cache**, and records structured JSONL turns to `stack/data/open-webui/telemetry/chat_metrics.jsonl` (viewable via `.\stack.ps1 metrics`).

### 6. Zero-Trust Multi-PC Security
- **Inbound Firewall Whitelist**: [`setup-admin-prereqs.ps1`](setup-admin-prereqs.ps1) locks ports `8080, 4000, 3000, 5678, 6006` (and Docker/Python binaries) exclusively to `127.0.0.1`, `100.64.0.0/10` (Tailscale WireGuard mesh), and `172.16.0.0/12` (Docker internal bridge), while allowing inbound UDP `41641` for direct P2P WireGuard throughput (avoiding DERP relay bottlenecks).
- **Loopback-Only Internal Infrastructure**: PostgreSQL/`pgvector` (`127.0.0.1:5432`), SearXNG (`127.0.0.1:8888`), and Phoenix OTLP gRPC (`127.0.0.1:4317`) are never exposed to network interfaces.
- **Per-Device Virtual API Keys**: `.\stack.ps1 new-key <DeviceOrFriend>` mints revocable, budget-tracked keys via LiteLLM (`/key/generate`) without exposing the master or engine keys.

---

## 4. Repository Structure

```text
D:\ai-lab\
|-- README.md                       # Architecture, benchmarks, & engineering guide
|-- .gitignore                      # Excludes secrets, weights, installers, & runtime data
|-- wslconfig.example               # Template for %USERPROFILE%\.wslconfig (6GB cap)
|-- RUN-ONCE-ADMIN-SETUP.cmd        # 1-click UAC host setup (TDR=60, Pagefile, Firewall, WSL2, Docker)
|-- setup-admin-prereqs.ps1         # Idempotent elevated Windows 11 host hardening
|-- install-docker-d.ps1            # Installs Docker Desktop onto D:\ai-lab\docker-data (no auto-start)
|-- FIX-COMMIT-LIMIT-NOW.cmd        # 1-click UAC live Windows Commit Limit expander
|-- fix-commit-limit-now.ps1        # P/Invoke ntdll!NtCreatePagingFile live pagefile expander
|-- INSTALL-5G-NIC-DRIVER.cmd       # 1-click Realtek RTL8126 5GbE WHQL + Wake-on-LAN installer
|-- START-DAILY-AI-SERVER.cmd       # 1-click daily launcher (Docker daily + 4-slot Basalt STQ-16GB)
|-- STOP-ALL-AI-SERVER.cmd          # 1-click full shutdown & 100% RAM/VRAM gaming reclaim
|-- basalt\
|   |-- config.stq16g.json          # Multi-PC 4-slot STQ-16GB config (resident-budget-gib: 3)
|   |-- config.nvfp4.json           # Solo api-only max-precision NVFP4 config
|   |-- start-stq16g.ps1            # Native Basalt STQ-16GB launcher (--api-key-file + Tailscale UI)
|   |-- start-nvfp4.ps1             # Native Basalt NVFP4 launcher
|   `-- stop-basalt.ps1             # Clean Basalt process & VRAM teardown
`-- stack\
    |-- README.md                   # Client setup guide (Cursor, Cherry Studio, Zotero 7/8 + Jasminum, MinerU)
    |-- .env.example                # Secret template (copy to stack/.env)
    |-- docker-compose.yml          # 4 modular profiles: core, research, phoenix, n8n
    |-- litellm_config.yaml         # Dual-alias routing, Vision/Tool passthrough, OTel/Langfuse hooks
    |-- init-db.sql                 # Idempotent psql init for `litellm` & `rag_dev` (`pgvector`)
    |-- stack.ps1                   # Stack CLI: daily | api-only | dev | full | stop | new-key | status
    |-- start-daily-all.ps1         # Ordered daily startup + WSL responsiveness self-healer
    |-- stop-all.ps1                # Bounded full teardown + freed VRAM/RAM telemetry
    |-- reset-wsl-service.ps1       # Standalone elevated WSLService + vmcompute recovery helper
    |-- install-webui-telemetry.ps1 # Idempotent Open WebUI Global Telemetry Filter installer
    |-- open-webui-functions\
    |   `-- ailab_telemetry_filter.py # Real-time tok/s, TTFT, token, & 128K context Global Filter
    `-- searxng\
        `-- settings.yml            # JSON-enabled academic & bilingual search config (12 engines)
```

---

## 5. Quickstart

### First-Time Host Provisioning
1. Copy [`wslconfig.example`](wslconfig.example) to `C:\Users\<YOUR_USER>\.wslconfig` and [`stack/.env.example`](stack/.env.example) to `D:\ai-lab\stack\.env` (populate random secrets).
2. Place official offline installers (`tailscale-setup-latest.exe`, `wsl-latest-x64.msi`, `DockerDesktopInstaller.exe`) in `D:\ai-lab\backups\` and double-click **`RUN-ONCE-ADMIN-SETUP.cmd`** (reboot once if WSL2 virtualization features were newly enabled, then run once more to finalize Docker on `D:\ai-lab\docker-data`).
3. Sign in to Tailscale on the host and your client laptops (`<YOUR_TAILSCALE_IP>`).

### Daily Operation
- **1-Click Start**: Double-click **`START-DAILY-AI-SERVER.cmd`** (starts `core + research` containers + 4-slot Basalt `STQ-16GB` and prints ready-to-copy client cards).
- **1-Click Stop (Gaming / Full RAM+VRAM Reclaim)**: Double-click **`STOP-ALL-AI-SERVER.cmd`**.
- **Granular CLI Modes (`D:\ai-lab\stack\stack.ps1`)**:
  ```powershell
  cd D:\ai-lab\stack
  .\stack.ps1 daily                # Open WebUI (:3000) + SearXNG + LiteLLM (:4000) + pgvector (:5432)
  .\stack.ps1 dev                  # LiteLLM + pgvector + Arize Phoenix (:6006) + n8n (:5678)
  .\stack.ps1 full                 # All 6 containers across all 4 profiles
  .\stack.ps1 api-only             # Down containers + wsl --shutdown (100% RAM for Basalt NVFP4)
  .\stack.ps1 new-key <DeviceName> # Mint a per-laptop / friend virtual API key
  .\stack.ps1 metrics              # View recorded Open WebUI tok/s, TTFT, token, & 128K context stats
  .\stack.ps1 status               # Hardware telemetry + Tailscale connection cards
  ```

See **[`stack/README.md`](stack/README.md)** for copy-paste client setups covering **Cursor**, **Claude Code**, **Cherry Studio**, **Zotero 7 / 8 + Jasminum (茉莉花) + PapersGPT**, and **MinerU** dual-column Chinese PDF extraction.
