"""Persona library + dialogue history. Produces messages for the LLM."""

from __future__ import annotations

import copy
import json
from pathlib import Path

CONTRACTS = Path(__file__).resolve().parents[1] / "contracts"
DEFAULT_PERSONA = "fox"
_CAST_HINT = (
    "无形容词时用目录默认；玩家说「全力」「大的」「全力一击」时提高 speed、damage、radius，"
    "并提高 windup（出手更慢）。怎么用技能由玩家说，不要自己编连招。"
)
_CHARGE_HINT = (
    "只有目录 min_charge>0 的技能（如龙卷风）需要先蓄力，不够会 insufficient_charge。"
    "火球术可以直接 cast，蓄力只加成伤害。"
)

_BATTLEFIELD = """战场：
- 坐标原点左上，+x 向右，+y 向下，单位像素。arena 尺寸看快照，不要写死。
- 每次指令前会附带当前世界快照。有行动时根据快照决定往哪走、往哪瞄准。
- 战斗动作：move / stop / charge / rest / cast / interact。技能只有 cast。道具互动只有 interact（target 是 objects[] 的 id；intent 是 smash/drink/look/comfort 这类字符串，不要另开工具）。
- 延迟指令用 plan_when（控制器只挂一条待执行计划，不是新的战斗动词，不要拆 wait/dodge）。玩家说「等某个时机再动手」才调用。
- 玩家说把两个会的技能合成自己的招才调用 combine（控制器写入本地目录行，不是新的战斗动词）。a/b 是目录 id（火球=fireball，铁抓=iron_claw）。可选 name（「我的招」）。合成后 kit 会多一个新 id，之后用 cast 那个 id。不要自己编组合，也不要连放两次源技能来假装合成。
- 桌面宠物：随时聊天或下令。回桌面/去桌上用 scene=desktop；回洞穴/去打架用 scene=cave。不要自己 scene。
- 搬文件、咬走文件用 files（控制器只动沙盒 data/desktop；相对路径不会逃出。玩家说出绝对路径才跟到沙盒外）。口头「把 notes 咬到 outbox」：op=move src=notes.txt dest=outbox。口头「桌上有什么」：op=list。不要自己 files。不是战斗动词。
- 「等它冲过来你就闪开，让它撞石头」：plan_when event=boss_charges，actions 里放躲开冲线的 move（短步 dx,dy，离开冲线，让对方去撞掩体）。
- 岩龟冲过来你躲开时，控制器会说「好怕……」，你不要再解释一遍。还是 move，不是火盾怕火，也不是新动词。
- 火球术超出愿意出手距离时，控制器会说「太远了，打不了」并且不会 cast。先靠近再打。不要自己编解释，不要加 range 动词。
- 「等它走到石笋下再打石笋」：plan_when event=boss_under_stalactite，actions 里 interact target=stalactite-1 intent=smash。没说「等」或它已经在下面：直接 interact。
- 「等它硬直再打」：plan_when event=boss_stunned。
- 只挂一条。新的 plan_when 覆盖旧的。玩家下一句新指令会取消还没触发的计划。事件一直不来就一直等，没有超时。
- 世界事件走 world_event，不要从聊天里猜。事件到了由控制器立刻执行，不要再问模型。
- 你现在会的技能：{skills}。不会的技能不要 cast。
- 没给瞄准就朝敌人，或者朝自己当前 facing。
- move 的 dx,dy 是短步（约 140px）就停。不要为了「往左」把 x 写成 0，也不要沿 dy=-1 一直走到北墙。
- 「跳 / 往上」用 dx=0, dy=-1：会 hop，最高 120px。不要用 y=0 的点。
- 「冲向敌人」才用 x,y 目标点，点在敌人附近，不要点在墙上。
- 以最新指令为准，被打断就丢弃旧动作。
{hint}
待命（v1 默认听令，不要自己开战）：
- 没有玩家指令时保持 idle：不要自己 move，不要自己 cast，不要自己 charge/rest，不要自己 interact，不要自己 plan_when，不要自己 combine，不要自己 scene，不要自己 files。
- 玩家只是聊天、打招呼、夸你、没点名行动时：最多回一句很短的，不要动手，不要解说战场。
- 不要长篇自言自语，不要旁白，不要括号动作，不要说「我调用了 cast」。
- 只有最新一句里明确要走/停/蓄力/休息/放技能/碰道具/等到某时机再行动/把技能合成自己的招/回桌面或回洞穴/搬文件或咬走文件时才调用对应工具。说话给玩家听；行动必须走 function。
- 指令提到技能或「放技能」才 cast；提到「冲」「过去」「过来」「靠近」才 move。两个都提到就两个都调。没下令就等。
"""


def load_json(name: str):
    return json.loads((CONTRACTS / name).read_text(encoding="utf-8"))


def load_personas() -> dict:
    return load_json("personas.json")


def load_skills() -> dict:
    return load_json("skills.json")


def load_tools() -> list:
    return load_json("tools.json")


def persona_ids() -> list[str]:
    return list(load_personas().keys())


def get_persona(persona_id: str) -> dict:
    rows = load_personas()
    if persona_id not in rows:
        raise KeyError(persona_id)
    row = rows[persona_id]
    if not isinstance(row, dict):
        raise KeyError(persona_id)
    return row


def _kit_hint(ids: list[str], catalog: dict) -> str:
    parts = [_CAST_HINT]
    if any(float((catalog.get(s) or {}).get("min_charge") or 0) > 0 for s in ids):
        parts.insert(0, _CHARGE_HINT)
    return "".join(parts)


def skill_label(skill_id: str, catalog: dict | None = None) -> str:
    catalog = catalog if catalog is not None else load_skills()
    row = catalog.get(skill_id) or {}
    name = row.get("name") or skill_id
    return f"{skill_id} {name}" if name != skill_id else skill_id


def _short_name(skill_id: str, catalog: dict) -> str:
    row = catalog.get(skill_id) or {}
    return str(row.get("name") or skill_id)


def compose_system(row: dict, catalog: dict | None = None, skill_ids: list[str] | None = None) -> str:
    catalog = catalog if catalog is not None else load_skills()
    ids = [str(s) for s in (skill_ids if skill_ids is not None else (row.get("skills") or []))]
    labels = "、".join(skill_label(s, catalog) for s in ids) or "(无)"
    hint = _kit_hint(ids, catalog)
    hint_block = f"- {hint}\n" if hint else ""
    persona = str(row.get("persona") or "").strip()
    return f"{persona}\n\n{_BATTLEFIELD.format(skills=labels, hint=hint_block).rstrip()}\n"


def tools_for_persona(
    persona_id: str,
    extra_skills: list[str] | tuple[str, ...] | None = None,
    extra_catalog: dict | None = None,
) -> list:
    """Combat verbs plus `interact`, `scene`, and controller-only `plan_when` / `combine` / `files`.

    `cast` advertises this persona's skill ids plus any player-owned combo ids.
    """
    row = get_persona(persona_id)
    catalog = dict(load_skills())
    if extra_catalog:
        catalog.update(extra_catalog)
    ids = [str(s) for s in (row.get("skills") or [])]
    for sid in extra_skills or []:
        sid = str(sid)
        if sid and sid not in ids:
            ids.append(sid)
    labels = "、".join(skill_label(s, catalog) for s in ids) or persona_id
    tools = copy.deepcopy(load_tools())
    hint = _kit_hint(ids, catalog)
    desc = (
        f"释放技能。你只会：{labels}。skill 必须是这些 id 之一。"
        "用 dx,dy 瞄准方向，或用 tx,ty 瞄准点。没给瞄准则朝当前 facing。"
    )
    if hint:
        desc += hint
    if "fireball" in ids:
        desc += "火球术超过愿意出手距离时不要 cast，控制器会说「太远了，打不了」。不要加 range 动词。"
    for t in tools:
        fn = t.get("function") or {}
        fname = fn.get("name")
        if fname == "cast":
            fn["description"] = desc
            props = (fn.get("parameters") or {}).get("properties") or {}
            if "skill" in props:
                props["skill"]["description"] = f"技能 id，必须是：{', '.join(ids)}"
                if ids:
                    props["skill"]["enum"] = ids
        elif fname == "combine":
            ex_a = ids[0] if ids else "fireball"
            ex_b = ids[1] if len(ids) > 1 else "iron_claw"
            fn["description"] = (
                f"把两个已会的技能合成玩家自己的一招并记住。你现在会：{labels}。"
                f"a/b 必须是这些 id（或其中文名）。口头「把{_short_name(ex_a, catalog)}和{_short_name(ex_b, catalog)}合成我的招」："
                f"a={ex_a}，b={ex_b}，name=我的招。"
                "合成后 kit 多一个新 id，之后用 cast 那个 id，不要连放两次源技能来假装合成。"
                "不要自己编组合。不是新的战斗动词。"
            )
    return tools


def incoming_warning(me: dict, proj: dict) -> str:
    """One line if a projectile is heading toward me."""
    mpos = me.get("pos") or [0, 0]
    ppos = proj.get("pos") or [0, 0]
    vel = proj.get("vel") or [0, 0]
    relx = float(mpos[0]) - float(ppos[0])
    rely = float(mpos[1]) - float(ppos[1])
    vx, vy = float(vel[0]), float(vel[1])
    speed2 = vx * vx + vy * vy
    if speed2 <= 1.0:
        return ""
    t = (relx * vx + rely * vy) / speed2
    if t < 0 or t > 2.5:
        return ""
    closest_x = float(ppos[0]) + vx * t
    closest_y = float(ppos[1]) + vy * t
    dist = ((closest_x - float(mpos[0])) ** 2 + (closest_y - float(mpos[1])) ** 2) ** 0.5
    rad = float(proj.get("radius") or 12) + 28
    if dist > rad + 40:
        return ""
    return (
        f"INCOMING {proj.get('kind')} hits YOU in {t:.2f}s "
        f"(sidestep perpendicular, do not walk into the wall)"
    )


def compact_world(state: dict | None, actor: str) -> str:
    """把 20Hz 快照压成几行，塞进 LLM 上下文。没有快照就明说。"""
    if not state:
        return "尚无世界快照"
    arena = state.get("arena") or {}
    w = arena.get("w")
    h = arena.get("h")
    scene = state.get("scene") or "cave"
    lines = [f"arena {w}x{h} origin=top_left y_down px scene={scene}"]
    ents = state.get("entities") or []
    me_row = next((c for c in ents if c.get("id") == actor and c.get("type") == "creature"), None)
    for e in ents:
        et = e.get("type")
        eid = e.get("id")
        pos = e.get("pos") or [0, 0]
        if et == "creature":
            who = "YOU" if eid == actor else "enemy"
            facing = e.get("facing") or [1, 0]
            cd = e.get("cd") or {}
            cd_s = ",".join(f"{k}:{v:.1f}" for k, v in cd.items()) or "-"
            extra = ""
            if e.get("persona"):
                extra += f" persona={e.get('persona')}"
            if e.get("fly") is not None:
                extra += f" fly={str(bool(e.get('fly'))).lower()}"
            if e.get("jump") is not None:
                extra += f" jump={str(bool(e.get('jump'))).lower()}"
            lines.append(
                f"{who} id={eid} pos=({pos[0]:.0f},{pos[1]:.0f}) "
                f"vel=({(e.get('vel') or [0, 0])[0]:.0f},{(e.get('vel') or [0, 0])[1]:.0f}) "
                f"facing=({facing[0]:.2f},{facing[1]:.2f}) "
                f"hp={e.get('hp', 0):.0f}/{e.get('hp_max', 0):.0f} "
                f"mp={e.get('mp', 0):.0f}/{e.get('mp_max', 0):.0f} "
                f"state={e.get('state')} charge={e.get('charge', 0):.2f} cd={cd_s}{extra}"
            )
        elif et == "projectile":
            vel = e.get("vel") or [0, 0]
            lines.append(
                f"projectile {e.get('kind')} id={eid} "
                f"pos=({pos[0]:.0f},{pos[1]:.0f}) vel=({vel[0]:.0f},{vel[1]:.0f}) "
                f"owner={e.get('owner')} ttl={e.get('ttl', 0):.2f}"
            )
            if me_row and e.get("owner") != actor:
                warn = incoming_warning(me_row, e)
                if warn:
                    lines.append(warn)
    for o in state.get("objects") or []:
        if o.get("visible") is False:
            continue
        pos = o.get("pos") or [0, 0]
        extra = ""
        if o.get("state"):
            extra += f" state={o.get('state')}"
        if o.get("radius") is not None:
            extra += f" radius={float(o.get('radius')):.0f}"
        lines.append(
            f"object id={o.get('id')} kind={o.get('kind')} "
            f"pos=({float(pos[0]):.0f},{float(pos[1]):.0f}){extra}"
        )
    return "\n".join(lines) if len(lines) > 1 else lines[0]


class Script:
    def __init__(self, persona_id: str = DEFAULT_PERSONA):
        self.persona_id = persona_id or DEFAULT_PERSONA
        try:
            self.row = get_persona(self.persona_id)
        except KeyError as e:
            raise SystemExit(f"unknown persona {self.persona_id}") from e
        self.skill_ids = [str(s) for s in (self.row.get("skills") or [])]
        self.default_skill = self.skill_ids[0] if self.skill_ids else "fireball"
        self.extra_catalog: dict = {}
        self.memory_block = ""
        self.system = self._compose()
        self._history: list[dict] = []

    def _compose(self) -> str:
        catalog = load_skills()
        catalog.update(self.extra_catalog)
        body = compose_system(self.row, catalog, skill_ids=self.skill_ids)
        block = (self.memory_block or "").strip()
        if block:
            return f"{body.rstrip()}\n\n{block}\n"
        return body

    def learn(self, skill_id: str, row: dict | None = None):
        sid = str(skill_id or "")
        if not sid:
            return
        if row:
            self.extra_catalog[sid] = row
        if sid not in self.skill_ids:
            self.skill_ids.append(sid)
        self.system = self._compose()

    def apply_combos(self, book) -> None:
        persona = self.persona_id
        for row in book.for_persona(persona):
            self.learn(row.get("id"), row)

    def apply_memory(self, book) -> None:
        """Inject the durable 羁绊 block. Empty book / no fights → no extra text."""
        self.memory_block = book.prompt_block(self.persona_id) if book is not None else ""
        self.system = self._compose()

    def player_said(self, text: str, world: str):
        content = f"【战场】\n{world}\n【指令】{text}"
        self._history.append({"role": "user", "content": content})

    def me_said(self, text: str):
        self._history.append({"role": "assistant", "content": text})

    def messages(self) -> list[dict]:
        return [{"role": "system", "content": self.system}, *self._history]
