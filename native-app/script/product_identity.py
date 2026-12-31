"""Stable product identity and wire identifiers shared by the build and release tools."""
from pathlib import Path
import re
import sys

CONFIG = (Path(__file__).resolve().parents[1] / "Config/Updates.xcconfig").read_text()


def setting(key):
    values = re.findall(r"^" + re.escape(key) + r" = ([^\n]+)$", CONFIG, re.M)
    if len(values) != 1 or not re.fullmatch(r"[\w. -]+", values[0]) or values[0].strip() != values[0]:
        raise ValueError(f"Expected one literal {key} in Updates.xcconfig")
    return values[0]


PRODUCT = setting("HD2_LAUNCHER_PRODUCT_BASE")
BUNDLE_ID = setting("HD2_LAUNCHER_BUNDLE_ID")
APP = PRODUCT + ".app"
BRANDS = {locale: PRODUCT for locale in ("en", "ja", "ko", "ru", "es", "de", "fr", "pt-BR")}
BRANDS.update({"zh-Hans": setting("HD2_LAUNCHER_PRODUCT_ZH_HANS"),
               "zh-Hant": setting("HD2_LAUNCHER_PRODUCT_ZH_HANT")})
ASSET = PRODUCT.replace(" 2 ", "2 ").replace(" ", "-")
# Published clients through 1.6.5 require both of these identifiers on the wire.
# Never use either as the name of an installed product or executable.
LEGACY = "HD2FXNative"
LEGACY_ROOT = LEGACY + ".app"
COMPONENT_STEM = "update-manifest-components"


def canonical(tag):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError("Invalid Stable tag")
    return tuple(map(int, tag[1:].split("."))) >= (1, 6, 6)


def component_stem(tag):
    return COMPONENT_STEM if canonical(tag) else "update-manifest-v3"


def stable_zip(tag, *, core=False, migration=False):
    if core and migration:
        raise ValueError("Migration requires a complete signed ZIP")
    base = ASSET if canonical(tag) and not migration else LEGACY
    return f"{base}-{tag}{'-core' if core else ''}-arm64.zip"


def require_names(info):
    suffix = " Beta" if info.get("HD2UpdateChannel") == "beta" else ""
    product = PRODUCT + suffix
    if ("HD2LegacyNameMigration" in info
            or any(info.get(key) != product for key in ("CFBundleExecutable", "CFBundleName", "CFBundleDisplayName"))):
        raise ValueError("Invalid product name, executable or obsolete migration flag")
    return product


if __name__ == "__main__":
    if len(sys.argv) == 1:
        print(PRODUCT)
    elif len(sys.argv) == 2 and sys.argv[1] == "--bundle-id":
        print(BUNDLE_ID)
    elif len(sys.argv) == 3 and sys.argv[1] == "--component-stem":
        print(component_stem(sys.argv[2]))
    else:
        raise SystemExit("Expected no arguments, --bundle-id, or --component-stem TAG")
