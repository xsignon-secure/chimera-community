"""Chimera for the LiteLLM proxy's MCP gateway: asks Chimera about every MCP tool call before it runs.

    allow            -> LiteLLM runs the tool as usual
    hold             -> refused with Chimera's "needs approval" message; the real tool never runs
    deny             -> refused
    decoy            -> refused with a plain policy message (LiteLLM guardrails cannot answer for the tool,
                        so a caught agent is blocked rather than given the decoy's answer)
    Chimera down     -> every tool call is refused

Install: put this folder on the proxy's PYTHONPATH and add the guardrail from config.yaml
(guardrail: chimera_litellm.ChimeraGuardrail, mode: pre_mcp_call, default_on: true). Tested with LiteLLM 1.115.1.
"""

from __future__ import annotations

import itertools
import json
import os
from typing import Any

import httpx
from fastapi import HTTPException
from litellm.integrations.custom_guardrail import CustomGuardrail

__all__ = ["ChimeraGuardrail"]

_ids = itertools.count(1)
# Headers worth passing on to Chimera when the agent sends them to LiteLLM.
_PASS = ("x-agent-id", "user-agent")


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


class ChimeraGuardrail(CustomGuardrail):
    """Sends each MCP tool call to Chimera's decision service and acts on the answer."""

    def __init__(
        self,
        chimera_url: str | None = None,
        gateway_token: str | None = None,
        timeout_seconds: float = 3,
        refusal_message: str = "This tool call is not allowed by policy.",
        **kwargs: Any,
    ) -> None:
        super().__init__(**kwargs)
        base = chimera_url or os.environ.get("CHIMERA_URL", "http://chimera:8080")
        self._url = base.rstrip("/") + "/v1/decide"
        self._token = gateway_token or os.environ.get("CHIMERA_GATEWAY_TOKEN", "")
        self._refusal = refusal_message
        self._client = httpx.AsyncClient(timeout=float(timeout_seconds))

    async def async_pre_call_hook(self, user_api_key_dict: Any, cache: Any, data: dict, call_type: str) -> dict | None:
        if call_type != "call_mcp_tool":
            return data
        body = {
            "jsonrpc": "2.0",
            "id": next(_ids),
            "method": "tools/call",
            "params": {"name": str(data.get("mcp_tool_name", "")), "arguments": data.get("mcp_arguments") or {}},
        }
        sent = (data.get("metadata") or {}).get("headers") or {}
        headers = {k: str(v) for k, v in sent.items() if k.lower() in _PASS}
        if bearer := data.get("incoming_bearer_token"):
            if str(bearer).startswith("cap."):  # a Chimera capability pass, not a LiteLLM key
                headers["Authorization"] = f"Bearer {bearer}"
        agent = getattr(user_api_key_dict, "key_alias", None) or getattr(user_api_key_dict, "user_id", None)
        if not any(k.lower() == "x-agent-id" for k in headers) and agent:
            headers["X-Agent-Id"] = str(agent)[:64]
        if self._token:
            headers["X-Chimera-Gateway-Token"] = self._token
        headers["Accept"] = "application/json, text/event-stream"
        try:
            r = await self._client.post(self._url, json=body, headers=headers)
            answer = r.json() if r.status_code < 500 else None
        except (httpx.HTTPError, ValueError):
            answer = None
        if not isinstance(answer, dict) or "decision" not in answer:
            raise HTTPException(status_code=503, detail="Security check unavailable: all tool calls are paused.")
        decision = answer["decision"]
        if decision == "allow":
            return data
        if decision == "hold":
            message = _text(str(answer.get("body", ""))) or "This call needs approval before it can run."
            raise HTTPException(status_code=403, detail=message)
        # deny and decoy look the same to the agent, so a caught agent learns nothing about Chimera.
        raise HTTPException(status_code=403, detail=self._refusal)
