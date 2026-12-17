#!/usr/bin/env python3
import json
import tempfile
import unittest
from pathlib import Path

from configure_firebase_android import configure_firebase_android


def make_project(root: Path, kotlin: bool = True, package_name: str = "com.qamvio.qamvio_seller"):
    seller = root / "seller_app"
    android = seller / "android"
    app = android / "app"
    (seller / "firebase").mkdir(parents=True)
    (app / "src" / "main").mkdir(parents=True)
    settings_name = "settings.gradle.kts" if kotlin else "settings.gradle"
    app_name = "build.gradle.kts" if kotlin else "build.gradle"
    if kotlin:
        (android / settings_name).write_text(
            'pluginManagement { }\nplugins {\n    id("dev.flutter.flutter-plugin-loader") version "1.0.0"\n}\n',
            encoding="utf-8",
        )
        (app / app_name).write_text(
            'plugins {\n    id("com.android.application")\n}\nandroid { }\n',
            encoding="utf-8",
        )
    else:
        (android / settings_name).write_text(
            'pluginManagement { }\nplugins {\n    id "dev.flutter.flutter-plugin-loader" version "1.0.0"\n}\n',
            encoding="utf-8",
        )
        (app / app_name).write_text(
            'plugins {\n    id "com.android.application"\n}\nandroid { }\n',
            encoding="utf-8",
        )
    (app / "src" / "main" / "AndroidManifest.xml").write_text(
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <application android:label="QAMVIO SELLER" />\n'
        '</manifest>\n',
        encoding="utf-8",
    )
    config = {
        "project_info": {"project_id": "qamvio"},
        "client": [{
            "client_info": {
                "android_client_info": {"package_name": package_name}
            }
        }],
    }
    (seller / "firebase" / "google-services.json").write_text(
        json.dumps(config), encoding="utf-8"
    )
    return android


class ConfigureFirebaseAndroidTests(unittest.TestCase):
    def test_kotlin_gradle_project_is_configured(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = make_project(Path(tmp), kotlin=True)
            configure_firebase_android(android)
            settings = (android / "settings.gradle.kts").read_text()
            app = (android / "app" / "build.gradle.kts").read_text()
            manifest = (android / "app" / "src" / "main" / "AndroidManifest.xml").read_text()
            self.assertIn('id("com.google.gms.google-services") version "4.4.4" apply false', settings)
            self.assertIn('id("com.google.gms.google-services")', app)
            self.assertLess(app.index('id("com.android.application")'), app.index('id("com.google.gms.google-services")'))
            self.assertIn("android.permission.POST_NOTIFICATIONS", manifest)
            self.assertTrue((android / "app" / "google-services.json").is_file())

    def test_groovy_gradle_project_is_configured(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = make_project(Path(tmp), kotlin=False)
            configure_firebase_android(android)
            settings = (android / "settings.gradle").read_text()
            app = (android / "app" / "build.gradle").read_text()
            self.assertIn('id "com.google.gms.google-services" version "4.4.4" apply false', settings)
            self.assertIn('id "com.google.gms.google-services"', app)
            self.assertLess(app.index('id "com.android.application"'), app.index('id "com.google.gms.google-services"'))

    def test_mismatched_package_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = make_project(Path(tmp), package_name="com.example.wrong")
            with self.assertRaises(ValueError):
                configure_firebase_android(android)

    def test_configuration_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = make_project(Path(tmp))
            configure_firebase_android(android)
            configure_firebase_android(android)
            settings = (android / "settings.gradle.kts").read_text()
            self.assertEqual(settings.count("com.google.gms.google-services"), 1)


if __name__ == "__main__":
    unittest.main()
