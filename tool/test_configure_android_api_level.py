#!/usr/bin/env python3
import tempfile
import unittest
from pathlib import Path

from configure_android_api_level import configure_android_project


class ConfigureAndroidApiLevelTests(unittest.TestCase):
    def test_kotlin_gradle_template_is_pinned_to_api_36(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle.kts"
            gradle.write_text(
                "android {\n"
                "    compileSdk = flutter.compileSdkVersion\n"
                "    defaultConfig {\n"
                "        targetSdk = flutter.targetSdkVersion\n"
                "    }\n"
                "}\n",
                encoding="utf-8",
            )
            configure_android_project(android)
            result = gradle.read_text(encoding="utf-8")
            self.assertIn("compileSdk = 36", result)
            self.assertIn("targetSdk = 36", result)

    def test_groovy_gradle_template_is_pinned_to_api_36(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle"
            gradle.write_text(
                "android {\n"
                "    compileSdkVersion flutter.compileSdkVersion\n"
                "    defaultConfig {\n"
                "        targetSdkVersion flutter.targetSdkVersion\n"
                "    }\n"
                "}\n",
                encoding="utf-8",
            )
            configure_android_project(android)
            result = gradle.read_text(encoding="utf-8")
            self.assertIn("compileSdkVersion 36", result)
            self.assertIn("targetSdkVersion 36", result)

    def test_fails_if_target_sdk_declaration_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            (app / "build.gradle.kts").write_text(
                "android { compileSdk = flutter.compileSdkVersion }\n",
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                configure_android_project(android)


if __name__ == "__main__":
    unittest.main()
