"""Chimera for IBM ContextForge (mcp-context-forge): asks Chimera about every tool call before it runs.

    allow            -> ContextForge runs the tool as usual
    hold             -> refused with Chimera's "needs approval" message; the real tool never runs
    deny             -> refused
    decoy            -> refused with a plain policy message (ContextForge plugins cannot answer for the tool,
                        so a caught agent is blocked rather than given the decoy's answer)
    Chimera down     -> every tool call is refused

Install: put this folder on ContextForge's PYTHONPATH and add the entry from plugins-config.yaml to
ContextForge's plugins/config.yaml (with PLUGINS_ENABLED=true). Tested with ContextForge 1.1.4.
"""

from __future__ import annotations

import itertools
import json
from typing import Any

import httpx
from cpex.framework import (
    Plugin,
    PluginConfig,
    PluginContext,
    PluginViolation,
    ToolPreInvokePayload,
    ToolPreInvokeResult,
)

__all__ = ["ChimeraPlugin"]

_ids = itertools.count(1)
# Headers worth passing on to Chimera when ContextForge forwards them (see its passthrough-headers setting).
_PASS = ("authorization", "x-agent-id", "user-agent")


def _text(body: str) -> str:
    """The message inside Chimera's JSON-RPC answer, for showing to the agent."""
    if body.startswith(("event:", "data:")):  # a streamed (SSE) answer
        body = "".join(line[5:].strip() for line in body.splitlines() if line.startswith("data:"))
    try:
        rpc = json.loads(body)
    except ValueError:
        return ""
    if not isinstance(rpc, dict):
        return ""
    if isinstance(rpc.get("error"), dict):
        return str(rpc["error"].get("message", ""))
    content = (rpc.get("result") or {}).get("content") or []
    return " ".join(str(c.get("text", "")) for c in content if isinstance(c, dict)).strip()


def _upstream_name(payload: ToolPreInvokePayload, context: PluginContext) -> str:
    """The tool's own name on its MCP server. ContextForge shows federated tools with a prefix
    (real-ops-issue-refund), but Chimera's policy and risk rules use the server's name (issue_refund)."""
    meta = (context.global_context.metadata or {}).get("tool")
    original = meta.get("original_name") if isinstance(meta, dict) else getattr(meta, "original_name", None)
    return str(original or payload.name)


def _agent(context: PluginContext) -> str:
    """The signed-in ContextForge user making the call, as Chimera's agent name."""
    user = context.global_context.user
    if isinstance(user, dict):
        user = user.get("email") or user.get("username") or user.get("id")
    return str(user or "")[:64]


class ChimeraPlugin(Plugin):
    """Sends each tool call to Chimera's decision service and acts on the answer."""

    def __init__(self, config: PluginConfig) -> None:
        super().__init__(config)
        cfg: dict[str, Any] = dict(self._config.config or {})
        self._url = str(cfg.get("chimera_url", "http://chimera:8080")).rstrip("/") + "/v1/decide"
        self._token = str(cfg.get("gateway_token", ""))
        self._timeout = float(cfg.get("timeout_seconds", 3))
        self._refusal = str(cfg.get("refusal_message", "This tool call is not allowed by policy."))
        self._client = httpx.AsyncClient(timeout=self._timeout)

    def _refuse(self, reason: str, message: str, code: str) -> ToolPreInvokeResult:
        return ToolPreInvokeResult(
            continue_processing=False,
            violation=PluginViolation(reason=reason, description=message, code=code, details={}),
        )

    async def tool_pre_invoke(self, payload: ToolPreInvokePayload, context: PluginContext) -> ToolPreInvokeResult:
        body = {
            "jsonrpc": "2.0",
            "id": next(_ids),
            "method": "tools/call",
            "params": {"name": _upstream_name(payload, context), "arguments": payload.args or {}},
        }
        sent = payload.headers.model_dump() if payload.headers is not None else {}
        headers = {k: str(v) for k, v in (sent or {}).items() if k.lower() in _PASS}
        if not any(k.lower() == "x-agent-id" for k in headers) and (agent := _agent(context)):
            headers["X-Agent-Id"] = agent
        if self._token:
            headers["X-Chimera-Gateway-Token"] = self._token
        try:
            headers["Accept"] = "application/json, text/event-stream"
            r = await self._client.post(self._url, json=body, headers=headers)
            answer = r.json() if r.status_code < 500 else None
        except (httpx.HTTPError, ValueError):
            answer = None
        if not isinstance(answer, dict) or "decision" not in answer:
            return self._refuse(
                "Security check unavailable",
                "Security check unavailable: all tool calls are paused.",
                "POLICY_UNAVAILABLE",
            )
        decision = answer["decision"]
        if decision == "allow":
            return ToolPreInvokeResult(continue_processing=True)
        if decision == "hold":
            message = _text(str(answer.get("body", ""))) or "This call needs approval before it can run."
            return self._refuse("Needs approval", message, "NEEDS_APPROVAL")
        # deny and decoy look the same to the agent, so a caught agent learns nothing about Chimera.
        return self._refuse("Not allowed", self._refusal, "NOT_ALLOWED")

    async def shutdown(self) -> None:
        await self._client.aclose()
