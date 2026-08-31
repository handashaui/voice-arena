"""Speech-to-action loop: mic -> VAD -> ASR -> LLM -> TTS + va-bus actions."""

import argparse
import asyncio
import json
import os
import sys
import time
from collections import deque
from contextlib import aclosing
from pathlib import Path

from bus import ROOT, Bus, bind_tool_call, log
from combo import COMBINE, ComboBook
from fear import (
    BRAVE,
    WHIMPER,
    FearGate,
    comfort_follow,
    flinch,
    is_comfort,
)
from files import FILES, apply_files
from llm import FakeLlm, Llm
from memory import CompanionMemory, handle_match_event
from plan import PLAN_WHEN, PendingPlan, fire_world_event
from reach import TOO_FAR, ReachGate
from scared import SCARED, ChargeGate, bark_if_dodge
from script import DEFAULT_PERSONA, Script, compact_world, load_skills, persona_ids, tools_for_persona
from stack import (
    DEFAULT_STACK,
    apply_cli_overrides,
    available_stacks,
    load_stack,
    set_stack,
)

PREROLL_FRAMES = 30
_FLUSH_CHARS = "。！？!?；;\n"
_FIRST_FLUSH_CHARS = _FLUSH_CHARS + "，,、"
MIN_FLUSH_CHARS = 6
MAX_PENDING_CHARS = 30


def bypass_gateway_proxy():
    """LiteLLM/ASR/TTS are on *.telos-agent.com; a leftover HTTP_PROXY times out via squid."""
    extra = "localhost,127.0.0.1,.telos-agent.com,litellm.telos-agent.com"
    cur = os.environ.get("NO_PROXY") or os.environ.get("no_proxy") or ""
    parts = {p.strip() for p in cur.split(",") if p.strip()}
    parts.update(extra.split(","))
    joined = ",".join(sorted(parts))
    os.environ["NO_PROXY"] = joined
    os.environ["no_proxy"] = joined


def load_gateway_key():
    """LITELLM_API_KEY, else ANTHROPIC_AUTH_TOKEN from env or ~/.claude/settings.json."""
    key = os.environ.get("LITELLM_API_KEY") or os.environ.get("ANTHROPIC_AUTH_TOKEN")
    if not key:
        settings = Path.home() / ".claude" / "settings.json"
        if settings.is_file():
            data = json.loads(settings.read_text(encoding="utf-8"))
            key = (data.get("env") or {}).get("ANTHROPIC_AUTH_TOKEN")
    if not key:
        raise SystemExit("missing ANTHROPIC_AUTH_TOKEN / LITELLM_API_KEY")
    os.environ["LITELLM_API_KEY"] = key
    os.environ.setdefault("ANTHROPIC_AUTH_TOKEN", key)


def parse_args(argv=None):
    p = argparse.ArgumentParser(description="voice-arena controller")
    p.add_argument("--bus", choices=("stdio", "ws"), default="ws")
    p.add_argument("--url", default=None, help="websocket url, default ws://127.0.0.1:9080")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=9080)
    p.add_argument("--actor", default="c1")
    p.add_argument(
        "--godot",
        default=None,
        help="Godot 4.7.2 binary. Default: tools/run_game.sh (honors GODOT=, then known 4.7.2 paths).",
    )
    p.add_argument("--stub", action="store_true", help="talk to tools/stub_bus.py instead of Godot")
    p.add_argument("--text", default=None, help="inject one spoken command, skip mic/VAD/ASR")
    p.add_argument("--no-tts", action="store_true")
    p.add_argument("--fake-llm", action="store_true")
    try:
        choices = persona_ids()
    except (OSError, json.JSONDecodeError, TypeError):
        choices = ["fox", "owl", "weasel"]
    if not choices:
        choices = ["fox"]
    p.add_argument(
        "--persona",
        default=DEFAULT_PERSONA,
        choices=choices,
        help="persona id from contracts/personas.json (default fox). TTS uses contracts/voices.json persona_default.",
    )
    stack_names = ", ".join(available_stacks()) or DEFAULT_STACK
    p.add_argument(
        "--stack",
        default=DEFAULT_STACK,
        help=f"named stack in configs/stacks/<name>.yaml ({stack_names}; default {DEFAULT_STACK})",
    )
    p.add_argument("--llm-model", default=None, help="override stack llm.model for this run")
    p.add_argument(
        "--voice",
        default=None,
        help="override 音色: fox-female, 噜妹, female/male, or a Fish reference_id",
    )
    p.add_argument(
        "--watch-pid",
        type=int,
        default=0,
        help="exit (and close the mic) when this pid dies, e.g. the Godot window",
    )
    args = p.parse_args(argv)
    stack = apply_cli_overrides(
        load_stack(args.stack),
        llm_model=args.llm_model,
        voice=args.voice,
        persona=args.persona,
    )
    set_stack(stack)
    args.stack_cfg = stack
    return args


def stub_cmd() -> list[str]:
    return [sys.executable, str(ROOT / "tools" / "stub_bus.py"), "--stdio"]


def pid_is_alive(pid: int) -> bool:
    if not pid or pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    return True


async def watch_pid_until_dead(pid: int, interval: float = 0.2):
    """Return when pid is gone. Used so closing the Godot window stops the controller."""
    while pid_is_alive(pid):
        await asyncio.sleep(interval)


def godot_cmd(godot: str | None) -> list[str]:
    """Spawn Godot via tools/run_game.sh so a PATH install is not required."""
    if godot:
        resolved = Path(godot).expanduser()
        if resolved.is_file() and os.access(resolved, os.X_OK):
            os.environ["GODOT"] = str(resolved.resolve())
    return [str(ROOT / "tools" / "run_game.sh"), "--bus=stdio"]


async def play_turn(
    bus: Bus,
    stream,
    my_epoch: int,
    epoch_get,
    play_pcm,
    use_tts: bool,
    log_fn,
    default_skill: str = "fireball",
    allowed_skills=None,
    tts_voice: str | None = None,
    plan: PendingPlan | None = None,
    combos: ComboBook | None = None,
    persona: str | None = None,
    on_learn=None,
    catalog: dict | None = None,
    fear: FearGate | None = None,
    charge: ChargeGate | None = None,
    reach: ReachGate | None = None,
):
    """One LLM turn: content -> speech (+ TTS), tool_calls -> action. Epoch-gated.

    `plan_when` arms `plan` (one slot) instead of becoming a wire action.
    `combine` writes a player-owned catalog row and is never a wire action.
    `files` moves/lists sandbox files and is never a wire action; a success
    is followed by `scene` (desktop, pose=grab on move).
    `cast` of a combo id expands to the two source skills.
    While `fear.afraid`, a `move` that walks into the fire is dropped.
    A charge dodge still `move`s and may `speech` 「好怕……」.
    A doomed fireball `cast` is dropped and may `speech` 「太远了，打不了」.
    """
    session = None
    started = None
    if reach is not None:
        reach.reset_turn()
    if use_tts:
        from tts import TtsSession
        session = TtsSession(tts_voice)
        started = asyncio.create_task(session.start())

    reply_text = ""
    segment = ""

    async def feed_llm():
        nonlocal reply_text, segment
        pending = 0
        first_segment = True
        async with aclosing(stream) as deltas:
            async for delta in deltas:
                if my_epoch != epoch_get():
                    return
                if isinstance(delta, str):
                    if not reply_text:
                        log_fn("llm_first")
                    reply_text += delta
                    segment += delta
                    pending += len(delta)
                    if session is not None:
                        await started
                        await session.feed(delta)
                    boundary = _FIRST_FLUSH_CHARS if first_segment else _FLUSH_CHARS
                    hit = any(ch in boundary for ch in delta)
                    if (hit and (first_segment or pending >= MIN_FLUSH_CHARS)) or pending >= MAX_PENDING_CHARS:
                        if session is not None:
                            await session.flush()
                        if my_epoch == epoch_get() and segment.strip():
                            await bus.send_speech(segment, my_epoch)
                        first_segment = False
                        pending = 0
                        segment = ""
                elif isinstance(delta, dict) and delta.get("name"):
                    if my_epoch != epoch_get():
                        return
                    name = delta["name"]
                    if name == PLAN_WHEN:
                        if plan is None:
                            log_fn("plan_when dropped (no slot)")
                            continue
                        slot = plan.arm_from_tool(delta.get("arguments") or {}, my_epoch)
                        if slot:
                            log_fn(f"plan_when event={slot.get('event')} epoch={my_epoch}")
                        else:
                            log_fn("plan_when dropped (bad args)")
                        continue
                    if name == COMBINE:
                        if combos is None:
                            log_fn("combine dropped (no book)")
                            continue
                        row = combos.learn_from_tool(
                            delta.get("arguments") or {},
                            persona=persona or DEFAULT_PERSONA,
                            kit=list(allowed_skills) if allowed_skills is not None else None,
                            catalog=catalog if catalog is not None else load_skills(),
                        )
                        if row:
                            log_fn(
                                f"combine {row.get('id')} name={row.get('name')} "
                                f"steps={'+'.join(row.get('steps') or [])}"
                            )
                            if on_learn is not None:
                                on_learn(row)
                        else:
                            log_fn("combine dropped (bad args)")
                        continue
                    if name == FILES:
                        result = apply_files(delta.get("arguments") or {})
                        if not result.get("ok"):
                            log_fn(f"files dropped ({result.get('error') or 'bad args'})")
                            continue
                        if result.get("op") == "list":
                            listed = ",".join(result.get("files") or []) or "-"
                            log_fn(f"files list {listed}")
                            scene_args = {"scene": "desktop"}
                        else:
                            log_fn(f"files move {result.get('src')} -> {result.get('dest')}")
                            scene_args = {
                                "scene": "desktop",
                                "pose": "grab",
                                "src": result.get("src") or "",
                                "dest": result.get("dest") or "",
                            }
                        payload = bind_tool_call(
                            "scene",
                            scene_args,
                            my_epoch,
                            bus.actor,
                            bus.actor_facing(),
                        )
                        if payload:
                            await bus.send_action(payload)
                            log_fn(f"action scene epoch={my_epoch}")
                        continue
                    arg_sets = [delta.get("arguments") or {}]
                    if name == "cast" and combos is not None:
                        args = dict(arg_sets[0])
                        skill = args.get("skill") or default_skill
                        steps = combos.expand(skill, kit=allowed_skills)
                        arg_sets = []
                        for step in steps:
                            one = dict(args)
                            one["skill"] = step
                            arg_sets.append(one)
                        if len(steps) > 1:
                            log_fn(f"combo {skill} -> {'+'.join(steps)}")
                    for args in arg_sets:
                        payload = bind_tool_call(
                            name,
                            args,
                            my_epoch,
                            bus.actor,
                            bus.actor_facing(),
                            default_skill=default_skill,
                            allowed_skills=allowed_skills,
                        )
                        if payload and fear is not None:
                            kept = fear.filter_action(payload, bus.latest_state)
                            if kept is None:
                                log_fn("fear blocked forward move")
                                continue
                            payload = kept
                        if payload and reach is not None:
                            cat = dict(load_skills())
                            if catalog:
                                cat.update(catalog)
                            if reach.blocks(payload, bus.latest_state, catalog=cat):
                                log_fn("reach blocked doomed cast")
                                line = reach.note_speech()
                                if line:
                                    await bus.send_speech(line, my_epoch)
                                continue
                        if payload:
                            await bus.send_action(payload)
                            log_fn(f"action {payload.get('verb')} epoch={my_epoch}")
                            if charge is not None and charge.note_dodge(payload, bus.latest_state):
                                await bus.send_speech(SCARED, my_epoch)
                                log_fn("charge scared")
        if session is not None:
            await started
            await session.finish()
        if my_epoch == epoch_get() and segment.strip():
            await bus.send_speech(segment, my_epoch)
            segment = ""

    feeder = asyncio.create_task(feed_llm())

    def abort_on_feeder_error(task: asyncio.Task):
        if session is not None and (not task.cancelled()) and task.exception():
            asyncio.get_running_loop().create_task(session.abort())

    feeder.add_done_callback(abort_on_feeder_error)

    try:
        if session is not None:
            await started
            first_audio = True
            async with aclosing(session.audio()) as audio:
                async for pcm in audio:
                    if my_epoch != epoch_get():
                        log_fn("stale")
                        return reply_text
                    if first_audio:
                        log_fn("tts_first")
                        first_audio = False
                    if play_pcm is not None:
                        await play_pcm(pcm)
            await feeder
            if first_audio and reply_text:
                raise RuntimeError("TTS returned no audio")
        else:
            await feeder
    finally:
        for task in (feeder, started):
            if task is not None:
                task.cancel()
        await asyncio.gather(*(t for t in (feeder, started) if t is not None), return_exceptions=True)
        if session is not None:
            await session.abort()

    return reply_text


async def run(args):
    bypass_gateway_proxy()
    need_gateway = not (args.fake_llm and args.no_tts and args.text is not None)
    if need_gateway:
        load_gateway_key()

    url = args.url or f"ws://{args.host}:{args.port}"
    stub_proc = None
    if args.bus == "stdio":
        spawn = stub_cmd() if args.stub else godot_cmd(args.godot)
        bus = Bus("stdio", spawn=spawn, actor=args.actor, persona=args.persona)
    else:
        if args.stub:
            stub_proc = await asyncio.create_subprocess_exec(
                sys.executable,
                str(ROOT / "tools" / "stub_bus.py"),
                "--ws",
                "--host",
                args.host,
                "--port",
                str(args.port),
            )
            await asyncio.sleep(0.15)
        bus = Bus("ws", url=url, actor=args.actor, persona=args.persona)

    combos = ComboBook()
    memory = CompanionMemory()
    script = Script(args.persona)
    script.apply_combos(combos)
    script.apply_memory(memory)

    def persona_tools():
        return tools_for_persona(
            script.persona_id,
            extra_skills=script.skill_ids,
            extra_catalog=script.extra_catalog,
        )

    llm = FakeLlm() if args.fake_llm else Llm(tools=persona_tools())
    epoch = 0
    t0 = time.monotonic()
    mic = None
    tts_voice = None
    stop = asyncio.Event()
    plan = PendingPlan()
    fear = FearGate(args.persona)
    charge = ChargeGate(args.persona)
    reach = ReachGate()
    if not args.no_tts:
        from tts import voice_key_for_persona
        if args.voice:
            tts_voice = (args.stack_cfg.get("tts") or {}).get("voice") or args.voice
        else:
            tts_voice = voice_key_for_persona(args.persona)
        log(f"tts persona={args.persona} voice={tts_voice}")

    def epoch_get():
        return epoch

    def log_fn(msg):
        log(f"[{time.monotonic() - t0:7.2f}s] [e{epoch}] {msg}")

    reply_task: asyncio.Task | None = None

    def drop_plan(reason: str):
        dropped = plan.replace_on_player_order()
        if dropped:
            log_fn(f"plan_when dropped ({reason}) was={dropped.get('event')}")

    def on_learn(row):
        script.learn(row.get("id"), row)
        if not args.fake_llm:
            llm._tools = persona_tools()

    async def flavor_tts(text: str):
        if args.no_tts or not (text or "").strip() or not tts_voice:
            return
        from tts import TtsSession

        session = TtsSession(tts_voice)
        producer = None
        try:
            await session.start()

            async def produce():
                await session.feed(text)
                await session.flush()
                await session.finish()

            producer = asyncio.create_task(produce())
            play_pcm = mic.send if mic is not None else None
            first = True
            async with aclosing(session.audio()) as audio:
                async for pcm in audio:
                    if first:
                        log_fn("tts_first")
                        first = False
                    if play_pcm is not None:
                        await play_pcm(pcm)
            await producer
        except Exception as e:
            log_fn(f"flavor tts: {e}")
        finally:
            if producer is not None:
                producer.cancel()
                await asyncio.gather(producer, return_exceptions=True)
            await session.abort()

    async def react_fear():
        sent = await flinch(bus, fear, epoch_get())
        for item in sent:
            log_fn(f"action {item.get('verb')} epoch={epoch_get()} (fear)")
        log_fn("fear whimper")
        await flavor_tts(WHIMPER)

    async def say_recall(text: str):
        log_fn(f"memory: {text}")
        busy = reply_task is not None and not reply_task.done()
        if args.no_tts or busy:
            await bus.send_speech(text, epoch_get())
            return

        async def one():
            yield text

        play_pcm = mic.send if mic is not None else None
        await play_turn(
            bus,
            one(),
            epoch_get(),
            epoch_get,
            play_pcm,
            True,
            log_fn,
            tts_voice=tts_voice,
            fear=fear,
            charge=charge,
            reach=reach,
        )

    async def on_world_event(payload):
        sent = await fire_world_event(
            bus,
            plan,
            payload if isinstance(payload, dict) else {},
            epoch_get(),
            default_skill=script.default_skill,
            allowed_skills=script.skill_ids,
        )
        for item in sent:
            log_fn(f"action {item.get('verb')} epoch={epoch_get()} (plan_when)")
        if await bark_if_dodge(bus, charge, payload, sent, epoch_get()):
            log_fn("charge scared")
            await flavor_tts(SCARED)
        if fear.observe_world_event(payload):
            log_fn("fear on")
            await react_fear()
        row = await handle_match_event(
            bus,
            memory,
            script,
            payload if isinstance(payload, dict) else {},
            epoch_get(),
            speak=say_recall,
        )
        if row:
            log_fn(f"memory fights={row.get('fights')} bond={row.get('bond')}")

    async def on_state(payload):
        charge.observe_state(payload)
        if fear.observe_state(payload):
            log_fn("fear on (state)")
            await react_fear()
        row = await handle_match_event(
            bus,
            memory,
            script,
            {},
            epoch_get(),
            speak=say_recall,
        )
        if row:
            log_fn(f"memory fights={row.get('fights')} bond={row.get('bond')}")

    bus.on_world_event = on_world_event
    bus.on_state = on_state

    async def reply(my_epoch: int, user_text: str):
        drop_plan("new player order")
        memory.note_order(user_text)
        charge.note_order(user_text)
        charge.observe_state(bus.latest_state)
        fear.observe_state(bus.latest_state)
        if fear.applies() and fear.afraid and is_comfort(user_text):
            sent = await comfort_follow(bus, fear, my_epoch)
            for item in sent:
                log_fn(f"action {item.get('verb')} epoch={my_epoch} (comfort water-1)")
            log_fn(f"me: {BRAVE}")
            script.player_said(user_text, compact_world(bus.latest_state, bus.actor))
            script.me_said(BRAVE)
            await flavor_tts(BRAVE)
            return
        if fear.applies() and fear.afraid:
            await react_fear()
            script.player_said(user_text, compact_world(bus.latest_state, bus.actor))
            script.me_said(WHIMPER)
            log_fn(f"me: {WHIMPER}")
            return
        script.player_said(user_text, compact_world(bus.latest_state, bus.actor))
        stream = llm.stream(script.messages())
        play_pcm = None
        if mic is not None:
            play_pcm = mic.send
        text = await play_turn(
            bus,
            stream,
            my_epoch,
            epoch_get,
            play_pcm,
            use_tts=not args.no_tts,
            log_fn=log_fn,
            default_skill=script.default_skill,
            allowed_skills=script.skill_ids,
            tts_voice=tts_voice,
            plan=plan,
            combos=combos,
            persona=script.persona_id,
            on_learn=on_learn,
            fear=fear,
            charge=charge,
            reach=reach,
        )
        scared_line = charge.pop_line()
        far_line = reach.pop_line()
        if text:
            script.me_said(text)
            log_fn(f"me: {text}")
        if scared_line:
            script.me_said(scared_line)
            await flavor_tts(scared_line)
        if far_line:
            script.me_said(far_line)
            await flavor_tts(far_line)

    def report_reply_error(task: asyncio.Task):
        if task.cancelled():
            return
        error = task.exception()
        if error:
            log_fn(f"reply failed: {error}")

    try:
        await bus.start()
        if args.text is not None:
            epoch += 1
            log_fn(f"text: {args.text}")
            await reply(epoch, args.text)
            return

        from asr import Asr
        from mic import Mic
        from vad import Vad

        from mic import capture_for_vad
        from tts import voice_key_for_persona

        vad, asr = Vad(args.stack_cfg), Asr()
        mic = Mic()
        mic.start()
        in_speech = False
        preroll_n = int(((args.stack_cfg.get("mic") or {}).get("preroll_frames") or PREROLL_FRAMES))
        preroll: deque = deque(maxlen=preroll_n)
        log_fn("mic open, listening")

        async def die_with_game():
            pid = int(getattr(args, "watch_pid", 0) or 0)
            if pid <= 0:
                return
            await watch_pid_until_dead(pid)
            log_fn(f"game pid {pid} gone, closing mic")
            stop.set()

        watcher = asyncio.create_task(die_with_game())

        async def follow_persona():
            nonlocal script, llm, tts_voice
            me = None
            for e in (bus.latest_state or {}).get("entities") or []:
                if e.get("id") == bus.actor and e.get("type") == "creature":
                    me = e
                    break
            pid = str((me or {}).get("persona") or "")
            if not pid or pid == script.persona_id:
                return
            log_fn(f"persona {script.persona_id} -> {pid}")
            script = Script(pid)
            script.apply_combos(combos)
            script.apply_memory(memory)
            fear.set_persona(pid)
            charge.set_persona(pid)
            if not args.fake_llm:
                await llm.aclose()
                llm = Llm(tools=persona_tools())
            if not args.no_tts:
                tts_voice = voice_key_for_persona(pid)

        try:
            async for frame in mic.frames():
                if stop.is_set():
                    break
                await follow_persona()
                row = await handle_match_event(
                    bus,
                    memory,
                    script,
                    {},
                    epoch_get(),
                    speak=say_recall,
                )
                if row:
                    log_fn(f"memory fights={row.get('fights')} bond={row.get('bond')}")
                playing = mic.is_playing()
                gated = capture_for_vad(frame, playing)
                if playing:
                    # TTS on the duplex stream. Do not VAD / barge-in on loudspeaker echo.
                    continue
                for event in vad.feed(gated):
                    if event == "speech_start":
                        in_speech = True
                        epoch += 1
                        log_fn("speech_start")
                        if reply_task and not reply_task.done():
                            reply_task.cancel()
                        mic.stop_playing()
                        await asr.start()
                        for old in preroll:
                            await asr.feed(old)
                        preroll.clear()
                    elif event == "speech_end":
                        in_speech = False
                        log_fn(f"speech_end silence_ms={vad.silence_ms:.0f}")
                        t_asr = time.monotonic()
                        text = await asr.finish()
                        asr_ms = int((time.monotonic() - t_asr) * 1000)
                        log_fn(f"player: {text} asr_ms={asr_ms}")
                        if text:
                            reply_task = asyncio.create_task(reply(epoch, text))
                            reply_task.add_done_callback(report_reply_error)
                if in_speech:
                    await asr.feed(gated)
                else:
                    preroll.append(gated)
        finally:
            watcher.cancel()
            await asyncio.gather(watcher, return_exceptions=True)
    finally:
        if reply_task and not reply_task.done():
            reply_task.cancel()
            await asyncio.gather(reply_task, return_exceptions=True)
        if mic is not None:
            mic.close()
        await llm.aclose()
        await bus.close()
        if stub_proc is not None and stub_proc.returncode is None:
            stub_proc.kill()
            await stub_proc.wait()


def main(argv=None):
    args = parse_args(argv)
    try:
        asyncio.run(run(args))
    except KeyboardInterrupt:
        log("interrupt")


if __name__ == "__main__":
    main()
