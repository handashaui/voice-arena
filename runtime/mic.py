"""Mic: 本地 16k 单声道 int16 采集 + 播放。对应 UserSimulator 的 vapcall。"""

import asyncio
import threading

import numpy as np
import sounddevice as sd

RATE = 16000
FRAME = 512


def capture_for_vad(indata: np.ndarray, playing: bool) -> np.ndarray:
    """Mute the capture path while TTS is on the same duplex stream.

    TTS echo into the mic looks like the player talking and will barge-in.
    Zeros while playing is the v1 gate: VAD must not see the loudspeaker.
    """
    if playing:
        n = int(indata.shape[0]) if hasattr(indata, "shape") else len(indata)
        return np.zeros(n, dtype=np.int16)
    return np.ascontiguousarray(indata, dtype=np.int16)


class Mic:
    def __init__(self):
        self._in_q: asyncio.Queue[np.ndarray] = asyncio.Queue(maxsize=16)
        self._play = bytearray()
        self._lock = threading.Lock()
        self._stream: sd.Stream | None = None
        self._loop: asyncio.AbstractEventLoop | None = None
        self._closed = False

    def start(self):
        self._loop = asyncio.get_running_loop()
        self._closed = False
        self._stream = sd.Stream(
            samplerate=RATE,
            channels=1,
            dtype="int16",
            blocksize=FRAME,
            callback=self._duplex,
        )
        self._stream.start()

    def is_playing(self) -> bool:
        with self._lock:
            return len(self._play) > 0

    def _duplex(self, indata, outdata, frames, time_info, status):
        with self._lock:
            need = frames * 2
            chunk = bytes(self._play[:need])
            del self._play[: len(chunk)]
            playing = len(self._play) > 0 or len(chunk) > 0
        n = len(chunk) // 2
        if n:
            outdata[:n, 0] = np.frombuffer(chunk, dtype=np.int16)
        if n < frames:
            outdata[n:, 0] = 0
        raw = np.ascontiguousarray(indata[:, 0], dtype=np.int16)
        pcm = capture_for_vad(raw, playing)
        loop = self._loop
        if loop is not None:
            loop.call_soon_threadsafe(self._put, pcm)

    def _put(self, pcm: np.ndarray):
        try:
            self._in_q.put_nowait(pcm)
        except asyncio.QueueFull:
            pass

    async def frames(self):
        while True:
            yield await self._in_q.get()

    async def send(self, pcm: np.ndarray):
        data = np.ascontiguousarray(pcm, dtype=np.int16).tobytes()
        with self._lock:
            self._play.extend(data)

    def stop_playing(self):
        with self._lock:
            self._play.clear()

    def close(self):
        self._closed = True
        self.stop_playing()
        if self._stream is not None:
            self._stream.stop()
            self._stream.close()
            self._stream = None
        self._loop = None
