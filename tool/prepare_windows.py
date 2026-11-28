from pathlib import Path

root = Path(__file__).resolve().parents[1]
cmake = root / "windows" / "CMakeLists.txt"
if not cmake.exists():
    raise SystemExit("Flutter did not generate windows/CMakeLists.txt")

source = cmake.read_text(encoding="utf-8")
definition = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
if definition not in source:
    # Apply the definition at the root before Flutter/plugin subdirectories
    # are added. The generated project() declaration varies across Flutter
    # template versions, so do not depend on its exact spelling.
    marker = "cmake_minimum_required"
    position = source.find("\n", source.find(marker))
    if position < 0:
        raise SystemExit("Could not find the root CMake initialization section")
    source = source[:position + 1] + definition + "\n" + source[position + 1:]
    cmake.write_text(source, encoding="utf-8")

print("Applied MSVC compatibility definition for the Windows Hello plugin.")
