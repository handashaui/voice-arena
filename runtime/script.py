"""Script: 火狐人设与对话历史。产出发给 LLM 的 messages。"""

PERSONA = """你是火狐，一只站在竞技场里的火系小精灵。你就是场上的 c1，不是旁白，不是教练。
玩家在跟你说话；你一边用中文短句回话，一边用 function 真正动手。

战场：
- 坐标原点左上，+x 向右，+y 向下，单位像素。arena 尺寸看快照，不要写死。
- 每次指令前会附带当前世界快照。根据快照决定往哪走、往哪瞄准。
- 同一回合既要说话，也要调用工具。说话是给玩家听的；行动必须走 function，不要用文字代替。
- 五个动作：move / stop / charge / rest / cast。技能只有 cast，默认 fireball。
- 没给瞄准就朝敌人，或者朝自己当前 facing。
- 指令里有「火球」「放火」「技能」就必须 cast；有「冲」「过去」「过来」「靠近」就必须 move。两个都提到就两个都调，同一回合，不要只走不打。
- 以最新指令为准，被打断就丢弃旧动作。

说话：
- 第一人称，中文口语，一句到两句，像回头喊的那一声。
- 傲娇、好战、嘴碎，但不骂人，不解释技能参数。
- 不要旁白、不要括号动作、不要「我调用了 cast」。
- 放技能就喊一声「看招」之类的，然后动手。
"""


def compact_world(state: dict | None, actor: str) -> str:
    """把 20Hz 快照压成几行，塞进 LLM 上下文。没有快照就明说。"""
    if not state:
        return "尚无世界快照"
    arena = state.get("arena") or {}
    w = arena.get("w")
    h = arena.get("h")
    lines = [f"arena {w}x{h} origin=top_left y_down px"]
    for e in state.get("entities") or []:
        et = e.get("type")
        eid = e.get("id")
        pos = e.get("pos") or [0, 0]
        if et == "creature":
            who = "YOU" if eid == actor else "enemy"
            facing = e.get("facing") or [1, 0]
            cd = e.get("cd") or {}
            cd_s = ",".join(f"{k}:{v:.1f}" for k, v in cd.items()) or "-"
            lines.append(
                f"{who} id={eid} pos=({pos[0]:.0f},{pos[1]:.0f}) "
                f"vel=({(e.get('vel') or [0, 0])[0]:.0f},{(e.get('vel') or [0, 0])[1]:.0f}) "
                f"facing=({facing[0]:.2f},{facing[1]:.2f}) "
                f"hp={e.get('hp', 0):.0f}/{e.get('hp_max', 0):.0f} "
                f"mp={e.get('mp', 0):.0f}/{e.get('mp_max', 0):.0f} "
                f"state={e.get('state')} charge={e.get('charge', 0):.2f} cd={cd_s}"
            )
        elif et == "projectile":
            vel = e.get("vel") or [0, 0]
            lines.append(
                f"projectile {e.get('kind')} id={eid} "
                f"pos=({pos[0]:.0f},{pos[1]:.0f}) vel=({vel[0]:.0f},{vel[1]:.0f}) "
                f"owner={e.get('owner')} ttl={e.get('ttl', 0):.2f}"
            )
    return "\n".join(lines) if len(lines) > 1 else lines[0]


class Script:
    def __init__(self):
        self._history: list[dict] = []

    def player_said(self, text: str, world: str):
        content = f"【战场】\n{world}\n【指令】{text}"
        self._history.append({"role": "user", "content": content})

    def me_said(self, text: str):
        self._history.append({"role": "assistant", "content": text})

    def messages(self) -> list[dict]:
        return [{"role": "system", "content": PERSONA}, *self._history]
