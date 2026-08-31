# voice-arena visual design

Locked art direction: **硬边像素 (crisp pixel-art)**.
Hero: fire-fox 精灵 (cream chest, ember-orange fur, flame-tipped tail, amber eyes).
Enemy: ice-wolf. Flagship skill: chunky pixel fireball.
Scale rule for v1: in-arena creatures ~48-64px on a 1280x720 arena (creatures small, arena large).

These are concept references, not final game textures.
The raw files carry `.png` names but are JPEG bytes (the image model returned JPEG); the `keyed/` cutouts are the magenta-keyed versions.
Production must redraw on a locked 48x48 or 64x64 grid with true PNG alpha before anything lands in `game/`.

## Style exploration (round 1)

Same fire-fox drawn four ways so the pick was about drawing language, not character design.

| Style | File |
| --- | --- |
| 硬边像素 (chosen) | `concept-art/raw/opt-b-pixel-v2.png` |
| 豆荚Q版 chibi | `concept-art/raw/opt-a-chibi-v2.png` |
| 赛璐璐 cel | `concept-art/raw/opt-c-cel-v2.png` |
| 水墨国风 ink | `concept-art/raw/opt-d-ink-v2.png` |

## Pixel set (chosen direction)

### Hero states

| State | Raw | Keyed cutout |
| --- | --- | --- |
| 待机 idle | `concept-art/raw/opt-b-pixel-v2.png` | `concept-art/keyed/pixel-idle.png` |
| 蓄力 charge | `concept-art/raw/pixel-charge.png` | `concept-art/keyed/pixel-charge.png` |
| 施法 cast | `concept-art/raw/pixel-cast.png` | `concept-art/keyed/pixel-cast.png` |
| 咬文件 grab | | `concept-art/keyed/pixel-fox-grab-00.png`, `pixel-fox-grab-01.png` |
| 倒下 downed | `concept-art/raw/pixel-down.png` | `concept-art/keyed/pixel-down.png` |

### Faces (creature talks back)

| Face | Raw |
| --- | --- |
| 说话 talking | `concept-art/raw/pixel-talk.png` |
| 得意 smug | `concept-art/raw/pixel-smug.png` |

### Projectile, enemy, arena

| Asset | Raw / cutout |
| --- | --- |
| 火球 fireball | `concept-art/raw/pixel-fireball.png` |
| 敌方冰狼 ice-wolf | `concept-art/raw/pixel-enemy.png` |
| 竞技场 arena (old courtyard, fallback) | `concept-art/raw/pixel-arena.png` |
| Battlefield mock (large) | `concept-art/keyed/pixel-battlefield.png` |
| Battlefield mock (per scale note) | `concept-art/keyed/pixel-battlefield-small.jpg` |
| Locked v1 floor (F 3/4 bowl) | `arena/layout-f-bowl.jpg` |
| Desk-pet room (cave overlay) | `desktop/desk.jpg` |
| F bowl overlay / scale | `arena/layout-f-bowl-overlay.jpg`, `arena/layout-f-bowl-scale.jpg` |
| Title poster (Hey Kitsu!) | `boot/hey-kitsu.jpg` |
| Select portraits | `select/fox-idle.png`, `owl-idle.png`, `weasel-idle.png` |

## Still needed for production

- v1 walk/idle cycles and contact shadow: `docs/design/locomotion.md`.
- 休息 / 硬直 dedicated frames, plus 8-direction sheets.
- A single locked pixel grid (concept gens are "pixel-look", not one clean sheet).
- Clean PNG alpha, no magenta fringe.
