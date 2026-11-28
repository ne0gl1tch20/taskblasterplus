from pathlib import Path

root = Path(__file__).resolve().parents[1]
cmake = root / "windows" / "CMakeLists.txt"
if not cmake.exists():
    raise SystemExit("Flutter did not generate windows/CMakeLists.txt")

source = cmake.read_text(encoding="utf-8")
definition = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
if definition not in source:
    anchor = "project(runner LANGUAGES CXX)"
    if anchor not in source:
        raise SystemExit("Could not find the Windows CMake project declaration")
    source = source.replace(anchor, anchor + "\\n" + definition, 1)
    cmake.write_text(source, encoding="utf-8")

print("Applied MSVC compatibility definition for the Windows Hello plugin.")
