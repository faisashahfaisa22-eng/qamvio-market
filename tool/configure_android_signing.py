#!/usr/bin/env python3
"""Configure a generated Flutter Android project for GitHub Actions release signing."""

from __future__ import annotations

import base64
import binascii
import os
import re
import sys
from pathlib import Path
from typing import Mapping


REQUIRED_ENV = (
    "ANDROID_KEYSTORE_BASE64",
    "ANDROID_KEYSTORE_PASSWORD",
    "ANDROID_KEY_ALIAS",
    "ANDROID_KEY_PASSWORD",
)


def _matching_brace(source: str, opening: int) -> int:
    depth = 0
    for index in range(opening, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return index
    raise ValueError("Unclosed Gradle block")


def _escape_property(value: str) -> str:
    return (
        value.replace("\\", "\\\\")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("=", "\\=")
        .replace(":", "\\:")
    )


def _add_kotlin_signing(source: str) -> str:
    if "keystoreProperties" in source or 'create("release")' in source:
        raise ValueError("Gradle file already appears to contain release signing configuration")

    imports = "import java.io.FileInputStream\\nimport java.util.Properties\\n"
    if "import java.util.Properties" not in source:
        source = imports + source

    plugins = re.search(r"(?m)^plugins\\s*\\{", source)
    if not plugins:
        raise ValueError("Could not find the generated Kotlin Gradle plugins block")
    plugins_open = source.find("{", plugins.start())
    plugins_close = _matching_brace(source, plugins_open)
    loader = """
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
require(keystorePropertiesFile.exists()) { "Android release signing key.properties is missing" }
keystoreProperties.load(FileInputStream(keystorePropertiesFile))
"""
    source = source[: plugins_close + 1] + "\\n" + loader + source[plugins_close + 1 :]

    android_match = re.search(r"(?m)^android\s*\{", source)
    if not android_match:
        raise ValueError("Could not find the generated Android Gradle block")
    android_open = source.find("{", android_match.start())
    signing = """
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
"""
    source = source[: android_open + 1] + signing + source[android_open + 1 :]

    release_match = re.search(r"(?m)^\s*release\s*\{", source)
    if not release_match:
        raise ValueError("Could not find the release build type")
    release_open = source.find("{", release_match.start())
    release_close = _matching_brace(source, release_open)
    block = source[release_open + 1 : release_close]
    debug_line = re.search(
        r'(?m)^\s*signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)\s*$',
        block,
    )
    if debug_line:
        block = block[: debug_line.start()] + '        signingConfig = signingConfigs.getByName("release")' + block[debug_line.end() :]
    elif 'signingConfig = signingConfigs.getByName("release")' not in block:
        block = block.rstrip() + '\n        signingConfig = signingConfigs.getByName("release")\n    '
    source = source[: release_open + 1] + block + source[release_close:]
    return source


def _add_groovy_signing(source: str) -> str:
    if "keystoreProperties" in source or re.search(r"signingConfigs\s*\{\s*release", source):
        raise ValueError("Gradle file already appears to contain release signing configuration")

    plugins = re.search(r"(?m)^plugins\s*\{", source)
    if not plugins:
        raise ValueError("Could not find the generated Groovy Gradle plugins block")
    plugins_open = source.find("{", plugins.start())
    plugins_close = _matching_brace(source, plugins_open)
    loader = """
def keystoreProperties = new java.util.Properties()
def keystorePropertiesFile = rootProject.file("key.properties")
assert keystorePropertiesFile.exists() : "Android release signing key.properties is missing"
keystoreProperties.load(new java.io.FileInputStream(keystorePropertiesFile))
"""
    source = source[: plugins_close + 1] + "\n" + loader + source[plugins_close + 1 :]

    android_match = re.search(r"(?m)^android\s*\{", source)
    if not android_match:
        raise ValueError("Could not find the generated Android Gradle block")
    android_open = source.find("{", android_match.start())
    signing = """
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
        }
    }
"""
    source = source[: android_open + 1] + signing + source[android_open + 1 :]

    release_match = re.search(r"(?m)^\s*release\s*\{", source)
    if not release_match:
        raise ValueError("Could not find the release build type")
    release_open = source.find("{", release_match.start())
    release_close = _matching_brace(source, release_open)
    block = source[release_open + 1 : release_close]
    debug_line = re.search(r"(?m)^\s*signingConfig\s+signingConfigs\.debug\s*$", block)
    if debug_line:
        block = block[: debug_line.start()] + "            signingConfig signingConfigs.release" + block[debug_line.end() :]
    elif "signingConfig signingConfigs.release" not in block:
        block = block.rstrip() + "\n            signingConfig signingConfigs.release\n        "
    source = source[: release_open + 1] + block + source[release_close:]
    return source


def configure_android_signing(android_dir: Path, environ: Mapping[str, str] = os.environ) -> None:
    missing = [name for name in REQUIRED_ENV if not environ.get(name)]
    if missing:
        raise ValueError("Missing required Android signing environment variables: " + ", ".join(missing))

    try:
        keystore_bytes = base64.b64decode(environ["ANDROID_KEYSTORE_BASE64"], validate=True)
    except (binascii.Error, ValueError) as error:
        raise ValueError("ANDROID_KEYSTORE_BASE64 is not valid base64") from error
    if not keystore_bytes:
        raise ValueError("The decoded Android keystore is empty")

    app_dir = android_dir / "app"
    app_dir.mkdir(parents=True, exist_ok=True)
    keystore_path = app_dir / "upload-keystore.jks"
    keystore_path.write_bytes(keystore_bytes)
    keystore_path.chmod(0o600)

    properties = {
        "storePassword": environ["ANDROID_KEYSTORE_PASSWORD"],
        "keyPassword": environ["ANDROID_KEY_PASSWORD"],
        "keyAlias": environ["ANDROID_KEY_ALIAS"],
        "storeFile": "upload-keystore.jks",
    }
    properties_path = android_dir / "key.properties"
    properties_path.write_text(
        "".join(f"{key}={_escape_property(value)}\n" for key, value in properties.items()),
        encoding="utf-8",
    )
    properties_path.chmod(0o600)

    kotlin_gradle = app_dir / "build.gradle.kts"
    groovy_gradle = app_dir / "build.gradle"
    if kotlin_gradle.exists():
        kotlin_gradle.write_text(
            _add_kotlin_signing(kotlin_gradle.read_text(encoding="utf-8")),
            encoding="utf-8",
        )
        return
    if groovy_gradle.exists():
        groovy_gradle.write_text(
            _add_groovy_signing(groovy_gradle.read_text(encoding="utf-8")),
            encoding="utf-8",
        )
        return
    raise FileNotFoundError("Generated Android app Gradle file was not found")


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: configure_android_signing.py <android-project-directory>", file=sys.stderr)
        return 2
    try:
        configure_android_signing(Path(sys.argv[1]).resolve())
    except Exception as error:
        print(f"Android release signing setup failed: {error}", file=sys.stderr)
        return 1
    print("Android release signing configured.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
