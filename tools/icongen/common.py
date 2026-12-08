"""Shared paths and small parsers for the default-icon tools (docs/icon-gen/plan.md).

Standard library only, so the list and prompt steps run before the venv exists.
Outputs live outside the repository, under ICONGEN_HOME (default J:\\AITools\\icon-gen).
"""
import json
import os
import pathlib
import re
import zlib

REPO = pathlib.Path(__file__).resolve().parents[2]
HOME = pathlib.Path(os.environ.get("ICONGEN_HOME", r"J:\AITools\icon-gen"))
SERVER = pathlib.Path(os.environ.get("XIF_SERVER", r"D:\XIForeverOffline\server"))
ASHITA = pathlib.Path(os.environ.get("XIF_ASHITA", r"D:\XIForeverOffline\Ashita"))
EXPORT = ASHITA / "config" / "addons" / "xihq" / "actions.json"
STYLE_GUIDE = REPO / "docs" / "icon-gen" / "style-guide.md"
ACTIONS_CSV = HOME / "actions.csv"

ELEMENTS = ["Fire", "Ice", "Wind", "Earth", "Thunder", "Water", "Light", "Dark"]
JOBS = ["WAR", "MNK", "WHM", "BLM", "RDM", "THF", "PLD", "DRK", "BST", "BRD", "RNG", "SAM", "NIN", "DRG",
        "SMN", "BLU", "COR", "PUP", "DNC", "SCH", "GEO", "RUN"]
# what the server has turned on (settings ENABLE_COP/ROTZ/TOAU = 1); content_tag NULL is the base game
ERA_TAGS = {"NULL", "COP", "ROTZ", "TOAU"}

CSV_FIELDS = ["key", "kind", "id", "name", "family", "tier", "tiers", "category", "element", "accent", "jobs",
              "level", "era", "hotbar", "desc", "motif", "subject", "motion", "cue"]


def seed(key: str, style_version: str, round_: int) -> int:
    """The seed of one action's batch: the same key, style and round always give the same pictures."""
    return zlib.crc32(f"{key}|{style_version}|{round_}".encode("utf-8")) & 0x7FFFFFFF


# ---------------------------------------------------------------- the server's SQL dumps

BS = chr(92)


def sql_rows(path: pathlib.Path, table: str):
    """Each INSERT's values as a list of strings (quotes kept on strings)."""
    text = path.read_text("utf-8", "replace")
    # at the start of a line: commented-out rows ("-- INSERT ...") are not the server's data
    for m in re.finditer(r"^INSERT INTO `%s` VALUES \((.*?)\);\s*$" % re.escape(table), text, re.M):
        yield split_values(m.group(1))


def split_values(v: str):
    out, cur, quoted, i = [], "", False, 0
    while i < len(v):
        c = v[i]
        if quoted:
            if c == BS:
                cur += v[i:i + 2]
                i += 2
                continue
            if c == "'":
                quoted = False
            cur += c
        elif c == "'":
            quoted = True
            cur += c
        elif c == ",":
            out.append(cur)
            cur = ""
        else:
            cur += c
        i += 1
    out.append(cur)
    return out


def unquote(s: str) -> str:
    s = s.strip()
    if s.startswith("'") and s.endswith("'"):
        s = s[1:-1]
    return s.replace(BS + "'", "'")


def sql_binary(s: str):
    """A binary(N) literal as its bytes: 0x0001FF or a quoted string with escapes."""
    s = s.strip()
    if s[:2].lower() == "0x":
        return list(bytes.fromhex(s[2:]))
    s = unquote(s)
    out, i = [], 0
    while i < len(s):
        if s[i] == BS and i + 1 < len(s):
            n = s[i + 1]
            out.append({"0": 0, "n": 10, "r": 13, "t": 9, "Z": 26}.get(n, ord(n)))
            i += 2
        else:
            out.append(ord(s[i]))
            i += 1
    return out


def title_name(snake: str) -> str:
    """'cure_ii' -> 'Cure II' (the server's names; the client's are better and win when the export is there)."""
    roman = {"ii", "iii", "iv", "v", "vi"}
    return " ".join(w.upper() if w in roman else w.capitalize() for w in snake.split("_"))


# ---------------------------------------------------------------- a small YAML subset (the style guide's appendix)

def _scalar(s: str):
    s = s.strip()
    if s == "" or s in ("~", "null"):
        return None
    if s[0] == '"' and s[-1] == '"' and len(s) > 1:
        try:
            return json.loads(s)
        except ValueError:
            return s[1:-1]
    if s[0] == "'" and s[-1] == "'" and len(s) > 1:
        return s[1:-1].replace("''", "'")
    if s.startswith("[") and s.endswith("]"):
        inner = s[1:-1].strip()
        return [_scalar(p) for p in _split_inline(inner)] if inner else []
    if s.startswith("{") and s.endswith("}"):
        inner = s[1:-1].strip()
        out = {}
        for p in _split_inline(inner):
            k, _, v = p.partition(":")
            out[_scalar(k)] = _scalar(v)
        return out
    if s.lower() in ("true", "yes"):
        return True
    if s.lower() in ("false", "no"):
        return False
    try:
        return int(s, 0) if re.fullmatch(r"[-+]?(0x[0-9a-fA-F]+|\d+)", s) else float(s)
    except ValueError:
        return s


def _split_inline(s: str):
    parts, depth, cur, q = [], 0, "", None
    for c in s:
        if q:
            cur += c
            if c == q:
                q = None
        elif c in "'\"":
            q = c
            cur += c
        elif c in "[{":
            depth += 1
            cur += c
        elif c in "]}":
            depth -= 1
            cur += c
        elif c == "," and depth == 0:
            parts.append(cur.strip())
            cur = ""
        else:
            cur += c
    if cur.strip():
        parts.append(cur.strip())
    return parts


def _depth(s: str) -> int:
    d, q = 0, None
    for c in s:
        if q:
            if c == q:
                q = None
        elif c in "'\"":
            q = c
        elif c in "[{":
            d += 1
        elif c in "]}":
            d -= 1
    return d


def _strip_comment(line: str) -> str:
    q = None
    for i, c in enumerate(line):
        if q:
            if c == q:
                q = None
        elif c in "'\"":
            q = c
        elif c == "#" and (i == 0 or line[i - 1] in " \t"):
            return line[:i].rstrip()
    return line.rstrip()


def yaml_lite(text: str):
    """Block maps, block lists and inline [..]/{..}; enough for the style guide's icon_style block."""
    lines, pending = [], None
    for raw in text.splitlines():
        line = _strip_comment(raw)
        if not line.strip():
            continue
        if pending is not None:   # an inline [..] or {..} carried over from the line before
            pending = (pending[0], pending[1] + " " + line.strip())
        else:
            pending = (len(line) - len(line.lstrip(" ")), line.strip())
        if _depth(pending[1]) <= 0:
            lines.append(pending)
            pending = None
    if pending is not None:
        lines.append(pending)

    def block(i, indent):
        if i < len(lines) and lines[i][1].startswith("- "):
            out = []
            while i < len(lines) and lines[i][0] == indent and lines[i][1].startswith("- "):
                item = lines[i][1][2:]
                if ":" in item and not item.startswith(("[", "{", "'", '"')) and re.match(r"^[\w .-]+:\s", item + " "):
                    # a map inside a list item: treat the item's own line as its first key
                    lines[i] = (indent + 2, item)
                    val, i = block(i, indent + 2)
                    out.append(val)
                else:
                    out.append(_scalar(item))
                    i += 1
            return out, i
        out = {}
        while i < len(lines) and lines[i][0] == indent:
            key, _, rest = lines[i][1].partition(":")
            key = _scalar(key)
            i += 1
            if rest.strip():
                out[key] = _scalar(rest)
            elif i < len(lines) and lines[i][0] > indent:
                out[key], i = block(i, lines[i][0])
            else:
                out[key] = None
        return out, i

    if not lines:
        return {}
    val, _ = block(0, lines[0][0])
    return val


def style(path: pathlib.Path = STYLE_GUIDE) -> dict:
    """The style guide's machine-readable appendix (its ```yaml block that starts with icon_style:)."""
    text = path.read_text("utf-8")
    for m in re.finditer(r"```ya?ml\s*\n(.*?)```", text, re.S):
        body = m.group(1)
        if re.search(r"^\s*icon_style\s*:", body, re.M):
            data = yaml_lite(body)
            return data.get("icon_style", data)
    raise SystemExit(f"No ```yaml icon_style block in {path}")


def read_json(path: pathlib.Path):
    return json.loads(path.read_text("utf-8"))
