import json
import runpy
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import Mock, call, patch

index = runpy.run_path(str(Path(__file__).with_name("desktop-entries-index.py")))
Scanner = index["Scanner"]


class LinkedIconsTest(unittest.TestCase):
    def scan(
        self, icon: str, links: dict[str, str], files: dict[str, bytes]
    ) -> tuple[str, bytes] | None:
        desktop = links.get("share", "share") + "/applications/app.desktop"
        members = {desktop: f"[Desktop Entry]\nName=App\nIcon={icon}\n".encode(), **files}
        root: dict[str, Any] = {"type": "directory", "entries": {}}
        for path in [*members, *links]:
            *parents, name = path.split("/")
            node = root
            for parent in parents:
                node = node["entries"].setdefault(parent, {"type": "directory", "entries": {}})
            node["entries"][name] = (
                {"type": "symlink", "target": links[path]} if path in links else {"type": "regular"}
            )

        responses = {
            "hash.ls": SimpleNamespace(content=json.dumps({"root": root}).encode()),
            "hash.narinfo": SimpleNamespace(text="URL: package.nar\nCompression: none"),
            "package.nar": SimpleNamespace(content=b"nar"),
        }

        def cat(command: list[str], capture_output: bool) -> SimpleNamespace:
            self.assertEqual(Path(command[-2]).read_bytes(), b"nar")
            return SimpleNamespace(returncode=0, stdout=members[command[-1].removeprefix("/")])

        with tempfile.TemporaryDirectory() as cache, patch("subprocess.run", cat):
            icons = Path(cache) / "icons"
            scanner = Scanner(cache, icon_dir=icons)
            scanner.get = responses.pop
            store = "/nix/store/hash-app"
            self.assertEqual(scanner.indexed_files(store), ["share/applications/app.desktop"])
            path_hash, inner = scanner.resolve(f"{store}/share/applications/app.desktop")
            entries = scanner.fetch_entries(path_hash, [inner])
            self.assertEqual(scanner.fetch_entries(path_hash, [inner]), entries)
            name = entries[inner]["iconFile"]
            if name is None:
                self.assertEqual(list(icons.iterdir()), [])
                return None
            return Path(name).suffix, (icons / name).read_bytes()

    def test_linked_share_and_theme(self) -> None:
        self.assertEqual(
            self.scan(
                "vpn",
                {"share": "lib/share", "lib/share/icons/theme": "../../theme"},
                {"lib/theme/apps/vpn.svg": b"<svg/>", "lib/share/pixmaps/vpn.png": b"png"},
            ),
            (".svg", b"<svg/>"),
        )

    def test_alias_rank_and_extension(self) -> None:
        self.assertEqual(
            self.scan(
                "sql",
                {
                    "share/icons/256x256/sql.png": "/nix/store/hash-app/lib/logo",
                    "lib/logo": "symbolic",
                },
                {"lib/symbolic": b"large", "share/icons/32x32/sql.png": b"small"},
            ),
            (".png", b"large"),
        )

    def test_filename_fallback(self) -> None:
        links = {"share/pixmaps/app.png": "../../logo"}
        self.assertEqual(self.scan("app.png", links, {"logo": b"png"}), (".png", b"png"))
        self.assertEqual(
            self.scan("app.png", links, {"logo": b"png", "share/icons/app.png.svg": b"svg"}),
            (".svg", b"svg"),
        )

    def test_directory_aliases_keep_distinct_ranks(self) -> None:
        self.assertEqual(
            self.scan(
                "app",
                {
                    "share/icons/symbolic": "../../theme",
                    "share/icons/128x128": "../../theme",
                    "theme/loop": "../share/icons",
                },
                {"theme/app.png": b"large", "share/pixmaps/32x32/app.png": b"small"},
            ),
            (".png", b"large"),
        )

    def test_relative_target_after_directory_link(self) -> None:
        self.assertEqual(
            self.scan(
                "app",
                {"share/icons/app.svg": "alias/../logo", "share/icons/alias": "../../lib/sub"},
                {"lib/sub/file": b"", "lib/logo": b"svg", "share/icons/logo": b"wrong"},
            ),
            (".svg", b"svg"),
        )

    def test_index_reused_for_one_output(self) -> None:
        icons = {"one.png": {"type": "regular"}, "two.svg": {"type": "regular"}}
        node = {"type": "directory", "entries": icons}
        for name in ("icons", "share"):
            node = {"type": "directory", "entries": {name: node}}
        with tempfile.TemporaryDirectory() as cache:
            scanner = Scanner(cache, icon_dir=Path(cache) / "icons")
            member = Mock(return_value=b"image")
            with patch.object(scanner, "listing", side_effect=[{"root": node}, {}]) as listing:
                scanner.read_icon("hash", "one", member)
                scanner.read_icon("hash", "two", member)
                listing.assert_called_once_with("hash")
                self.assertIsNone(scanner.read_icon("other", "one", member))
            self.assertEqual(
                member.call_args_list, [call("/share/icons/one.png"), call("/share/icons/two.svg")]
            )

    def test_directory_and_file_links_share_depth_limit(self) -> None:
        limit = index["MAX_SYMLINK_DEPTH"]
        links = {"share/icons": "../theme", "theme/app.png": "../link0"}
        links.update({f"link{i}": f"link{i + 1}" for i in range(limit - 3)})
        last = f"link{limit - 3}"
        self.assertEqual(self.scan("app", links, {last: b"png"}), (".png", b"png"))
        links[last] = "logo"
        self.assertIsNone(self.scan("app", links, {"logo": b"png"}))

    def test_invalid_links(self) -> None:
        links = {
            "share/icons/loop": ".",
            "share/icons/app.png": "app.png",
            "share/icons/app.svg": "/nix/store/other-app/logo",
            "share/icons/app.xpm": "../../../logo",
            "share/pixmaps/app.svg": "/etc/logo",
            "share/pixmaps/app.png": "missing",
            "unrelated": "/nix/store/other-app/share/icons",
        }
        files = {"logo": b"x", "etc/logo": b"x"}
        self.assertIsNone(self.scan("app", links, files))


if __name__ == "__main__":
    unittest.main()
