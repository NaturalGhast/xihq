# icongen: XI:HQ's default action icons

Scripts for the overnight icon run in [docs/icon-gen/plan.md](../../docs/icon-gen/plan.md). They make nothing
that ships until `publish.py`; every output goes under `ICONGEN_HOME` (default `J:\AITools\icon-gen`), never
into the repository. Nothing here downloads anything.

| Script | Needs | Does |
| --- | --- | --- |
| `common.py` | stdlib | paths, seeds, SQL and style-guide parsing |
| `build_actions.py` | stdlib | `actions.csv` from `/xihq export actions` and the server's data |
| `motifs.py` | stdlib | family chunks for drafting, merge, lint |
| `prompts.py` | stdlib | builds prompts from the style guide; `prompts.py ma:1` prints one |
| `a11y.py palette` | stdlib | element accents under colour blindness and in greyscale |
| `run.py` | ComfyUI in `J:\AITools` | the night's job; `--dry-run` prints prompts and seeds only |
| `score.py` | venv | readability at 40 px; SigLIP and the XIV check are stubs until approved |
| `finish.py` | venv (Pillow) | crop, 128 px, frame, gloss, JPG |
| `review.py` | stdlib | the contact sheet on 127.0.0.1:8765 |
| `publish.py` | stdlib | icons, `index.lua` and `manifest.json` into `addon\xihq\icons` |
| `workflow_qwen.json` | | the ComfyUI API workflow (Qwen-Image + Lightning 8-step) |

Prep, in order:

1. In game, once: `/xihq export actions` (writes `Ashita\config\addons\xihq\actions.json`).
2. `python tools\icongen\build_actions.py`
3. `python tools\icongen\motifs.py chunks`, then a session drafts each chunk from `motifs\BRIEF.md` into
   `motifs\done\`, then `python tools\icongen\motifs.py merge` and `python tools\icongen\motifs.py check`.
4. `python tools\icongen\run.py --dry-run --pilot` to read the pilot's prompts before anything is generated.

Environment: `ICONGEN_HOME`, `XIF_SERVER` (default `D:\XIForeverOffline\server`), `XIF_ASHITA`
(default `D:\XIForeverOffline\Ashita`).
