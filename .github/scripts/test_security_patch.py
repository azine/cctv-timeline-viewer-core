import unittest

from security_patch import patch


class SecurityPatchTest(unittest.TestCase):
    def test_uses_a_patch_covering_all_advisories(self):
        self.assertEqual(patch("1.2.1", [
            {"fix_versions": ["1.2.3", "2.0.0"]}, {"fix_versions": ["1.2.5"]},
        ]), "1.2.5")

    def test_refuses_unsafe_or_missing_fixes(self):
        for fixes in ([], ["1.2.1", "1.2.0"], ["1.2.4rc1"], ["1.3.0", "2.0.0"]):
            with self.assertRaises(ValueError):
                patch("1.2.1", [{"id": "example", "fix_versions": fixes}])


if __name__ == "__main__":
    unittest.main()
