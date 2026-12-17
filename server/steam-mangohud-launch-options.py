#!/usr/bin/env python3
# Sets every installed Steam game's launch options to start through MangoHud
# ("mangohud %command%"), so each game logs its frame times. Covers OpenGL
# games, which MangoHud's Vulkan layer alone misses. Existing launch options are
# kept: "mangohud " goes in front of %command%, or "mangohud %command%" in front
# of options that have none.
#
# Steam rewrites the file these live in when it exits, so run this with Steam
# closed, and again after installing new games:
#   steam-mangohud-launch-options
#
# Installed by server/setup.sh. Needs python3-vdf and the Steam Flatpak.

import os
import pathlib
import subprocess
import sys

import vdf

# Override for testing against a copy: STEAM_ROOT=/tmp/steam-copy
STEAM_ROOT = pathlib.Path(os.environ.get(
    "STEAM_ROOT", pathlib.Path.home() / ".var/app/com.valvesoftware.Steam/.local/share/Steam"))
WRAPPER = "mangohud"
# Steam's own tools show up as installed apps but aren't games.
TOOL_PREFIXES = ("Proton", "Steam Linux Runtime", "Steamworks Common")


def steam_running():
    result = subprocess.run(["flatpak", "ps", "--columns=application"],
                            capture_output=True, text=True, check=False)
    return "com.valvesoftware.Steam" in result.stdout.split()


def child(node, key):
    """Case-insensitive key lookup; Steam isn't consistent ("apps" vs "Apps")."""
    for k in node:
        if k.lower() == key.lower():
            return node[k]
    return None


def installed_apps():
    """App ID -> name for every game in every Steam library folder."""
    libraries = vdf.load(open(STEAM_ROOT / "steamapps/libraryfolders.vdf"))
    apps = {}
    for library in child(libraries, "libraryfolders").values():
        for manifest in pathlib.Path(library["path"], "steamapps").glob("appmanifest_*.acf"):
            state = child(vdf.load(open(manifest)), "AppState")
            name = state.get("name", state["appid"])
            if not name.startswith(TOOL_PREFIXES):
                apps[state["appid"]] = name
    return apps


def with_wrapper(options):
    if WRAPPER in options.split():
        return None
    if "%command%" in options:
        return options.replace("%command%", f"{WRAPPER} %command%", 1)
    return f"{WRAPPER} %command% {options}".strip()


def update(localconfig, apps):
    config = vdf.load(open(localconfig), mapper=vdf.VDFDict)
    steam = child(child(child(child(config, "UserLocalConfigStore"), "Software"), "Valve"), "Steam")
    app_settings = child(steam, "apps")
    if app_settings is None:
        steam["apps"] = vdf.VDFDict()
        app_settings = steam["apps"]

    changed = []
    for appid, name in sorted(apps.items(), key=lambda a: a[1]):
        if appid not in app_settings:
            app_settings[appid] = vdf.VDFDict()
        entry = app_settings[appid]
        current = entry.get("LaunchOptions", "")
        new = with_wrapper(current)
        if new is None:
            continue
        if "LaunchOptions" in entry:
            del entry["LaunchOptions"]
        entry["LaunchOptions"] = new
        changed.append(f"{name}: {new}")

    if changed:
        backup = localconfig.with_suffix(".vdf.bak")
        backup.write_bytes(localconfig.read_bytes())
        tmp = localconfig.with_suffix(".vdf.tmp")
        tmp.write_text(vdf.dumps(config, pretty=True))
        tmp.replace(localconfig)
    return changed


def main():
    if not STEAM_ROOT.is_dir():
        print(f"Steam not found at {STEAM_ROOT}; nothing to do.")
        return 0
    if steam_running():
        print("Steam is running; it would overwrite the change on exit. "
              "Quit Steam and run this again.", file=sys.stderr)
        return 1

    apps = installed_apps()
    for localconfig in sorted(STEAM_ROOT.glob("userdata/*/config/localconfig.vdf")):
        changed = update(localconfig, apps)
        print(f"{localconfig}: {len(apps)} games, {len(changed)} updated")
        for line in changed:
            print(f"  {line}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
