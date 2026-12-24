"""Zip the signed app with UTF-8 names and its executable bit."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

base = Path(__file__).resolve().parent / "build"
app = base / "晴雨貳号.app"
expected = {
    "Contents/" + name
    for name in ["Info.plist", "MacOS/Qingyu2", "_CodeSignature/CodeResources",
                 "Resources/Qingyu2.icns", "Resources/blank.tex", "Resources/example.tex",
                 "Resources/wave.pdf", "Resources/terms.txt", "Resources/guide.txt", "Resources/LICENSE", "Resources/tools.json"]
}
actual = {str(file.relative_to(app)) for file in app.rglob("*") if file.is_file()}
if actual != expected or any(path.is_symlink() for path in app.rglob("*")):
    raise RuntimeError("Unexpected files in application. Build in a clean checkout.")
with ZipFile(base / "Qingyu2-macOS-arm64.zip", "w", ZIP_DEFLATED) as archive:
    for rel in sorted(expected):
        archive.write(app / rel, app.name + "/" + rel)
