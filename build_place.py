"""Build BigmanGameNight.rbxlx from ./src (Rojo-style naming, no Rojo needed).

    py build_place.py            -> writes BigmanGameNight.rbxlx next to this file

Mapping:  X.server.lua -> Script, X.client.lua -> LocalScript, X.lua -> ModuleScript,
folders -> Folder. Top-level folders under src/ are services; StarterPlayer/
StarterPlayerScripts maps to the real StarterPlayerScripts container.
"""
from __future__ import annotations

import itertools
import sys
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
OUT = ROOT / "BigmanGameNight.rbxlx"

SERVICES = {"ReplicatedStorage", "ServerScriptService", "StarterPlayer", "Workspace", "Lighting"}
CONTAINER_CLASSES = {"StarterPlayerScripts": "StarterPlayerScripts", "StarterCharacterScripts": "StarterCharacterScripts"}

_ref = itertools.count(1)


def ref() -> str:
    return f"RBX{next(_ref):08X}"


def cdata(text: str) -> str:
    return "<![CDATA[" + text.replace("]]>", "]]]]><![CDATA[>") + "]]>"


def script_item(path: Path) -> str:
    name = path.name
    if name.endswith(".server.lua"):
        cls, inst = "Script", name[: -len(".server.lua")]
    elif name.endswith(".client.lua"):
        cls, inst = "LocalScript", name[: -len(".client.lua")]
    else:
        cls, inst = "ModuleScript", name[: -len(".lua")]
    source = path.read_text(encoding="utf-8")
    if source.startswith("\ufeff"):
        source = source[1:]
    return (
        f'<Item class="{cls}" referent="{ref()}"><Properties>'
        f'<string name="Name">{escape(inst)}</string>'
        f'<ProtectedString name="Source">{cdata(source)}</ProtectedString>'
        f"</Properties></Item>"
    )


def folder_item(path: Path, cls: str = "Folder") -> str:
    children = "".join(children_of(path))
    return (
        f'<Item class="{cls}" referent="{ref()}"><Properties>'
        f'<string name="Name">{escape(path.name)}</string>'
        f"</Properties>{children}</Item>"
    )


def children_of(path: Path):
    for child in sorted(path.iterdir(), key=lambda p: p.name.lower()):
        if child.is_dir():
            yield folder_item(child, CONTAINER_CLASSES.get(child.name, "Folder"))
        elif child.suffix == ".lua":
            yield script_item(child)


def service_item(path: Path) -> str:
    extra = ""
    if path.name == "Workspace":
        extra = '<bool name="StreamingEnabled">false</bool>'
    children = "".join(children_of(path))
    return (
        f'<Item class="{path.name}" referent="{ref()}"><Properties>'
        f'<string name="Name">{path.name}</string>{extra}'
        f"</Properties>{children}</Item>"
    )


def main() -> int:
    if not SRC.is_dir():
        print("src/ not found", file=sys.stderr)
        return 1
    items = []
    seen = set()
    for child in sorted(SRC.iterdir()):
        if child.is_dir():
            if child.name not in SERVICES:
                print(f"skipping unknown top-level folder {child.name}", file=sys.stderr)
                continue
            items.append(service_item(child))
            seen.add(child.name)
    if "Workspace" not in seen:
        # Turn streaming off so every client sees the whole arena it is sent to.
        items.append(
            f'<Item class="Workspace" referent="{ref()}"><Properties>'
            '<string name="Name">Workspace</string><bool name="StreamingEnabled">false</bool>'
            "</Properties></Item>"
        )
    # Use the modern chat (fixes "legacy chat system is being deprecated").
    # ChatVersion enum: 0 = LegacyChatService, 1 = TextChatService.
    items.append(
        f'<Item class="TextChatService" referent="{ref()}"><Properties>'
        '<string name="Name">TextChatService</string><token name="ChatVersion">1</token>'
        "</Properties></Item>"
    )
    xml = (
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">'
        + "<External>null</External><External>nil</External>"
        + "".join(items)
        + "</roblox>"
    )
    OUT.write_text(xml, encoding="utf-8")
    count = sum(1 for _ in SRC.rglob("*.lua"))
    print(f"wrote {OUT.name}: {count} scripts, {OUT.stat().st_size // 1024} KB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
