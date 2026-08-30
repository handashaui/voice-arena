"""Mic: 本地 16k 单声道 int16 采集 + 播放。对应 UserSimulator 的 vapcall。"""

import asyncio
import threading

import numpy as np
import sounddevice as sd

RATE = 16000
FRAME = 512


class Mic:
    def __init__(self):
        self._in_q: asyncio.Queue[np.ndarray] = asyncio.Queue(maxsize=16)
        self._play = bytearray()
        self._lock = threading.Lock()
        self._stream: sd.Stream | None = None
        self._loop: asyncio.AbstractEventLoop | None = None

    def start(self):
        self._loop = asyncio.get_running_loop()
        self._stream = sd.Stream(
            samplerate=RATE,
            channels=1,
            dtype="int16",
            blocksize=FRAME,
            callback=self._duplex,
        )
        self._stream.start()

    def _duplex(self, indata, outdata, frames, time_info, status):
        pcm = np.ascontiguousarray(indata[:, 0], dtype=np.int16).copy()
        loop = self._loop
        if loop is not None:
            loop.call_soon_threadsafe(self._put, pcm)
        with self._lock:
            need = frames * 2
            chunk = bytes(self._play[:need])
            del self._play[: len(chunk)]
        n = len(chunk) // 2
        if n:
            outdata[:n, 0] = np.frombuffer(chunk, dtype=np.int16)
        if n < frames:
            outdata[n:, 0] = 0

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
        if self._stream is not None:
            self._stream.stop()
            self._stream.close()
            self._stream = None
