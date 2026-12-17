#!/usr/bin/env python3
"""Configure Firebase Cloud Messaging for the generated QAMVIO Seller Android project."""

from __future__ import annotations

import json
import re
import shutil
import sys
from pathlib import Path

GOOGLE_SERVICES_PLUGIN_VERSION = "4.4.4"
EXPECTED_PACKAGE_NAME = "com.qamvio.qamvio_seller"
POST_NOTIFICATIONS = '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />'


def _insert_into_plugins(source: str, statement: str, plugin_id: str, label: str) -> str:
    if plugin_id in source:
        return source
    match = re.search(r"(?m)^([ \t]*)plugins[ \t]*\{[ \t]*$", source)
    if match is None:
        raise ValueError(f"Could not find a plugins block in {label}")
    indent = match.group(1) + "    "
    return source[:match.end()] + "\\n" + indent + statement + source[match.end():]


def _insert_after_android_plugin(source: str, statement: str, label: str) -> str:
    if "com.google.gms.google-services" in source:
        return source
    pattern = re.compile(
        r"""(?m)^([ \\t]*)id(?:\\(|[ \\t]+)["']com\\.android\\.application["']\\)?[ \\t]*$"""
    )
    match = pattern.search(source)
    if match is None:
        raise ValueError(f"Could not find the com.android.application plugin in {label}")
    indent = match.group(1)
    return source[:match.end()] + "\\n" + indent + "    " + statement + source[match.end():]


def configure_firebase_android(android_dir: Path) -> None:
    seller_dir = android_dir.parent
    config_source = seller_dir / "firebase" / "google-services.json"
    if not config_source.is_file():
        raise FileNotFoundError(f"Firebase Android config not found: {config_source}")

    config = json.loads(config_source.read_text(encoding="utf-8"))
    clients = config.get("client", [])
    if not clients or clients[0].get("client_info", {}).get(
        "android_client_info", {}
    ).get("package_name") != EXPECTED_PACKAGE_NAME:
        raise ValueError("google-services.json package name does not match QAMVIO SELLER")
    if config.get("project_info", {}).get("project_id") != "qamvio":
        raise ValueError("google-services.json is not configured for the QAMVIO Firebase project")

    settings_file = next(
        (p for p in (android_dir / "settings.gradle.kts", android_dir / "settings.gradle") if p.is_file()),
        None,
    )
    app_gradle_file = next(
        (p for p in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle") if p.is_file()),
        None,
    )
    if settings_file is None or app_gradle_file is None:
        raise FileNotFoundError("Generated Android Gradle settings or app file was not found")

    if settings_file.suffix == ".kts":
        settings_statement = (
            f'id("com.google.gms.google-services") version "{GOOGLE_SERVICES_PLUGIN_VERSION}" apply false'
        )
        app_statement = 'id("com.google.gms.google-services")'
    else:
        settings_statement = (
            f'id "com.google.gms.google-services" version "{GOOGLE_SERVICES_PLUGIN_VERSION}" apply false'
        )
        app_statement = 'id "com.google.gms.google-services"'

    settings_source = settings_file.read_text(encoding="utf-8")
    settings_source = _insert_into_plugins(
        settings_source,
        settings_statement,
        "com.google.gms.google-services",
        str(settings_file),
    )
    settings_file.write_text(settings_source, encoding="utf-8")

    app_source = app_gradle_file.read_text(encoding="utf-8")
    app_source = _insert_after_android_plugin(
        app_source,
        app_statement,
        str(app_gradle_file),
    )
    app_gradle_file.write_text(app_source, encoding="utf-8")

    manifest = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    manifest_source = manifest.read_text(encoding="utf-8")
    if POST_NOTIFICATIONS not in manifest_source:
        match = re.search(r"<manifest\b[^>]*>", manifest_source)
        if match is None:
            raise ValueError("AndroidManifest.xml has no manifest root element")
        manifest_source = (
            manifest_source[:match.end()]
            + "\n    "
            + POST_NOTIFICATIONS
            + manifest_source[match.end():]
        )
        manifest.write_text(manifest_source, encoding="utf-8")

    destination = android_dir / "app" / "google-services.json"
    shutil.copyfile(config_source, destination)


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: configure_firebase_android.py <android-project-directory>", file=sys.stderr)
        return 2
    try:
        configure_firebase_android(Path(sys.argv[1]))
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f"Firebase Android configuration failed: {error}", file=sys.stderr)
        return 1
    print("Configured Firebase Android plugin, config file, and notification permission.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
