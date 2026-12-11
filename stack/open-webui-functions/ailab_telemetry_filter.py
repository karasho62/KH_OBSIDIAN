"""
title: AI-Lab Real-Time Speed, TTFT, Token & Context Telemetry
author: karasho62
version: 1.0.0
description: Displays live & persisted generation speed (tok/s), TTFT, token breakdown (prompt/cached/reasoning/completion), and 128K context usage in Open WebUI while recording JSONL telemetry.
required_open_webui_version: 0.14.0
"""

from __future__ import annotations

import json
import os
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Optional

from pydantic import BaseModel, Field


# Module-level state survives even if Filter() is re-instantiated
_ACTIVE_RUNS: dict[str, dict[str, Any]] = {}


class Filter:
    class Valves(BaseModel):
        priority: int = Field(
            default=99,
            description="Filter execution priority (runs after content filters on outlet).",
        )
        context_limit: int = Field(
            default=131072,
            description="Model maximum context window in tokens (131,072 = 128K).",
        )
        emit_status_banner: bool = Field(
            default=True,
            description="Display & persist telemetry status badge on every chat response.",
        )
        record_jsonl: bool = Field(
            default=True,
            description="Append structured per-turn telemetry to JSONL on disk.",
        )
        jsonl_path: str = Field(
            default="/app/backend/data/telemetry/chat_metrics.jsonl",
            description="Container path for recorded telemetry JSONL.",
        )
        max_tracked_turns: int = Field(
            default=512,
            description="Maximum in-flight turn entries kept in memory.",
        )

    def __init__(self) -> None:
        self.valves = self.Valves()
        self._runs = _ACTIVE_RUNS

    def _make_key(
        self,
        __metadata__: Optional[dict] = None,
        payload: Optional[dict] = None,
        create_if_missing: bool = True,
    ) -> str:
        if isinstance(__metadata__, dict):
            run_id = __metadata__.get("_ailab_telemetry_run_id")
            if run_id:
                return f"run::{run_id}"
            if create_if_missing:
                run_id = uuid.uuid4().hex
                __metadata__["_ailab_telemetry_run_id"] = run_id
                return f"run::{run_id}"
            chat_id = __metadata__.get("chat_id") or ""
            msg_id = __metadata__.get("message_id") or ""
            if chat_id or msg_id:
                return f"{chat_id}::{msg_id}"

        body = payload if isinstance(payload, dict) else {}
        chat_id = body.get("chat_id") or "anon_chat"
        msg_id = body.get("id") or "anon_msg"
        return f"{chat_id}::{msg_id}"

    def _prune_runs(self, now: float) -> None:
        # Evict stale turns older than 30 minutes
        stale = [
            k
            for k, v in self._runs.items()
            if (now - float(v.get("t_inlet", now))) > 1800.0
        ]
        for k in stale:
            self._runs.pop(k, None)

        cap = max(int(self.valves.max_tracked_turns or 512), 32)
        while len(self._runs) > cap:
            oldest_key = next(iter(self._runs))
            self._runs.pop(oldest_key, None)

    def _ensure_run(
        self,
        key: str,
        now: float,
        model: str = "",
        chat_id: str = "",
        message_id: str = "",
    ) -> dict[str, Any]:
        state = self._runs.get(key)
        if state is None:
            self._prune_runs(now)
            state = {
                "chat_id": chat_id,
                "message_id": message_id,
                "model": model,
                "t_inlet": now,
                "t_llm_start": now,
                "t_first_token": None,
                "t_last_token": None,
                "stream_chunks": 0,
                "reasoning_chunks": 0,
                "content_chunks": 0,
                "usage": None,
                "timings": None,
            }
            self._runs[key] = state
        else:
            if model:
                state["model"] = model
            if chat_id:
                state["chat_id"] = chat_id
            if message_id:
                state["message_id"] = message_id
        return state

    def inlet(
        self,
        body: dict,
        __metadata__: Optional[dict] = None,
        __user__: Optional[dict] = None,
    ) -> dict:
        now = time.perf_counter()
        if isinstance(body, dict) and body.get("stream"):
            stream_opts = body.get("stream_options")
            if not isinstance(stream_opts, dict):
                stream_opts = {}
            stream_opts["include_usage"] = True
            body["stream_options"] = stream_opts

        meta = __metadata__ if isinstance(__metadata__, dict) else {}
        key = self._make_key(__metadata__, body, create_if_missing=True)
        self._runs.pop(key, None)
        self._ensure_run(
            key=key,
            now=now,
            model=str((body or {}).get("model") or ""),
            chat_id=str(meta.get("chat_id") or (body or {}).get("chat_id") or ""),
            message_id=str(meta.get("message_id") or (body or {}).get("id") or ""),
        )
        return body

    def request(
        self,
        body: dict,
        __metadata__: Optional[dict] = None,
    ) -> dict:
        # Runs in Open WebUI v0.14.0 right after RAG / SearXNG injection,
        # immediately before the HTTP request is sent to LiteLLM / Basalt.
        now = time.perf_counter()
        if isinstance(body, dict) and body.get("stream"):
            stream_opts = body.get("stream_options")
            if not isinstance(stream_opts, dict):
                stream_opts = {}
            stream_opts["include_usage"] = True
            body["stream_options"] = stream_opts

        meta = __metadata__ if isinstance(__metadata__, dict) else {}
        key = self._make_key(__metadata__, body, create_if_missing=True)
        state = self._ensure_run(
            key=key,
            now=now,
            model=str((body or {}).get("model") or ""),
            chat_id=str(meta.get("chat_id") or ""),
            message_id=str(meta.get("message_id") or ""),
        )
        state["t_llm_start"] = now
        return body

    def stream(
        self,
        event: dict,
        __metadata__: Optional[dict] = None,
    ) -> dict:
        if not isinstance(event, dict):
            return event

        now = time.perf_counter()
        meta = __metadata__ if isinstance(__metadata__, dict) else {}
        key = self._make_key(meta, None)
        state = self._ensure_run(
            key=key,
            now=now,
            model=str(event.get("model") or ""),
            chat_id=str(meta.get("chat_id") or ""),
            message_id=str(meta.get("message_id") or ""),
        )

        choices = event.get("choices")
        if isinstance(choices, list) and choices:
            first_choice = choices[0] if isinstance(choices[0], dict) else {}
            delta = first_choice.get("delta")
            if not isinstance(delta, dict):
                delta = first_choice.get("message") if isinstance(first_choice.get("message"), dict) else {}

            has_content = bool(delta.get("content"))
            has_reasoning = bool(delta.get("reasoning_content") or delta.get("reasoning"))
            has_tools = bool(delta.get("tool_calls") or delta.get("function_call"))

            if has_content or has_reasoning or has_tools:
                if state["t_first_token"] is None:
                    state["t_first_token"] = now
                state["t_last_token"] = now
                state["stream_chunks"] = int(state.get("stream_chunks", 0)) + 1
                if has_reasoning:
                    state["reasoning_chunks"] = int(state.get("reasoning_chunks", 0)) + 1
                if has_content:
                    state["content_chunks"] = int(state.get("content_chunks", 0)) + 1

        if isinstance(event.get("timings"), dict) and event["timings"]:
            state["timings"] = event["timings"]

        if isinstance(event.get("usage"), dict) and event["usage"]:
            state["usage"] = event["usage"]

        return event

    @staticmethod
    def _estimate_tokens_fallback(text: str) -> int:
        if not text:
            return 0
        # Multilingual heuristic (~1.5 chars/tok for CJK, ~4 chars/tok for ASCII)
        cjk = sum(1 for ch in text if "\u4e00" <= ch <= "\u9fff")
        other = len(text) - cjk
        return max(1, int(round(cjk / 1.5 + other / 4.0)))

    async def outlet(
        self,
        body: dict,
        __metadata__: Optional[dict] = None,
        __event_emitter__: Optional[Callable] = None,
        __model__: Optional[dict] = None,
        __user__: Optional[dict] = None,
    ) -> dict:
        t_end = time.perf_counter()
        meta = __metadata__ if isinstance(__metadata__, dict) else {}
        if meta.get("internal") is True:
            return body

        key = self._make_key(__metadata__, body, create_if_missing=False)
        state = self._runs.pop(key, None)
        if state is None:
            # Fallback match by chat_id if message_id changed between inlet and outlet
            target_chat = str(meta.get("chat_id") or (body or {}).get("chat_id") or "")
            if target_chat:
                for k in list(self._runs.keys()):
                    if k.startswith(f"{target_chat}::"):
                        state = self._runs.pop(k, None)
                        break

        if state is None:
            state = {
                "chat_id": str(meta.get("chat_id") or (body or {}).get("chat_id") or ""),
                "message_id": str(meta.get("message_id") or (body or {}).get("id") or ""),
                "model": str((body or {}).get("model") or (__model__ or {}).get("id") or ""),
                "t_inlet": t_end,
                "t_llm_start": t_end,
                "t_first_token": None,
                "t_last_token": None,
                "stream_chunks": 0,
                "reasoning_chunks": 0,
                "content_chunks": 0,
                "usage": None,
                "timings": None,
            }

        messages = (body or {}).get("messages") if isinstance(body, dict) else []
        last_msg = messages[-1] if isinstance(messages, list) and messages and isinstance(messages[-1], dict) else {}

        usage = state.get("usage")
        if not isinstance(usage, dict) or not usage:
            msg_usage = last_msg.get("usage") or (last_msg.get("info") or {}).get("usage")
            usage = msg_usage if isinstance(msg_usage, dict) else {}

        timings = state.get("timings")
        if not isinstance(timings, dict):
            timings = {}

        # --- Token Breakdown ---
        prompt_tokens = int(usage.get("prompt_tokens") or timings.get("prompt_n") or 0)
        completion_tokens = int(usage.get("completion_tokens") or timings.get("predicted_n") or 0)

        prompt_details = usage.get("prompt_tokens_details") if isinstance(usage.get("prompt_tokens_details"), dict) else {}
        comp_details = usage.get("completion_tokens_details") if isinstance(usage.get("completion_tokens_details"), dict) else {}

        cached_tokens = int(
            prompt_details.get("cached_tokens")
            if prompt_details.get("cached_tokens") is not None
            else (usage.get("cache_read_input_tokens") or timings.get("cache_n") or 0)
        )
        reasoning_tokens = int(
            comp_details.get("reasoning_tokens")
            if comp_details.get("reasoning_tokens") is not None
            else 0
        )

        # Fallback estimation only if upstream did not return usage
        if prompt_tokens <= 0 and isinstance(messages, list):
            prior_text = "\n".join(
                str(m.get("content") or "")
                for m in messages[:-1]
                if isinstance(m, dict)
            )
            prompt_tokens = self._estimate_tokens_fallback(prior_text)

        if completion_tokens <= 0:
            stream_chunks = int(state.get("stream_chunks") or 0)
            if stream_chunks > 0:
                completion_tokens = stream_chunks
                if reasoning_tokens <= 0:
                    reasoning_tokens = int(state.get("reasoning_chunks") or 0)
            else:
                reply_text = str(last_msg.get("content") or "")
                completion_tokens = self._estimate_tokens_fallback(reply_text)

        total_tokens = int(usage.get("total_tokens") or (prompt_tokens + completion_tokens))

        # --- Latency & Speed Calculations ---
        t_inlet = float(state.get("t_inlet") or t_end)
        t_llm_start = float(state.get("t_llm_start") or t_inlet)
        t_first = state.get("t_first_token")
        t_last = state.get("t_last_token")

        e2e_s = max(t_end - t_llm_start, 0.001)
        rag_overhead_ms = round(max(t_llm_start - t_inlet, 0.0) * 1000.0, 1)

        if t_first is not None:
            ttft_s = max(float(t_first) - t_llm_start, 0.001)
        elif timings.get("prompt_ms") is not None:
            ttft_s = max(float(timings["prompt_ms"]) / 1000.0, 0.001)
        else:
            ttft_s = e2e_s

        hw_pred_tps = float(timings.get("predicted_per_second") or 0.0)
        if hw_pred_tps > 0.0:
            decode_tok_s = hw_pred_tps
        elif t_first is not None and completion_tokens > 1:
            decode_elapsed = max(float(t_last or t_end) - float(t_first), 0.001)
            decode_tok_s = completion_tokens / decode_elapsed
        else:
            decode_tok_s = completion_tokens / e2e_s

        e2e_tok_s = completion_tokens / e2e_s

        context_limit = max(int(self.valves.context_limit or 131072), 1)
        context_pct = (total_tokens / context_limit) * 100.0

        model_name = str(
            state.get("model")
            or (body or {}).get("model")
            or (__model__ or {}).get("id")
            or "unknown"
        )

        # --- 1. Native Open WebUI Status Banner (Live WebSocket + Persisted in statusHistory) ---
        banner = (
            f"\u26a1 {decode_tok_s:.1f} tok/s | "
            f"\u9996\u5b57 {ttft_s:.2f}s | "
            f"Token: \u5165 {prompt_tokens:,} (\u7f13 {cached_tokens:,}) + "
            f"\u51fa {completion_tokens:,} (\u601d {reasoning_tokens:,}) | "
            f"\u4e0a\u4e0b\u6587: {total_tokens:,} / {context_limit:,} ({context_pct:.2f}%)"
        )

        if self.valves.emit_status_banner and callable(__event_emitter__):
            try:
                await __event_emitter__(
                    {
                        "type": "status",
                        "data": {
                            "description": banner,
                            "done": True,
                        },
                    }
                )
            except Exception:
                pass

        # --- 2. Persistent Structured JSONL Telemetry Log ---
        if self.valves.record_jsonl:
            try:
                record: dict[str, Any] = {
                    "timestamp": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
                    "chat_id": str(state.get("chat_id") or meta.get("chat_id") or ""),
                    "message_id": str(state.get("message_id") or meta.get("message_id") or ""),
                    "model": model_name,
                    "ttft_ms": round(ttft_s * 1000.0, 1),
                    "rag_overhead_ms": rag_overhead_ms,
                    "decode_tok_s": round(decode_tok_s, 2),
                    "e2e_tok_s": round(e2e_tok_s, 2),
                    "prompt_tokens": prompt_tokens,
                    "cached_tokens": cached_tokens,
                    "completion_tokens": completion_tokens,
                    "reasoning_tokens": reasoning_tokens,
                    "total_tokens": total_tokens,
                    "context_limit": context_limit,
                    "context_pct": round(context_pct, 4),
                }
                if timings.get("prompt_per_second") is not None:
                    record["prompt_tok_s"] = round(float(timings["prompt_per_second"]), 2)
                if timings.get("draft_n"):
                    draft_n = int(timings["draft_n"])
                    draft_acc = int(timings.get("draft_n_accepted") or 0)
                    record["mtp_accept_pct"] = round((draft_acc / draft_n) * 100.0, 1)

                out_path = Path(self.valves.jsonl_path)
                out_path.parent.mkdir(parents=True, exist_ok=True)
                with out_path.open("a", encoding="utf-8") as fh:
                    fh.write(json.dumps(record, ensure_ascii=False) + "\n")
            except Exception:
                pass

        return body
