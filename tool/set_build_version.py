from pathlib import Path
import re
import sys

if len(sys.argv) != 3:
    raise SystemExit("Usage: set_build_version.py MAJOR.MINOR.PATCH BUILD_NUMBER")

version, build_number = sys.argv[1:]
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    raise SystemExit("Version must be MAJOR.MINOR.PATCH")
if not re.fullmatch(r"\d+", build_number):
    raise SystemExit("Build number must be a positive integer")

manifest = Path(__file__).resolve().parents[1] / "pubspec.yaml"
source = manifest.read_text(encoding="utf-8")
updated, count = re.subn(
    r"(?m)^version:\s*[^\r\n]+$",
    f"version: {version}+{build_number}",
    source,
    count=1,
)
if count != 1:
    raise SystemExit("Could not find exactly one version entry in pubspec.yaml")
manifest.write_text(updated, encoding="utf-8")
print(f"Set package version to {version}+{build_number}")
