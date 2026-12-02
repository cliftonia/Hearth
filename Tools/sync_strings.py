"""Rebuilds the string catalogs from the code: the app's from Strings.swift and its extensions, the watch app's from
WatchStrings.swift. Run with `python3 Tools/sync_strings.py`."""
import glob
import json
import re

# Where each catalog's strings are written, and the catalog built from them.
CATALOGS = {
    "HearthKit/Sources/HearthUI/Localization/Strings*.swift": "HearthKit/Sources/HearthUI/Resources/Localizable.xcstrings",
    "Watch/Presentation/WatchStrings.swift": "Watch/Localizable.xcstrings",
}

pattern = re.compile(r'String\(localized: "([^"]+)", defaultValue: "((?:[^"\\]|\\.)*)"[^\n]*?(?://\s*one:\s*"((?:[^"\\]|\\.)*)")?\n')


def formatted(value):
    """Interpolations become positional format specifiers, as the compiler writes them."""
    arguments = re.findall(r"\\\(([^)]+)\)", value)
    for position, argument in enumerate(arguments, start=1):
        specifier = "lld" if argument in ("seconds", "modelCount", "number", "total", "ahead") else "@"
        prefix = f"%{position}$" if len(arguments) > 1 else "%"
        value = value.replace(f"\\({argument})", prefix + specifier, 1)
    return value


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def sync(sources, catalog_path):
    strings = {}
    text = "".join(open(path, encoding="utf-8").read() for path in sorted(glob.glob(sources)))
    for key, value, one in pattern.findall(text):
        # A string with a `// one: "..."` comment after it on the same line has a singular form, and becomes a
        # plural variation, so that 1 is never followed by a plural noun.
        if one:
            english = {"variations": {"plural": {"one": unit(formatted(one)), "other": unit(formatted(value))}}}
        else:
            english = unit(formatted(value))
        strings[key] = {"extractionState": "manual", "localizations": {"en": english}}
    catalog = {"sourceLanguage": "en", "strings": dict(sorted(strings.items())), "version": "1.0"}
    with open(catalog_path, "w", encoding="utf-8") as output:
        json.dump(catalog, output, ensure_ascii=False, indent=2, sort_keys=True)
        output.write("\n")
    print(f"{catalog_path}: {len(strings)} strings")


for sources, catalog_path in CATALOGS.items():
    sync(sources, catalog_path)
