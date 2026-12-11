# AI-Lab Phase 3 — Multi-PC Modular AI Stack (`D:\ai-lab\stack`)

A zero-C:-leakage, 32GB-RAM-aware modular Docker stack on `D:\ai-lab\stack\` designed to share **Native Windows Basalt v0.7.3 (`Qwen4-35B-A3B` 128K + Vision + Tool Calling on RTX 5060 Ti 16GB)** across multiple computers (LAN & remote WAN via Tailscale `100.x.y.z`).

---

## 1. Quick-Start & 32GB RAM Mode Matrix

> **1-Click Desktop Launchers (Double-Click from Explorer)**
> - **Start Daily Multi-PC AI Server**: `D:\ai-lab\START-DAILY-AI-SERVER.cmd` *(starts Basalt `STQ-16GB` minimized, waits for `/health`, launches Docker `daily` stack, and prints Tailscale URLs + Master Key)*
> - **Stop All & Reclaim 100% RAM/VRAM (Gaming Mode)**: `D:\ai-lab\STOP-ALL-AI-SERVER.cmd` *(stops Docker containers, `wsl --shutdown`, Docker Desktop, and Basalt, then prints freed VRAM & RAM)*

> **CRITICAL 32GB RAM Rule (`STQ-16GB` vs `NVFP4`)**
> - Whenever **Docker runs** (`daily`, `dev`, or `full`), start Basalt with **`D:\ai-lab\basalt\start-stq16g.ps1`** (`STQ-3.000bpw-16GB`: 84% experts in VRAM, only **1.8 GiB** RAM experts, **~180–190 tok/s**).
> - Reserve **`D:\ai-lab\basalt\start-nvfp4.ps1`** (~13.4 GiB RAM experts) for **`.\stack.ps1 api-only`** after `wsl --shutdown` frees 100% of WSL2 RAM.

```powershell
cd D:\ai-lab\stack

# 1. Start Native Windows Basalt (in Terminal 1):
powershell -ExecutionPolicy Bypass -File D:\ai-lab\basalt\start-stq16g.ps1

# 2. Launch Daily Multi-PC Research & Coding Stack (in Terminal 2):
.\stack.ps1 daily

# 3. View Tailscale IP, VRAM/RAM telemetry, & copy-paste client cards:
.\stack.ps1 status

# 4. Mint an isolated Virtual API Key for a laptop or lab friend:
.\stack.ps1 new-key macbook-pro
.\stack.ps1 new-key lab-partner-alice

# 5. View recorded Open WebUI speed (tok/s), TTFT, token breakdown, & 128K context telemetry:
.\stack.ps1 metrics
```

| Command | Active Profiles | Containers Started | Docker RAM Cap | Best Paired Basalt Script | Use Case |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `.\stack.ps1 daily` | `core` + `research` | `postgres`, `litellm`, `searxng`, `open-webui` | ~2.2–3.3 GB | `start-stq16g.ps1` | Daily coding + Open WebUI + CNKI/ArXiv search + Zotero |
| `.\stack.ps1 api-only` | *(none + `wsl --shutdown`)* | *(0 containers — 0 MB WSL2 RAM)* | **0 MB** | `start-nvfp4.ps1` or `start-stq16g.ps1` | Direct `:8080/v1` max-precision coding / heavy IDE sessions |
| `.\stack.ps1 dev` | `core` + `phoenix` + `n8n` | `postgres`, `litellm`, `phoenix`, `n8n` | ~2.1–3.1 GB | `start-stq16g.ps1` | HK AI Engineer / LLMOps portfolio (`pgvector`, OTel traces, agents) |
| `.\stack.ps1 full` | `core` + `research` + `phoenix` + `n8n` | All 6 containers | ~3.6–5.0 GB | `start-stq16g.ps1` | Full demo day (all services active within 6 GB `.wslconfig` cap) |
| `.\stack.ps1 stop` | *(downs all + `wsl --shutdown`)* | *(0 containers)* | **0 MB** | *(stop Basalt separately)* | Reclaim all Docker/WSL2 RAM immediately |

*Note: Before every `up`, `stack.ps1` automatically syncs `BASALT_API_KEY` from `D:\ai-lab\basalt\.basalt_api_key` into `D:\ai-lab\stack\.env` (UTF-8 without BOM) so keys never drift.*

---

## 2. Model Aliases Exposed on LiteLLM (`http://<TAILSCALE_IP>:4000/v1`)

| Model ID | Thinking Mode | Vision & Tools | Best For |
| :--- | :--- | :--- | :--- |
| **`qwen4-35b-a3b`** *(or `local-qwen4`)* | Deep Reasoning (`high`) | **Enabled** (`131,072` ctx) | Complex coding (Cursor / Claude Code), paper synthesis, math proofs, PDF/screenshot vision |
| **`qwen4-fast`** | **Instant (`reasoning_effort: "none"`)** | **Enabled** (`131,072` ctx) | Pre-wired as Open WebUI `TASK_MODEL` (0-delay SearXNG search query generation & auto-titling), quick translation, CNKI metadata formatting |

---

## 3. Zotero 7 / Zotero 8 + Jasminum (茉莉花) + AI Paper Reader Setup

Verified for **Zotero 7** and **Zotero 8** across desktop & remote laptops over Tailscale:

### A. Jasminum (`l0o0/jasminum` — 茉莉花中文知网/万方元数据与目录插件)
1. Install the Zotero 7 / 8 compatible `.xpi` release from `github.com/l0o0/jasminum` (**Tools -> Plugins -> Install Plugin From File**).
2. Enable **CNKI / Wanfang metadata scraping** & automatic Chinese PDF outline/TOC extraction.
3. Because `litellm_config.yaml` explicitly declares `supports_vision: true` and `supports_function_calling: true` on `qwen4-35b-a3b`, PDF page-1 screenshot vision requests pass straight through LiteLLM (`:4000/v1`) to Basalt's `--vision dynamic` encoder without stripping image blocks.

### B. Zotero AI Reader Plugins (`PapersGPT` / `AwesomeGPT` / `Beaver` / `ZotSeek`)
Use these exact OpenAI-compatible settings on any PC in your Tailscale tailnet:
- **API Base URL**: `http://<TAILSCALE_IP>:4000/v1` *(or full endpoint `http://<TAILSCALE_IP>:4000/v1/chat/completions` if the plugin asks for full path)*
- **API Key**: Mint a dedicated key via `.\stack.ps1 new-key zotero-laptop`
- **Model**: `qwen4-35b-a3b` *(use `qwen4-fast` if you want instant non-thinking abstract skimming)*
- **Embedding (if plugin supports custom OpenAI embeddings)**: Use Open WebUI's built-in bilingual knowledge base (`http://<TAILSCALE_IP>:3000`) which runs **`sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2` on CPU (0 MiB GPU VRAM)** via `https://hf-mirror.com` for accurate **Chinese CNKI + English ArXiv** cross-lingual retrieval.

### C. Tip for Complex Dual-Column Chinese / Formula-Heavy PDFs (`MinerU`)
Standard PDF text extractors often scramble dual-column Chinese CNKI layouts, tables, and LaTeX equations. Before uploading dense papers into Open WebUI Knowledge Bases or `rag_dev` (`pgvector`):
- Pre-convert complex PDFs to clean Markdown + LaTeX using **MinerU (`opendatalab/MinerU` / `magic-pdf`)** (or MinerU's free web/API extractor), then upload the resulting `.md` into Open WebUI for dramatically higher RAG citation accuracy.

---

## 4. Coding & Desktop Client Setup (Cursor, Claude Code, Cherry Studio)

- **Cursor / Continue / OpenCode / OpenAI SDK**:
  - **Base URL**: `http://<TAILSCALE_IP>:4000/v1`
  - **API Key**: `<virtual key from .\stack.ps1 new-key ...>`
  - **Model**: `qwen4-35b-a3b` (session-affinity headers are forwarded automatically via `forward_client_headers_to_llm_api: true` to maximize Basalt KV cache hits!)
- **Cherry Studio**:
  - **Provider**: OpenAI
  - **API Host**: `http://<TAILSCALE_IP>:4000` *(Cherry Studio appends `/v1/chat/completions` automatically; check preview URL in Cherry Studio)*
  - **Models**: Add `qwen4-35b-a3b` (check **Vision** + **Function Calling** toggles) and `qwen4-fast`.

---

## 5. Bilingual Literature Search (`SearXNG`) & Mainland/HK Proxy Notes

- **Works Out-of-the-Box Without Proxy**:
  - `open-webui` pulls `paraphrase-multilingual-MiniLM-L12-v2` directly from **`https://hf-mirror.com`**.
  - `searxng` (`127.0.0.1:8888`, `formats: [html, json]`) queries **`arxiv`**, **`pubmed`**, **`openalex`** (250M+ global & Chinese scholarly works without CAPTCHA), **`crossref`**, **`bing`** (`cn.bing.com` for Chinese queries / `pubscholar.cn` / `ncpssd.cn` / CNKI abstracts), and **`baidu`** (capped at `timeout: 3.5`s so Baidu CAPTCHAs never stall search).
- **Enabling Google / Google Scholar / Cloud Fallback via Host Proxy (`:7897`)**:
  - By default, Clash/Mihomo binds `127.0.0.1:7897` only (*Allow LAN* OFF). To let Docker containers route through `:7897`:
    1. Turn **ON `Allow LAN`** (`0.0.0.0:7897`) in Clash/Mihomo on the Windows host.
    2. Uncomment `CONTAINER_HTTP_PROXY=http://host.docker.internal:7897` in `D:\ai-lab\stack\.env`.
    3. Uncomment the `outgoing.proxies` block in `D:\ai-lab\stack\searxng\settings.yml`, then re-run `.\stack.ps1 daily`.
  - Internal traffic (`host.docker.internal`, `litellm`, `searxng`, `postgres`, `phoenix`, `n8n`, `hf-mirror.com`) is protected by `CONTAINER_NO_PROXY` so local calls never route through the proxy.

---

## 6. HK AI Engineer / LLMOps Portfolio Endpoints

- **Local `pgvector` Database (`127.0.0.1:5432`, profile `core`)**:
  - Connection URI: `postgresql://ailab:<POSTGRES_PASSWORD>@127.0.0.1:5432/rag_dev` (`vector` extension pre-enabled by `init-db.sql`).
- **0-RAM Langfuse Cloud vs On-Demand Arize Phoenix**:
  - **0 MB RAM Option**: Uncomment `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY` in `.env` and `success_callback: ["langfuse"]` in `litellm_config.yaml`.
  - **Local Single-Container Option (`.\stack.ps1 dev`)**: Opens **Arize Phoenix** at `http://<TAILSCALE_IP>:6006` (OTLP HTTP `http://127.0.0.1:6006/v1/traces`, OTLP gRPC `127.0.0.1:4317`); uncomment `callbacks: ["arize_phoenix"]` in `litellm_config.yaml` to stream all LiteLLM traces locally.
- **n8n Agentic Workflows (`.\stack.ps1 dev`)**:
  - UI: `http://<TAILSCALE_IP>:5678` (`Asia/Hong_Kong` timezone, OpenAI node -> `http://litellm:4000/v1`).

---

## 7. Data & Storage Layout (100% on `D:\ai-lab\`)

All persistent container state lives transparently under `D:\ai-lab\stack\data\` (zero hidden Docker volumes, zero `C:` drive usage):
- `D:\ai-lab\stack\data\postgres` — PostgreSQL 16 (`litellm` & `rag_dev` `pgvector` tables)
- `D:\ai-lab\stack\data\open-webui` — Chats, users, uploaded PDFs, & cached multilingual CPU embeddings
- `D:\ai-lab\stack\data\searxng-cache` — SearXNG runtime cache
- `D:\ai-lab\stack\data\phoenix` — Arize Phoenix SQLite/Parquet trace store
- `D:\ai-lab\stack\data\n8n` — n8n workflows & credentials
