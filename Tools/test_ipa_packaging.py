import datetime
from pathlib import Path
import plistlib
import tempfile
import unittest
import zipfile

from ipa_packaging import compatible_build_version, next_build_version, validate_unsigned_ipa, write_unsigned_ipa


class IPAPackagingTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.app = self.root / "BitchPlay.app"
        self.app.mkdir()
        info = {"CFBundleVersion": "1031.2.30", "CFBundleIdentifier": "com.music.bitchplay.ios",
                "CFBundleExecutable": "BitchPlay", "CFBundlePackageType": "APPL",
                "CFBundleSupportedPlatforms": ["iPhoneOS"], "MinimumOSVersion": "17.0"}
        (self.app / "Info.plist").write_bytes(plistlib.dumps(info))
        binary = self.app / "BitchPlay"
        binary.write_bytes(b"\xcf\xfa\xed\xfe" + bytes(64))
        binary.chmod(0o755)
        (self.app / "Frameworks/Audio.framework").mkdir(parents=True)
        (self.app / "Frameworks/Audio.framework/Audio").write_bytes(b"framework")
        self.ipa = self.root / "test.ipa"

    def testPackageIncludesExplicitParentsAndPreservesExecutablePermissions(self):
        write_unsigned_ipa(self.app, self.ipa)
        report = validate_unsigned_ipa(self.ipa)
        self.assertEqual(report["build"], "1031.2.30")
        with zipfile.ZipFile(self.ipa) as bundle:
            self.assertEqual(bundle.namelist()[:2], ["Payload/", "Payload/BitchPlay.app/"])
            self.assertIn("Payload/BitchPlay.app/Frameworks/Audio.framework/", bundle.namelist())
            self.assertTrue(bundle.getinfo("Payload/BitchPlay.app/BitchPlay").external_attr >> 16 & 0o111)

    def testBuildVersionsStayCompatibleAndSupersedeTheMalformedDistributedVersion(self):
        now = datetime.datetime(2026, 10, 31, 0, 22, 50)
        prior = ["1030.02.47", "1031.00.0046", "1031.00.1439"]
        value = next_build_version(now, prior)
        self.assertTrue(compatible_build_version(value))
        self.assertGreater(tuple(map(int, value.split("."))), (1031, 0, 1439))
        self.assertEqual(next_build_version(now, ["1031.99.99"]), "1032.0.0")
        self.assertEqual(next_build_version(now, ["1031.0.22"]), "1031.0.23")
        for invalid in ["1031.00.1439", "1031.0.123", "10000.0.1", "1.0.0-beta", "1.2.3.4"]:
            self.assertFalse(compatible_build_version(invalid))

    def testMissingDirectoryEntriesAreRejected(self):
        with zipfile.ZipFile(self.ipa, "w") as bundle:
            for path in self.app.rglob("*"):
                if path.is_file():
                    bundle.write(path, "Payload/BitchPlay.app/" + path.relative_to(self.app).as_posix())
        with self.assertRaisesRegex(ValueError, "Explicit Payload"):
            validate_unsigned_ipa(self.ipa)

    def testMalformedVersionAndNonExecutableApplicationAreRejected(self):
        info = plistlib.loads((self.app / "Info.plist").read_bytes())
        info["CFBundleVersion"] = "1031.00.1439"
        (self.app / "Info.plist").write_bytes(plistlib.dumps(info))
        write_unsigned_ipa(self.app, self.ipa)
        with self.assertRaisesRegex(ValueError, "CFBundleVersion"):
            validate_unsigned_ipa(self.ipa)
        info["CFBundleVersion"] = "1031.2.31"
        (self.app / "Info.plist").write_bytes(plistlib.dumps(info))
        (self.app / "BitchPlay").chmod(0o644)
        write_unsigned_ipa(self.app, self.ipa)
        with self.assertRaisesRegex(ValueError, "executable permission"):
            validate_unsigned_ipa(self.ipa)

    def testDuplicateEntriesAndUnexpectedSignaturesAreRejected(self):
        write_unsigned_ipa(self.app, self.ipa)
        with zipfile.ZipFile(self.ipa, "a") as bundle:
            bundle.writestr("Payload/BitchPlay.app/embedded.mobileprovision", b"stale profile")
        with self.assertRaisesRegex(ValueError, "unsigned package"):
            validate_unsigned_ipa(self.ipa)
        write_unsigned_ipa(self.app, self.ipa)
        with zipfile.ZipFile(self.ipa, "a") as bundle:
            bundle.writestr("Payload/BitchPlay.app/Info.plist", b"duplicate")
        with self.assertRaisesRegex(ValueError, "Duplicate ZIP"):
            validate_unsigned_ipa(self.ipa)


if __name__ == "__main__":
    unittest.main()
