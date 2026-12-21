#!/usr/bin/env python3
import json, pathlib, re, shutil, sys

HERE = pathlib.Path(__file__).resolve().parent
SCREENS = {
    "chatlist.list": "packages/ChatListUI/Sources/ChatListUI/Loom",
    "settings.root": "packages/SettingsUI/Sources/SettingsUI/Loom",
    "peer.info.page": "packages/PeerInfoUI/Sources/PeerInfoUI/Loom",
    "chat.history.list.drawn": "packages/ChatUI/Sources/ChatUI/Loom",
}
RESOURCES = "packages/LoomTelegram/Sources/LoomTelegram/Resources"
APPEARANCE = "packages/TelegramTheme/Sources/TelegramTheme/Appearance.swift"
HOOKS = "packages/TelegramTheme/Sources/TelegramTheme/TelegramThemeHooks.swift"
ICONS = "packages/TelegramTheme/Sources/TelegramTheme/Icons"
INSTALL = "Telegram-Mac/packages-integration/hooks/LoomUIInstall.swift"
STRINGS = "Telegram-Mac/en.lproj/Localizable.strings"
THEME = "tools/loom/theme/themes.json"
MEDIA = {"photo:sample": "sample.jpg", "gif:sample": "sample.gif", "video:sample": "sample.webm", "sticker:sample": "sample.webp"}
TOKENS = {
    "accentIcon": "accent", "accentIconBubble_incoming": "accent", "accentIconBubble_outgoing": "accent", "badge": "accent", "badgeMuted": "gray",
    "chatReplyTitleBubble_incoming": "accent", "chatReplyTitleBubble_outgoing": "accent", "darkGrayText": "secondary", "fileActivityForeground": "accentText",
    "fileActivityForegroundBubble_incoming": "accentText", "fileActivityForegroundBubble_outgoing": "accentText", "grayForeground": "gray",
    "grayIconBubble_incoming": "grayIcon", "grayIconBubble_outgoing": "grayIcon", "grayText": "secondary", "grayTextBubble_incoming": "secondary",
    "grayTextBubble_outgoing": "secondary", "greenUI": "green", "listBackground": "card", "listSelectionText": "accentText", "redUI": "red",
    "underSelectedColor": "accentText", "webPreviewActivity": "accent", "webPreviewActivityBubble_incoming": "accent", "webPreviewActivityBubble_outgoing": "accent",
}
CUSTOM = {
    "verifyDialog": ("iconVerifyDialog", "accent", None), "locationPin": ("iconLocationPin", "accentText", "circle:accent:0:40"),
    "settingsPremium": ("iconPremiumSettings", "#ffffff", "round:#8a6cff:0:24"), "sentFailed": ("iconMessageSentFailed", None, None),
    "peerMediaDownloadFilePause": ("iconPipPause", "accent", None),
}


def tint(text):
    text = text.strip()
    if text.startswith(".palette("):
        name = re.search(r"\\\.(\w+)", text)[1]
        return TOKENS.get(name, name)
    if text.startswith(".alpha("):
        name, k = re.search(r"\\\.(\w+), ([\d.]+)", text).groups()
        return f"{TOKENS.get(name, name)}@{k}"
    if text.startswith(".fixed("):
        code = re.search(r"0x([0-9a-f]{6})", text)
        return "#" + code[1] if code else "#ffffff"
    if text == ".darkerGrayIcon":
        return "grayIcon.darker"
    return "accentText" if text == ".selectedBadgeBg" else None


def recipes(source):
    made = {}
    groups = source[source.index("let assetGroups"):source.index("for (tint, flipV, entries) in assetGroups")]
    for head, flip, body in re.findall(r"\n        \((\.[^\n]*?), (true|false), \[\n(.*?)\n        \]\)", groups, re.S):
        for key, image in re.findall(r"\(\.(\w+), \.(\w+)\)", body):
            made[key] = {"image": image, "tint": tint(head), "flip": flip == "true"}
    single = source[source.index("let singleAssets"):source.index("for (key, image, tint, flipV, flipH, zoom)")]
    for key, image, color, flip, mirror, zoom in re.findall(r"\(\.(\w+), \.(\w+), (\.\w+\(.*?\)), (true|false), (true|false), ([\d.]+)\)", single):
        made[key] = {"image": image, "tint": tint(color), "flip": flip == "true", "mirror": mirror == "true", "zoom": float(zoom)}
    pairs = source[source.index("let grayTabPairs"):source.index("for (normal, active, image) in grayTabPairs")]
    for normal, active, image in re.findall(r"\(\.(\w+), \.(\w+), \.(\w+)\)", pairs):
        made[normal] = {"image": image, "tint": "grayIcon@0.8"}
        made[active] = {"image": image, "tint": "grayIcon.darker"}
    settings = source[source.index("let settingsPaired"):source.index("let settingsSolo")]
    for normal, active, image in re.findall(r"\(\.(\w+), \.(\w+), \.(\w+)\)", settings):
        made[normal] = {"image": image, "plate": "square:#ffffff:3:24", "upright": True}
        made[active] = {"image": image, "tint": "accentText", "plate": "square:accent:3:24", "upright": True}
    solo = source[source.index("let settingsSolo"):source.index("for (key, image) in settingsSolo")]
    for key, image in re.findall(r"\(\.(\w+), \.(\w+)\)", solo):
        made[key] = {"image": image, "plate": "square:#ffffff:3:24", "upright": True}
    profile = source[source.index("let profileIcons"):source.index("for (key, image) in profileIcons")]
    for key, image in re.findall(r"\(\.(\w+), \.(\w+)\)", profile):
        made[key] = {"image": image, "tint": "accent", "upright": True}
    for key, (image, color, plate) in CUSTOM.items():
        made[key] = {"image": image, "tint": color, "plate": plate, "upright": True}
    return made


def mapping(root):
    themed = recipes((root / APPEARANCE).read_text())
    assets = dict(re.findall(r'case (\w+) = "([^"]+)"', (root / HOOKS).read_text()))
    source = (root / INSTALL).read_text()
    source = source[source.index("private let loomBaseDirectIcons"):source.index("private var bundledIconsTheme")]
    upright = source[source.index("loomBaseUprightIcons"):source.index("private let loomBaseAssets")]
    icons = {}

    def add(name, recipe, turned):
        asset = assets.get(recipe["image"])
        if not asset:
            return
        entry = {"file": asset + ".svg"}
        for key in ("tint", "plate", "mirror"):
            if recipe.get(key):
                entry[key] = recipe[key]
        if recipe.get("zoom", 1) != 1:
            entry["zoom"] = recipe["zoom"]
        if not recipe.get("upright") and recipe.get("flip", False) != turned:
            entry["flip"] = True
        icons[name] = entry

    for name, key in re.findall(r'\("(icon\.[\w.]+)", (?:TelegramIconsTheme\.Key)?\.(\w+)(?=[,)])', source):
        if key in themed:
            add(name, themed[key], f'("{name}", .{key})' in upright or "Key.callOutgoing" in name)
        elif key in assets:
            add(name, {"image": key}, False)
    for color, body in re.findall(r"\((\.\w+(?:\([^\n]*?\))?), \[((?:\n            )?\(\"icon\..*?)\]\)", source, re.S):
        for name, image in re.findall(r'\("(icon\.[\w.]+)", \.(\w+)\)', body):
            add(name, {"image": image, "tint": tint(color)}, False)
        for name, asset in re.findall(r'\("(icon\.[\w.]+)", "(\w+)"\)', body):
            icons[name] = {"file": asset + ".svg", **({"tint": tint(color)} if tint(color) else {})}
    for name, asset, color in re.findall(r'\("(icon\.[\w.]+)", "(\w+)", (\.\w+(?:\(.*?\)+)?)\)', source):
        icons[name] = {"file": asset + ".svg", **({"tint": tint(color)} if tint(color) else {})}
    icons["next"] = {"file": "Icon_GeneralNext.svg", "tint": "secondary@0.5"}
    icons["check"] = {"file": "Icon_UsernameAvailability.svg", "tint": "accent"}
    icons["icon.peerCheck"] = icons["check"]
    icons["icon.peerPremium"] = {"file": "Icon_Peer_Premium.svg", "tint": "accent"}
    icons["icon.peerPremiumActive"] = {"file": "Icon_Peer_Premium.svg", "tint": "accentText"}
    return icons


def closure(root):
    found, queue = {}, [root / folder / f"{name}.loom" for name, folder in SCREENS.items()]
    while queue:
        file = queue.pop()
        if file.name in found:
            continue
        text = file.read_text()
        found[file.name] = text
        queue += [file.parent / part for part in re.findall(r'^import .*?"\./([\w.-]+)"', text, re.M)]
    for name, folder in SCREENS.items():
        mock = root / folder / f"{name}.mock.json"
        if mock.exists():
            found[mock.name] = mock.read_text()
    return found


def fresh(folder):
    if folder.exists():
        shutil.rmtree(folder)
    folder.mkdir(parents=True)
    return folder


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: sync-fixtures.py <telegram repository>")
    root = pathlib.Path(sys.argv[1]).resolve()
    screens = closure(root)
    fixtures = HERE / "fixtures"
    fixtures.mkdir(exist_ok=True)
    for name, text in screens.items():
        (fixtures / name).write_text(text)
    assets = HERE / "assets"
    prelude = fresh(assets / "prelude")
    resources = root / RESOURCES
    for file in [*resources.glob("*.loom"), *resources.glob("*.json"), *resources.glob("families/*.loom"), *resources.glob("modules/*.loom")]:
        if file.name.endswith(".test.loom"):
            continue
        target = prelude / file.relative_to(resources)
        target.parent.mkdir(exist_ok=True)
        shutil.copy(file, target)
    text = "\n".join([*screens.values(), *(f.read_text() for f in prelude.rglob("*.loom")), *(f.read_text() for f in fixtures.glob("*.json"))])
    shutil.copy(root / THEME, fresh(assets / "theme"))

    icons = fresh(assets / "icons")
    index = mapping(root)
    files = {entry["file"] for entry in index.values()} | {name + ".svg" for name in re.findall(r"theme:(\w+)", text)}
    files |= {name + ".svg" for name in re.findall(r"\b((?:Icon|Wallet)_\w+)", text)}
    missing = sorted(name for name in files if not (root / ICONS / name).exists())
    for name in files - set(missing):
        shutil.copy(root / ICONS / name, icons / name)
    index = {name: entry for name, entry in sorted(index.items()) if entry["file"] not in missing}
    (icons / "icons.json").write_text(json.dumps(index, indent=0, sort_keys=True))

    raw = (root / STRINGS).read_bytes()
    lines = raw.decode("utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8").splitlines()
    words = set(re.findall(r"[\w.]+", text))
    kept = [line.strip() for line in lines if (m := re.match(r'\s*"([^"]+)"\s*=\s*"', line)) and re.sub(r"_(countable|zero|one|two|few|many|other|\d)$", "", m[1]) in words]
    kept = [re.sub(r'"\s*=\s*"', '" = "', line, count=1) for line in kept if line.endswith(";")]
    (assets / "Localizable.strings").write_text("\n".join(kept) + "\n")

    media = fresh(assets / "media")
    for file in set(MEDIA.values()):
        shutil.copy(HERE.parent / "media/fixtures" / file, media / file)
    (media / "media.json").write_text(json.dumps(MEDIA, indent=2))
    print(f"{len(screens)} screen files, {len(index)} icons, {len(kept)} strings; no drawing for: {', '.join(missing) or 'none'}")


main()
