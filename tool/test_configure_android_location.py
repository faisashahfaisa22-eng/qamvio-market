import unittest

from configure_android_location import PERMISSIONS, patch_manifest

SAMPLE = """<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="x"/>
</manifest>
"""


class PatchManifestTest(unittest.TestCase):
    def test_adds_all_permissions_before_application(self):
        out = patch_manifest(SAMPLE)
        for p in PERMISSIONS:
            self.assertIn(f'android:name="{p}"', out)
        self.assertLess(out.index("uses-permission"), out.index("<application"))

    def test_is_idempotent(self):
        once = patch_manifest(SAMPLE)
        self.assertEqual(once, patch_manifest(once))

    def test_keeps_existing_permission_without_duplicating(self):
        pre = SAMPLE.replace(
            "<application",
            '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>\n<application',
        )
        out = patch_manifest(pre)
        self.assertEqual(out.count("ACCESS_FINE_LOCATION"), 1)

    def test_rejects_non_manifest(self):
        with self.assertRaises(ValueError):
            patch_manifest("<nope/>")


if __name__ == "__main__":
    unittest.main()
