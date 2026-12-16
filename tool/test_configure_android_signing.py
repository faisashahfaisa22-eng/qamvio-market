import base64
import stat
import tempfile
import unittest
from pathlib import Path

from configure_android_signing import configure_android_signing


class AndroidSigningConfigurationTests(unittest.TestCase):
    def env(self):
        return {
            "ANDROID_KEYSTORE_BASE64": base64.b64encode(b"test-keystore-bytes").decode(),
            "ANDROID_KEYSTORE_PASSWORD": "store-password",
            "ANDROID_KEY_ALIAS": "qamvio-upload",
            "ANDROID_KEY_PASSWORD": "key-password",
        }

    def test_configures_kotlin_gradle_release_signing(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle.kts"
            gradle.write_text(
                'plugins {\n    id("com.android.application")\n}\n'
                'android {\n    buildTypes {\n        release {\n'
                '            signingConfig = signingConfigs.getByName("debug")\n'
                '        }\n    }\n}\n',
                encoding="utf-8",
            )
            configure_android_signing(android, self.env())
            configured = gradle.read_text(encoding="utf-8")
            self.assertIn('create("release")', configured)
            self.assertTrue(configured.startswith("import java.io.FileInputStream\\nimport java.util.Properties\\n"))
            self.assertIn("keystoreProperties.load(FileInputStream(keystorePropertiesFile))", configured)
            self.assertIn('signingConfig = signingConfigs.getByName("release")', configured)
            self.assertEqual((app / "upload-keystore.jks").read_bytes(), b"test-keystore-bytes")
            self.assertIn("keyAlias=qamvio-upload", (android / "key.properties").read_text())

    def test_configures_groovy_gradle_release_signing(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            gradle = app / "build.gradle"
            gradle.write_text(
                "plugins {\n    id 'com.android.application'\n}\n"
                "android {\n    buildTypes {\n        release {\n"
                "            signingConfig signingConfigs.debug\n"
                "        }\n    }\n}\n",
                encoding="utf-8",
            )
            configure_android_signing(android, self.env())
            configured = gradle.read_text(encoding="utf-8")
            self.assertIn("signingConfigs {", configured)
            self.assertIn("signingConfig signingConfigs.release", configured)

    def test_signing_materials_are_owner_read_write_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            android = Path(tmp)
            app = android / "app"
            app.mkdir()
            (app / "build.gradle.kts").write_text(
                'plugins {\n    id("com.android.application")\n}\n'
                'android {\n    buildTypes {\n        release {\n'
                '        }\n    }\n}\n',
                encoding="utf-8",
            )
            configure_android_signing(android, self.env())

            self.assertEqual(stat.S_IMODE((app / "upload-keystore.jks").stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE((android / "key.properties").stat().st_mode), 0o600)

    def test_rejects_missing_secrets(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "Missing required"):
                configure_android_signing(Path(tmp), {})

    def test_rejects_invalid_base64(self):
        env = self.env()
        env["ANDROID_KEYSTORE_BASE64"] = "not valid base64!"
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "not valid base64"):
                configure_android_signing(Path(tmp), env)


if __name__ == "__main__":
    unittest.main()
