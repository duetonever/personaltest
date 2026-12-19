"""Fetch OFL-1.1 Fusion Pixel 12px Proportional zh_hans TTF from TakWolf/fusion-pixel-font releases."""

import io
import json
import os
import urllib.request
import zipfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "godot_project", "assets", "fonts")
TARGET_TTF = os.path.join(OUT_DIR, "fusion-pixel-12px-proportional-zh_hans.ttf")
LICENSE_OUT = os.path.join(OUT_DIR, "FUSION_PIXEL_OFL.txt")


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    api_url = "https://api.github.com/repos/TakWolf/fusion-pixel-font/releases/latest"
    req = urllib.request.Request(api_url, headers={"User-Agent": "MossbrookHamlet-AssetFetcher/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        release = json.loads(resp.read().decode("utf-8"))

    tag = release.get("tag_name", "unknown")
    assets = release.get("assets", [])
    zip_url = None
    for asset in assets:
        name = asset.get("name", "")
        if (
            "12px" in name
            and "proportional" in name
            and "ttf" in name
            and "bitmap" not in name
            and "otf" not in name
            and name.endswith(".zip")
        ):
            zip_url = asset.get("browser_download_url")
            print(f"Found release {tag} asset: {name}")
            break
    if not zip_url:
        names = [a.get("name", "") for a in assets]
        raise RuntimeError(f"Could not find 12px proportional outline TTF zip in {tag}. Assets: {names}")

    req2 = urllib.request.Request(zip_url, headers={"User-Agent": "MossbrookHamlet-AssetFetcher/1.0"})
    with urllib.request.urlopen(req2, timeout=90) as resp2:
        data = resp2.read()
    print(f"Downloaded {len(data) / (1024 * 1024):.2f} MB zip")

    found_ttf = False
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        for member in zf.namelist():
            base = os.path.basename(member)
            if base == "fusion-pixel-12px-proportional-zh_hans.ttf":
                with open(TARGET_TTF, "wb") as f:
                    f.write(zf.read(member))
                found_ttf = True
                print(f"Extracted {TARGET_TTF} ({os.path.getsize(TARGET_TTF) / (1024 * 1024):.2f} MB)")
            elif base.lower() in ("ofl.txt", "license-ofl.txt", "license.txt") and not os.path.exists(LICENSE_OUT):
                with open(LICENSE_OUT, "wb") as f:
                    f.write(zf.read(member))
                print(f"Extracted license to {LICENSE_OUT}")
    if not found_ttf:
        raise RuntimeError("fusion-pixel-12px-proportional-zh_hans.ttf not found inside release zip")


if __name__ == "__main__":
    main()
