#!/usr/bin/env python3
import tempfile
import unittest
from pathlib import Path

from configure_android_desugaring import configure_android_project


class ConfigureAndroidDesugaringTests(unittest.TestCase):
    def test_kotlin_gradle_template_enables_desugaring(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle.kts"
            gradle.write_text(
                "android {\n"
                "    compileOptions {\n"
                "        sourceCompatibility = JavaVersion.VERSION_1_8\n"
                "        targetCompatibility = JavaVersion.VERSION_1_8\n"
                "    }\n"
                "}\n"
                "dependencies {\n"
                "    implementation(\"some:dependency:1.0\")\n"
                "}\n",
                encoding="utf-8",
            )

            configure_android_project(android)
            result = gradle.read_text(encoding="utf-8")
            self.assertIn("isCoreLibraryDesugaringEnabled = true", result)
            self.assertIn("sourceCompatibility = JavaVersion.VERSION_17", result)
            self.assertIn("targetCompatibility = JavaVersion.VERSION_17", result)
            self.assertIn(
                'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")',
                result,
            )
            self.assertEqual(result.count("coreLibraryDesugaring("), 1)

    def test_groovy_gradle_template_enables_desugaring(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle"
            gradle.write_text(
                "android {\n"
                "    compileOptions {\n"
                "        sourceCompatibility JavaVersion.VERSION_1_8\n"
                "        targetCompatibility JavaVersion.VERSION_1_8\n"
                "    }\n"
                "}\n"
                "dependencies {\n"
                "    implementation 'some:dependency:1.0'\n"
                "}\n",
                encoding="utf-8",
            )

            configure_android_project(android)
            result = gradle.read_text(encoding="utf-8")
            self.assertIn("coreLibraryDesugaringEnabled true", result)
            self.assertIn("sourceCompatibility JavaVersion.VERSION_17", result)
            self.assertIn("targetCompatibility JavaVersion.VERSION_17", result)
            self.assertIn(
                "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'",
                result,
            )

    def test_configuration_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle.kts"
            gradle.write_text(
                "android {\n"
                "    compileOptions {\n"
                "    }\n"
                "}\n"
                "dependencies {\n"
                "}\n",
                encoding="utf-8",
            )

            configure_android_project(android)
            configure_android_project(android)
            result = gradle.read_text(encoding="utf-8")
            self.assertEqual(result.count("isCoreLibraryDesugaringEnabled = true"), 1)
            self.assertEqual(result.count("coreLibraryDesugaring("), 1)

    def test_fails_when_compile_options_block_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            (app / "build.gradle.kts").write_text(
                "android {\n    defaultConfig { }\n}\n",
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                configure_android_project(android)


if __name__ == "__main__":
    unittest.main()
