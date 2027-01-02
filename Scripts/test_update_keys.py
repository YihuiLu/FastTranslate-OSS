"""Keep release signing and all client pins in sync. / 核对签发公钥与三端内置公钥一致。"""
import base64
import re
import subprocess
import unittest

from beta import ROOT


class UpdateKeysTests(unittest.TestCase):
    def test_all_pins(self):
        key = ROOT / "Service/feed-public.txt"
        for file, form in [
            ("Android/app/src/main/java/com/fasttranslate/mobile/AndroidRelease.java", "-pubout"),
            ("Windows/SelectionProbe/ReleaseUpdate.cs", "-pubout"),
            ("Sources/FastTranslate/UpdateManifest.swift", "-RSAPublicKey_out"),
        ]:
            with self.subTest(file=file):
                der = subprocess.check_output(["openssl", "rsa", "-pubin", "-in", key, form, "-outform", "DER"],
                                              stderr=subprocess.DEVNULL)
                source = re.sub(r'"\s*\+\s*"', '', (ROOT / file).read_text(encoding="utf-8"))
                self.assertIn(base64.b64encode(der).decode(), source)
