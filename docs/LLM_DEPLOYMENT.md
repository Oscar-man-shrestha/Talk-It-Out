# Persistent LLM & Pipeline Worker Deployment Guide

This guide covers deploying an always-on, self-hosted LLM inference endpoint and the Python rewrite worker (`pipeline/`) for **Talk It Out**, resolving the operational gap where group rewrites stall without a persistent model server.

The worker speaks the OpenAI Chat Completions API (`POST /v1/chat/completions`) and communicates with the backend exclusively over HTTP (`/internal/pipeline/*`) using `X-Pipeline-Key`. It never connects to PostgreSQL directly and never logs message text or sender identity.

---

## Option 1: All-in-One Docker Compose (`--profile ai`)

Best for a single VPS or dedicated server running the full stack (`db`, `migrate`, `api`, `web`, `ollama`, `pipeline`).

### 1. Configure `.env`

Copy `.env.stack.example` to `.env` at the repository root and set:

```dotenv
POSTGRES_PASSWORD=<64-char-hex>
JWT_SECRET=<64-char-hex>

# Enable external Python worker instead of the in-process stub
PIPELINE_MODE=external
RUN_STUB_WORKER=false
PIPELINE_API_KEY=<64-char-hex>

# Model to pull and serve via Ollama
OLLAMA_MODEL=qwen2.5:3b
```

Generate secrets with `openssl rand -hex 32`.

### 2. Start the Stack with AI Enabled

```bash
docker compose --profile ai up -d --build
```

What this starts:
- `ollama`: Persistent `ollama/ollama:latest` container with model weights cached in the `ollama_data` volume.
- `ollama-pull`: One-shot init container that pulls `OLLAMA_MODEL` (`qwen2.5:3b`, ~1.9 GB) before the worker starts.
- `pipeline`: Built from `Dockerfile.pipeline` (Python 3.13-slim, zero third-party dependencies, non-root `worker` user), polling `http://api:3000` and calling `http://ollama:11434/v1/chat/completions` with `MODEL_EXTRA_BODY={"keep_alive":"-1"}` so the model stays warm in memory.

> **GPU Acceleration:** To use an NVIDIA GPU, install `nvidia-container-toolkit` on the host and uncomment the `deploy.resources.reservations.devices` block under `ollama` in `docker-compose.yml`. CPU-only inference also works (within the 300s job lease) but is slower.

---

## Option 2: Dedicated GPU Host (vLLM) + External Worker

Best for higher concurrency or lower rewrite latency (< 2s) when the API is hosted separately (e.g., Render, Fly.io, or Cloud Run).

### 1. Serve `Qwen/Qwen2.5-3B-Instruct` with vLLM

On a GPU instance (minimum 8 GB VRAM, e.g., T4 16 GB):

```bash
vllm serve Qwen/Qwen2.5-3B-Instruct \
  --served-model-name qwen2.5-3b \
  --max-model-len 8192 \
  --dtype half \
  --port 8000 \
  --api-key "$MODEL_API_KEY"
```

Put vLLM behind TLS (or a private VPC/tailnet) so `MODEL_API_KEY` and message payloads are encrypted in transit.

### 2. Run the Worker (`Dockerfile.pipeline` or systemd)

Configure `pipeline/.env` (see `pipeline/.env.example`):

```dotenv
PIPELINE_BACKEND_BASE_URL=https://api.yourdomain.com
PIPELINE_API_KEY=<matching-backend-PIPELINE_API_KEY>

MODEL_ENDPOINT=https://llm.internal.yourdomain.com/v1/chat/completions
MODEL_ID=qwen2.5-3b
MODEL_API_KEY=<matching-vllm-api-key>
MODEL_TEMPERATURE=0.2
MODEL_MAX_TOKENS=1024
MODEL_REQUEST_TIMEOUT_SECONDS=120
MODEL_KEEP_WARM_SECONDS=600
```

Run via Docker:

```bash
docker build -f Dockerfile.pipeline -t talkitout-pipeline .
docker run -d --restart unless-stopped --env-file pipeline/.env talkitout-pipeline
```

---

## Verification Checklist (Required Before Production)

Before routing live user traffic to a newly deployed model endpoint:

1. **Run the adversarial & functional smoke test** against the target endpoint (uses synthetic prompts only; never pass real user data):
   ```bash
   cd pipeline
   python scripts/smoke_model.py \
     --endpoint http://127.0.0.1:11434/v1/chat/completions \
     --model qwen2.5:3b \
     --show-output
   ```
   Verify exit code `0` (`FUNCTIONAL` PASS + `ADVERSARIAL` PASS) or manually review any `SUSPECTED` output per `pipeline/README.md`.

2. **Run the live end-to-end stack check**:
   ```bash
   cd backend
   npm run check:live
   ```
   Confirm the worker claims a pending job, returns an `ok` rewrite outcome, and publishes cleanly after controller acceptance.

3. **Monitor worker & backend health**:
   - Backend readiness: `GET /ready` (should return `200 {"status":"ready"}`).
   - Worker logs (`docker compose logs -f pipeline`): watch for `model_unavailable` or `model_timeout` error codes. Remember `MODEL_REQUEST_TIMEOUT_SECONDS` (default `120`) must stay strictly below `PIPELINE_LEASE_SECONDS` (default `300`).
