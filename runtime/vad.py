import numpy as np
import torch
from silero_vad import load_silero_vad

RATE = 16000
WINDOW = 512
WINDOW_MS = WINDOW * 1000 / RATE
ACTIVE_MS = 100
# 300ms cut commas. 900ms is a full beat of dead air after the player stops.
# 480ms is past a short 顿号/comma (~380ms) and well under a 900ms hang.
SILENCE_MS = 480
ON_PROB = 0.7


def vad_config(stack: dict | None = None) -> dict:
    cfg = (stack or {}).get("vad") if isinstance(stack, dict) else None
    cfg = cfg if isinstance(cfg, dict) else {}
    return {
        "active_ms": float(cfg.get("active_ms", ACTIVE_MS)),
        "silence_ms": float(cfg.get("silence_ms", SILENCE_MS)),
        "on_prob": float(cfg.get("on_prob", ON_PROB)),
    }


class Vad:
    def __init__(self, stack: dict | None = None, model=None, silence_ms: float | None = None):
        cfg = vad_config(stack)
        self._model = model if model is not None else load_silero_vad()
        self._buf = np.empty(0, dtype=np.int16)
        self._speaking = False
        self._active_ms = 0.0
        self._silence_ms = 0.0
        self.active_ms = float(cfg["active_ms"])
        self.silence_ms = float(silence_ms if silence_ms is not None else cfg["silence_ms"])
        self.on_prob = float(cfg["on_prob"])

    def feed(self, pcm: np.ndarray) -> list[str]:
        """缓存音频，攒满一个 VAD 窗口后执行检测。

        大多数调用返回空列表，只有状态变化时才返回
        ``speech_start`` 或 ``speech_end``。
        """
        events: list[str] = []
        self._buf = np.concatenate([self._buf, pcm])
        while len(self._buf) >= WINDOW:
            window, self._buf = self._buf[:WINDOW], self._buf[WINDOW:]
            prob = self._model(
                torch.from_numpy(window.astype(np.float32) / 32768.0), RATE
            ).item()
            events.extend(self._step(prob))
        return events

    def _step(self, prob: float) -> list[str]:
        if not self._speaking:
            if prob > self.on_prob:
                self._active_ms += WINDOW_MS
            else:
                self._active_ms = 0.0

            if self._active_ms >= self.active_ms:
                self._speaking = True
                self._active_ms, self._silence_ms = 0.0, 0.0
                return ["speech_start"]
            return []

        if prob < self.on_prob:
            self._silence_ms += WINDOW_MS
            if self._silence_ms >= self.silence_ms:
                self._speaking = False
                self._active_ms, self._silence_ms = 0.0, 0.0
                return ["speech_end"]
        else:
            self._silence_ms = 0.0
        return []
