import runpy
import tempfile
import unittest
from pathlib import Path

Scanner = runpy.run_path(str(Path(__file__).with_name("desktop-entries-index.py")))["Scanner"]


class IconPathsTest(unittest.TestCase):
    def test_filename_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as cache:
            scanner = Scanner(cache, icon_extensions=(".svg", ".png"))
            files = {"org.app.png": {"type": "regular"}, "org.app.svg": {"type": "regular"}}
            icons = {"type": "directory", "entries": files}
            share = {"type": "directory", "entries": {"icons": icons}}
            root = {"type": "directory", "entries": {"share": share}}
            scanner.listing = lambda _: {"root": root}
            self.assertEqual(scanner.icon_paths("hash", "org.app.png"), ["share/icons/org.app.png"])
            self.assertEqual(scanner.icon_paths("hash", "org.app.svg"), ["share/icons/org.app.svg"])
            self.assertEqual(scanner.icon_paths("hash", "org.app.gif"), [])
            files["org.app.png.svg"] = {"type": "regular"}
            self.assertEqual(
                scanner.icon_paths("hash", "org.app.png"), ["share/icons/org.app.png.svg"]
            )


if __name__ == "__main__":
    unittest.main()
