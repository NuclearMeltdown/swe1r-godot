"""RacerTab decoding uses synthetic strings; no original localized text is embedded."""
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("import_texts", Path(__file__).parents[1] / "import_texts.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class RacerTabTest(unittest.TestCase):
    def test_plain_and_rcne_have_the_same_keys_and_unicode(self):
        plain = b"screentext_0007\tGr\\374n\\nNeu\r\nMONDOTEXT_H_0012\t\xc4\xd6\xdc\xdf\r\nCREDITS_H_0000\tName\r\n"
        encoded = b"RCNE" + bytes(value ^ 0xdd for value in plain)
        texts = module.read_tab(plain)
        self.assertEqual(module.read_tab(encoded), texts)
        self.assertEqual(texts["T7"], "Grün\nNeu")
        self.assertEqual(texts["M12"], "ÄÖÜß")
        self.assertEqual(texts["CREDITS_H_0000"], "Name")

    def test_escape_formats_and_native_empty_value_fallback(self):
        self.assertEqual(module.unescape(br'\x41\101\q\t\\\"'), b'A Aq\t\\"'.replace(b' ', b''))
        self.assertNotIn("T8", module.read_tab(b"SCREENTEXT_8\t\r\n"))
        self.assertEqual(module.read_tab(b"KEY\\tValue"), {"KEY": "Value"})


if __name__ == "__main__":
    unittest.main()
