"""LLM：流式生成文本 + tool_calls。增量直接喂流式 TTS。"""

import json
from pathlib import Path

from openai import AsyncOpenAI

# Current-stack ids. Runtime reads get_stack()["llm"]; these stay as the fallback snapshot.
BASE_URL = "https://litellm.telos-agent.com/v1"
MODEL = "dashscope/qwen3.6-27b"

_CONTRACTS = Path(__file__).resolve().parents[1] / "contracts"
_TOOLS = json.loads((_CONTRACTS / "tools.json").read_text(encoding="utf-8"))


def _parse_args(raw) -> dict:
    if isinstance(raw, dict):
        return raw
    if not raw:
        return {}
    try:
        val = json.loads(raw)
    except json.JSONDecodeError:
        return {}
    return val if isinstance(val, dict) else {}


class Llm:
    def __init__(
        self,
        tools=None,
        stack=None,
        model=None,
        tool_choice="auto",
        temperature=None,
        max_tokens=None,
    ):
        from stack import get_stack

        st = stack or get_stack()
        cfg = st.get("llm") or {}
        gw = st.get("gateway") or {}
        from auth import service_api_key

        self._model = model or cfg.get("model") or MODEL
        self.model = self._model
        if temperature is not None:
            self._temperature = float(temperature)
        elif cfg.get("temperature") is not None:
            self._temperature = float(cfg.get("temperature"))
        else:
            self._temperature = 0.7
        self.temperature = self._temperature
        self._enable_thinking = bool(cfg.get("enable_thinking", False))
        self._pass_thinking = "enable_thinking" in cfg
        self._tool_choice = tool_choice
        self.max_tokens = max_tokens
        base = cfg.get("base_url") or gw.get("base_url") or BASE_URL
        self._client = AsyncOpenAI(
            base_url=base, api_key=service_api_key(st, "llm")
        )
        self._tools = tools if tools is not None else _TOOLS

    async def stream(self, messages: list[dict]):
        """流式产出可见文本(str) 或完整 tool_call(dict: name/arguments)。

        解析 `delta.tool_calls[].function.name` / `.arguments`，与 UserSimulator
        的 SSE 读法相同；不把 tool_call 当成挂断。
        """
        kwargs = {
            "model": self._model,
            "messages": messages,
            "stream": True,
            "temperature": self._temperature,
            "tools": self._tools,
            "tool_choice": self._tool_choice,
            "extra_body": {"enable_thinking": self._enable_thinking if self._pass_thinking else False},
        }
        if self.max_tokens is not None:
            kwargs["max_tokens"] = self.max_tokens
        response = await self._client.chat.completions.create(**kwargs)
        acc: dict[int, dict] = {}
        try:
            # 直接把 SSE 读到 HTTP EOF；不能在 [DONE] 处提前关闭，否则 httpcore2 会报清理异常。
            async for line in response.response.aiter_lines():
                if not line.startswith("data:"):
                    continue
                data = line[5:].strip()
                if not data or data == "[DONE]":
                    continue
                payload = json.loads(data)
                if payload.get("error"):
                    raise RuntimeError(f"LLM stream error: {payload['error']}")
                choices = payload.get("choices") or []
                if not choices:
                    continue
                response_delta = choices[0].get("delta") or {}
                content = response_delta.get("content")
                if content:
                    yield content
                for tc in response_delta.get("tool_calls") or []:
                    idx = tc.get("index", 0)
                    slot = acc.setdefault(idx, {"name": "", "arguments": ""})
                    fn = tc.get("function") or {}
                    if fn.get("name"):
                        slot["name"] += fn["name"]
                    if fn.get("arguments"):
                        slot["arguments"] += fn["arguments"]
        finally:
            await response.response.aclose()

        for idx in sorted(acc):
            slot = acc[idx]
            name = slot.get("name") or ""
            if not name:
                continue
            yield {"name": name, "arguments": _parse_args(slot.get("arguments"))}

    async def aclose(self):
        await self._client.close()


class FakeLlm:
    """不打网关：一句台词 + move + cast，用来对 stub 验同一回合双产物。"""

    async def stream(self, messages: list[dict]):
        yield "冲了！看招！"
        yield {"name": "move", "arguments": {"dx": 1.0, "dy": 0.0}}
        yield {"name": "cast", "arguments": {"skill": "fireball", "dx": 1.0, "dy": 0.0}}

    async def aclose(self):
        return
