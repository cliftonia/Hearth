#!/usr/bin/env python3
"""Fails when a release build holds anything private to whoever built it, or lacks what the store asks for.

Usage: check_release.py <path to Hearth.app>

No address or model may be set in its Info.plist, and none of the values in Config/Local.xcconfig may be found in any
file of it. What is found is named by its setting, never shown. It needs the address of a privacy policy, and each app
and extension its privacy manifest.
"""
import plistlib
import re
import sys
from pathlib import Path

PRIVATE_SETTING = re.compile(r"^(HEARTH_(?:\w+_ADDRESS|DEFAULT_MODEL))\s*=\s*(\S.*)$")
INFO_KEYS = [f"HearthDefault{name}Address" for name in ("Ollama", "Search", "Speech", "Image", "Hub")] + ["HearthDefaultModel"]


def private_values(config: Path) -> dict[str, bytes]:
    """The settings that are private, each with the words to look for: an address by its host, whatever the port."""
    found = {}
    for line in config.read_text().splitlines() if config.exists() else []:
        if match := PRIVATE_SETTING.match(line.strip()):
            value = match[2].replace("$()", "").strip()
            found[match[1]] = re.sub(r"^\w+://", "", value).split("/")[0].split(":")[0].encode() if "ADDRESS" in match[1] else value.encode()
    return found


def problems(app: Path, config: Path) -> list[str]:
    plist = next((path for path in (app / "Info.plist", app / "Contents/Info.plist") if path.exists()), None)
    if plist is None:
        return [f"No Info.plist in {app.name}"]
    info = plistlib.loads(plist.read_bytes())
    found = [f"{key} is set" for key in INFO_KEYS if info.get(key)]
    if not info.get("HearthPrivacyPolicyURL"):
        found.append("HEARTH_PRIVACY_POLICY_URL is not set")
    private = private_values(config)
    for path in (path for path in app.rglob("*") if path.is_file()):
        content = path.read_bytes()
        found += [f"{path.relative_to(app)} holds the value of {name}" for name, value in private.items() if value in content]
    for bundle in [app, *app.rglob("*.appex"), *app.rglob("Watch/*.app")]:
        if not any((bundle / place / "PrivacyInfo.xcprivacy").exists() for place in ("", "Contents/Resources")):
            found.append(f"{bundle.name} has no privacy manifest")
    return found


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    failures = problems(Path(sys.argv[1]), root / "Config/Local.xcconfig")
    for failure in failures:
        print(f"error: {failure}")
    sys.exit(1 if failures else 0)
