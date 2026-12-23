import runpy
import tempfile
import unittest
from pathlib import Path
from typing import Any

Scanner = runpy.run_path(str(Path(__file__).with_name("desktop-entries-index.py")))["Scanner"]


class DirectoryLinksTest(unittest.TestCase):
    def test_discover_and_resolve(self) -> None:
        with tempfile.TemporaryDirectory() as cache:
            scanner = Scanner(cache)
            wrapped = "/nix/store/target-app"
            wrapper = "/nix/store/wrapper-app"
            share = {"type": "symlink", "target": "../target-app/share"}
            apps = {
                "type": "directory",
                "entries": {"app.desktop": {"type": "regular"}, "skip.txt": {"type": "regular"}},
            }
            target = {
                "type": "directory",
                "entries": {
                    "applications": apps,
                    "metainfo": {"type": "directory", "entries": {"app.xml": {"type": "regular"}}},
                },
            }
            listings: dict[str, Any] = {
                k: {"root": {"type": "directory", "entries": {"share": v}}}
                for k, v in [("target", target), ("wrapper", share)]
            }
            scanner.listing = listings.get
            desktop = "share/applications/app.desktop"
            self.assertEqual(scanner.indexed_files(wrapper), [desktop, "share/metainfo/app.xml"])
            self.assertEqual(scanner.resolve(f"{wrapper}/{desktop}"), ("target", "/" + desktop))
            self.assertIsNone(scanner.resolve(f"{wrapper}/share/applications"))
            link = {"type": "symlink", "target": wrapped + "/share/applications"}
            listings["wrapper"]["root"]["entries"]["share"] = {
                "type": "directory",
                "entries": {"applications": link},
            }
            self.assertEqual(scanner.indexed_files(wrapper), [desktop])
            for dest in ("/outside", "/nix/store/missing-app", wrapper + "/share/applications"):
                link["target"] = dest
                self.assertEqual(scanner.indexed_files(wrapper), [])


if __name__ == "__main__":
    unittest.main()
