#!/usr/bin/env python3
"""Enable Java API desugaring required by flutter_local_notifications."""

from __future__ import annotations

import re
import sys
from pathlib import Path

DESUGAR_LIBRARY = "com.android.tools:desugar_jdk_libs:2.1.4"


def _block_bounds(source: str, name: str) -> tuple[int, int, str]:
    match = re.search(rf"(?m)^([ \t]*){re.escape(name)}[ \t]*\{{", source)
    if match is None:
        raise ValueError(f"Could not find a {name} block in generated Android Gradle file")

    opening = source.find("{", match.start(), match.end())
    depth = 0
    for index in range(opening, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return opening, index, match.group(1)
    raise ValueError(f"Could not find the closing brace for the {name} block")


def _update_block(
    source: str,
    name: str,
    statements: list[str],
    keys: tuple[str, ...],
    *,
    required: bool = True,
) -> str:
    try:
        opening, closing, indent = _block_bounds(source, name)
    except ValueError:
        if required:
            raise
        block = name + " {\n" + "\n".join(
            indent_statement for indent_statement in
            ("    " + statement for statement in statements)
        ) + "\n}\n"
        return source.rstrip() + "\n\n" + block

    body = source[opening + 1:closing]
    key_pattern = re.compile(
        r"(?m)^\s*(?:" + "|".join(re.escape(key) for key in keys) + r")\b[^\r\n]*\r?\n?"
    )
    body = key_pattern.sub("", body)
    inner_indent = indent + "    "
    new_body = body.rstrip()
    if new_body:
        new_body += "\n"
    new_body += "\n".join(inner_indent + statement for statement in statements) + "\n" + indent
    return source[:opening + 1] + new_body + source[closing:]


def configure_android_project(android_dir: Path) -> Path:
    candidates = [
        android_dir / "app" / "build.gradle.kts",
        android_dir / "app" / "build.gradle",
    ]
    gradle_file = next((candidate for candidate in candidates if candidate.is_file()), None)
    if gradle_file is None:
        raise FileNotFoundError(
            "Generated Android app Gradle file not found (expected build.gradle.kts or build.gradle)"
        )

    source = gradle_file.read_text(encoding="utf-8")
    if gradle_file.suffix == ".kts":
        compile_statements = [
            "isCoreLibraryDesugaringEnabled = true",
            "sourceCompatibility = JavaVersion.VERSION_17",
            "targetCompatibility = JavaVersion.VERSION_17",
        ]
        dependency_statement = f'coreLibraryDesugaring("{DESUGAR_LIBRARY}")'
        desugar_keys = (
            "isCoreLibraryDesugaringEnabled",
            "coreLibraryDesugaringEnabled",
            "sourceCompatibility",
            "targetCompatibility",
        )
        dependency_keys = ("coreLibraryDesugaring",)
    else:
        compile_statements = [
            "coreLibraryDesugaringEnabled true",
            "sourceCompatibility JavaVersion.VERSION_17",
            "targetCompatibility JavaVersion.VERSION_17",
        ]
        dependency_statement = f"coreLibraryDesugaring '{DESUGAR_LIBRARY}'"
        desugar_keys = (
            "isCoreLibraryDesugaringEnabled",
            "coreLibraryDesugaringEnabled",
            "sourceCompatibility",
            "targetCompatibility",
        )
        dependency_keys = ("coreLibraryDesugaring",)

    source = _update_block(
        source,
        "compileOptions",
        compile_statements,
        desugar_keys,
    )
    source = _update_block(
        source,
        "dependencies",
        [dependency_statement],
        dependency_keys,
        required=False,
    )
    gradle_file.write_text(source, encoding="utf-8")
    return gradle_file


def main() -> int:
    if len(sys.argv) != 2:
        print(
            "Usage: configure_android_desugaring.py <android-project-directory>",
            file=sys.stderr,
        )
        return 2
    try:
        gradle_file = configure_android_project(Path(sys.argv[1]))
    except (OSError, ValueError) as error:
        print(f"Android desugaring configuration failed: {error}", file=sys.stderr)
        return 1
    print(f"Enabled Java 17 core library desugaring in {gradle_file}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
