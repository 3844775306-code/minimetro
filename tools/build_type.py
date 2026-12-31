"""Rebuild or check the offline Railweft font subsets. See art/fonts/README.md."""

import argparse
import hashlib
import re
from io import BytesIO
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[1]
FONTS = ROOT / "art/fonts"
INTER = "29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031"
NOTO = "a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da"
GAME_FOLDERS = ("autoload", "cloud", "data", "input", "map_editor", "model", "sim", "tutorial", "ui", "view")
# Match comments separately so that a '#' inside a quoted string stays intact.
LITERALS = re.compile(r'''"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|#[^\n]*''')
SYMBOLS = "—–‘’“”…·×÷±→←↑↓↔−≈≤≥°％、。，！？；：「」『』【】《》（）￥　"


def codepoints(text):
    return {ord(c) for c in text if c.isprintable() or c in "\u3000\u00a0"}


def inventory(web):
    if web:
        files = ("index.html", "station.js", "station.css")
        return codepoints("".join((ROOT / "web" / name).read_text("utf-8") for name in files))
    paths = [ROOT / "main.gd", ROOT / "project.godot", ROOT / "tools/demo_setup.gd"]
    for directory in GAME_FOLDERS:
        paths.extend((ROOT / directory).rglob("*.gd"))
    words = (s for p in paths for s in LITERALS.findall(p.read_text("utf-8")) if not s.startswith("#"))
    return codepoints("".join(words) + SYMBOLS + (ROOT / "art/THIRD_PARTY_NOTICES.txt").read_text("utf-8"))


def rename(font, family):
    names = font["name"]
    postscript = family.replace(" ", "")
    values = {1: family, 2: "Regular", 3: postscript + "-" + names.getDebugName(5),
              4: family, 6: postscript + "-Regular", 16: family, 17: "Regular", 25: postscript}
    for idx, value in values.items():
        names.removeNames(nameID=idx)
        names.setName(value, idx, 3, 1, 0x409)
    for instance in font["fvar"].instances:
        # Do not reuse the upstream PostScript name of a named instance.
        instance.postscriptNameID = 0xFFFF


def build(source, expected, target, needed, family):
    data = source.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError(f"Unexpected source version for {source}. See art/fonts/README.md.")
    font = TTFont(BytesIO(data), recalcTimestamp=False)
    axes = {"wght": (400, 400, 700)}
    if family == "Railweft Latin":
        axes["opsz"] = 14
        needed = needed | set(range(32, 0x250)) | set(range(0x300, 0x370))
    opts = subset.Options()
    opts.layout_features += ["tnum", "pnum", "zero"]
    opts.name_IDs = ["*"]  # Preserve license, copyright and variation axis names.
    opts.name_languages = ["*"]
    cutter = subset.Subsetter(options=opts)
    cutter.populate(unicodes=needed)
    cutter.subset(font)
    instantiateVariableFont(font, axes, inplace=True, optimize=False)
    rename(font, family)
    if target.suffix == ".woff2":
        font.flavor = "woff2"
    font.save(target)


def check(path):
    font = TTFont(path)
    if [(a.axisTag, a.minValue, a.defaultValue, a.maxValue) for a in font["fvar"].axes] != [
            ("wght", 400, 400, 700)]:
        raise ValueError(f"Unexpected weight axis in {path}")
    if "Latin" in path.stem and not any(r.FeatureTag == "tnum" for r in font["GSUB"].table.FeatureList.FeatureRecord):
        raise ValueError(f"Missing tabular figures in {path}")
    chars = set(font.getBestCmap())
    print(f"{path.relative_to(ROOT)}  {len(chars):,} characters  {path.stat().st_size:,} bytes")
    return chars


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check existing subsets without source files.")
    parser.add_argument("--inter", type=Path)
    parser.add_argument("--noto", type=Path)
    args = parser.parse_args()
    if not args.check and not (args.inter and args.noto):
        parser.error("Provide --inter and --noto, or use --check.")
    for web in (False, True):
        needed = inventory(web)
        folder, ext = (ROOT / "web", ".woff2") if web else (FONTS, ".ttf")
        latin, han = (folder / ("Railweft" + tag + ext) for tag in ("Latin", "Han"))
        if not args.check:
            build(args.inter, INTER, latin, needed, "Railweft Latin")
        remaining = needed - check(latin)
        if not args.check:
            build(args.noto, NOTO, han, remaining, "Railweft Han")
        missing = remaining - check(han)
        if missing:
            raise ValueError("Missing glyphs: " + " ".join(f"{chr(c)} U+{c:04X}" for c in sorted(missing)))


if __name__ == "__main__":
    main()
