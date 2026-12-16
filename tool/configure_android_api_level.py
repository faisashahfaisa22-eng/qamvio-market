#!/usr/bin/env python3
"""Pin generated Android release builds to Google Play's current target API level."""

from __future__ import annotations

import re
import sys
from pathlib import Path

PLAY_TARGET_API = 36


def _replace_setting(source: str, setting: str, api_level: int) -> str:
    if setting == "compileSdk":
        names = r"(?:compileSdkVersion|compileSdk)"
    elif setting == "targetSdk":
        names = r"(?:targetSdkVersion|targetSdk)"
    else:
        raise ValueError(f"Unsupported Android setting: {setting}")

    pattern = re.compile(
        rf"(?m)^([ \\t]*{names}[ \\t]*(?:=[ \\t]*|[ \\t]+))[^#\\r\\n]+$"
    )
    matches = list(pattern.finditer(source))
    if len(matches) != 1:
        raise ValueError(
            f"Expected exactly one {setting} declaration in generated Gradle file; "
            f"found {len(matches)}"
        )
    return pattern.sub(lambda match: match.group(1) + str(api_level), source, count=1)


def configure_android_project(android_dir: Path, api_level: int = PLAY_TARGET_API) -> Path:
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
    source = _replace_setting(source, "compileSdk", api_level)
    source = _replace_setting(source, "targetSdk", api_level)
    gradle_file.write_text(source, encoding="utf-8")
    return gradle_file


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: configure_android_api_level.py <android-project-directory>", file=sys.stderr)
        return 2
    try:
        gradle_file = configure_android_project(Path(sys.argv[1]))
    except (OSError, ValueError) as error:
        print(f"Android API configuration failed: {error}", file=sys.stderr)
        return 1
    print(
        f"Configured {gradle_file}: compileSdk={PLAY_TARGET_API}, "
        f"targetSdk={PLAY_TARGET_API}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
