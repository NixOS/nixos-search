import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import patch

index = runpy.run_path(str(Path(__file__).with_name("desktop-entries-index.py")))
desktop = "/share/applications/app.desktop"
picture = "/share/pixmaps/app.png"


def store(letter: str, name: str = "app") -> str:
    return "/nix/store/" + letter * 32 + "-" + name


class StoreIconsTest(unittest.TestCase):
    def setUp(self) -> None:
        self.work = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.images = self.work / "images"
        self.responses: dict[str, SimpleNamespace] = {}
        self.members: dict[tuple[str, str], bytes] = {}
        self.requests: list[str] = []

    def output(self, path: str, files: dict[str, bytes | str]) -> str:
        key = Path(path).name[:32]
        root: dict[str, Any] = {}
        for inner, value in files.items():
            node = root
            for name in Path(inner).parts[1:]:
                node["type"] = "directory"
                node = node.setdefault("entries", {}).setdefault(name, {})
            if isinstance(value, str):
                node.update(type="symlink", target=value)
            else:
                node.update(type="regular")
                self.members[key, inner] = value
        self.responses[key + ".ls"] = SimpleNamespace(content=json.dumps({"root": root}).encode())
        self.responses[key + ".narinfo"] = SimpleNamespace(
            text=f"StorePath: {path}\nURL: nar/{key}\nCompression: none"
        )
        self.responses["nar/" + key] = SimpleNamespace(content=key.encode())
        return path

    def scan(self, paths: str, images: bool = True) -> dict[str, Any]:
        def get(scanner: object, name: str) -> SimpleNamespace | None:
            self.requests.append(name)
            return self.responses.get(name)

        def cat(command: list[str], capture_output: bool) -> SimpleNamespace:
            self.assertEqual(command[:-2], [*index["NIX"], "nar", "cat"])
            data = self.members.get((Path(command[-2]).read_text(), command[-1]))
            return SimpleNamespace(returncode=int(data is None), stdout=data)

        inputs = self.work / "paths"
        inputs.write_text(paths)
        result = self.work / "result"
        args = ["index", "--outpaths", inputs, "--cache-dir", self.work, "--output", result]
        if images:
            args.extend(["--icon-dir", self.images])
        with (
            patch.object(sys, "argv", list(map(str, args))),
            patch.object(index["Scanner"], "get", get),
            patch("subprocess.run", cat),
            patch.dict(index["main"].__globals__, log=lambda *args: None),
        ):
            index["main"]()
        return json.loads(result.read_text())["packages"]

    def test_shared_desktop(self) -> None:
        item = self.output(store("d"), {desktop: b"[Desktop Entry]\nIcon=app"})
        link = {"/share/applications": item + "/share/applications"}
        a = self.output(store("a"), {**link, picture: b"first"})
        b = self.output(store("b"), {**link, picture: b"second"})
        c = self.output(store("c"), {**link, "/share/pixmaps/other.png": b"other"})
        unrelated = self.output(store("f"), {picture: b"unrelated"})
        paths = f"a {a}\nb {b}\nc {c} {unrelated}\nalias {a}\nambiguous {a} {b}"
        packages = self.scan(paths)
        for attr, data in [("a", b"first"), ("b", b"second")]:
            self.assertEqual((self.images / packages[attr]["icons"]["app"]).read_bytes(), data)
        self.assertEqual(packages["a"], packages["alias"])
        self.assertEqual(packages["c"]["icons"], {})
        self.assertEqual(packages["ambiguous"]["icons"], {})
        self.assertCountEqual(self.downloads(), ["a", "b", "d"])
        self.assertEqual(self.scan(paths), packages)
        self.assertEqual(len(self.downloads()), 3)
        (self.images / packages["a"]["icons"]["app"]).unlink()
        self.requests.clear()
        self.assertEqual(self.scan(paths), packages)
        self.assertEqual(self.downloads(), ["a"])

    def downloads(self) -> list[str]:
        return [name[4] for name in self.requests if name.startswith("nar/")]

    def test_primary_wins(self) -> None:
        entry = b"[Desktop Entry]\nIcon=app"
        item = self.output(store("d"), {desktop: entry})
        wrapper = self.output(store("a"), {desktop: item + desktop, picture: b"wrapper"})
        primary = self.output(store("b"), {desktop: entry, picture: b"primary"})
        packages = self.scan(f"app {wrapper} {primary}")
        self.assertEqual((self.images / packages["app"]["icons"]["app"]).read_bytes(), b"primary")
        self.assertCountEqual(self.downloads(), ["b", "d"])

    def test_unreadable_primary_uses_wrapper_once(self) -> None:
        second = "/share/applications/second.desktop"
        item = self.output(
            store("d"),
            {
                desktop: b"[Desktop Entry]\nIcon=app",
                second: b"[Desktop Entry]\nIcon=other",
                picture: b"unreadable",
            },
        )
        del self.members["d" * 32, picture]
        wrapper = self.output(
            store("a"),
            {
                desktop: item + desktop,
                second: item + second,
                picture: b"shared",
                "/share/pixmaps/other.png": b"shared",
            },
        )
        packages = self.scan(f"wrapper {wrapper}\noriginal {item}")
        icons = packages["wrapper"]["icons"]
        self.assertEqual(set(icons), {"app", "other"})
        self.assertEqual(icons["app"], icons["other"])
        self.assertEqual(packages["original"]["icons"], {})
        self.assertCountEqual(self.downloads(), ["a", "d"])

    def test_incomplete_narinfo_retries_only_icon(self) -> None:
        root = self.output(store("b", "image.png"), {"/": b"image"})
        app = self.output(store("a"), {desktop: f"[Desktop Entry]\nIcon={root}".encode()})
        info = self.responses["b" * 32 + ".narinfo"]
        complete = info.text
        info.text = f"StorePath: {root}"
        self.assertEqual(self.scan(f"app {app}")["app"]["icons"], {})
        self.assertEqual(self.downloads(), ["a"])
        info.text = complete
        self.assertIn(root, self.scan(f"app {app}")["app"]["icons"])
        self.assertEqual(self.downloads(), ["a", "b"])

    def test_linked_icons_share_target_and_keep_alias_rank(self) -> None:
        images = self.output(store("b"), {"/symbolic": b"large", "/logo": b"vector"})
        theme = self.output(
            store("c"),
            {
                "/theme/256x256/app.png": "../../../" + Path(images).name + "/symbolic",
                "/other": images + "/logo",
            },
        )
        unrelated = self.output(store("d"), {"/unused": b"unused"})
        app = self.output(
            store("a"),
            {
                desktop: b"[Desktop Entry]\nIcon=app",
                "/share/applications/other.desktop": b"[Desktop Entry]\nIcon=other.svg",
                "/share/icons": theme + "/theme",
                "/share/pixmaps/32x32/app.png": b"small",
                "/share/pixmaps/other.svg": theme + "/other",
                "/share/pixmaps/unused.svg": unrelated + "/unused",
            },
        )
        packages = self.scan(f"app {app}")
        icons = packages["app"]["icons"]
        self.assertEqual((self.images / icons["app"]).read_bytes(), b"large")
        self.assertTrue(icons["other.svg"].endswith(".svg"))
        self.assertEqual((self.images / icons["other.svg"]).read_bytes(), b"vector")
        self.assertEqual(self.scan(f"app {app}"), packages)
        self.assertCountEqual(self.downloads(), ["a", "b"])

    def test_linked_wrapper_skips_unavailable_target(self) -> None:
        item = self.output(store("d"), {desktop: b"[Desktop Entry]\nIcon=app"})
        missing = self.output(store("b"), {"/logo": b"missing"})
        del self.responses["b" * 32 + ".narinfo"]
        target = self.output(store("c"), {"/": b"image"})
        wrapper = self.output(
            store("a"),
            {
                desktop: item + desktop,
                "/share/icons/app.svg": missing + "/logo",
                picture: target,
            },
        )
        icons = self.scan(f"app {wrapper}")["app"]["icons"]
        self.assertEqual((self.images / icons["app"]).read_bytes(), b"image")
        self.assertCountEqual(self.downloads(), ["c", "d"])

    def test_link_cycles_and_invalid_targets(self) -> None:
        other = self.output(
            store("b"),
            {"/theme/app.png": store("a") + picture, "/theme/loop": store("a") + "/share/icons"},
        )
        app = self.output(
            store("a"),
            {
                desktop: b"[Desktop Entry]\nIcon=app",
                "/share/icons": other + "/theme",
                picture: other + "/theme/app.png",
                "/share/pixmaps/app.svg": store("c") + "/missing",
                "/share/pixmaps/outside": "../../../../store/" + Path(store("d")).name,
                "/share/pixmaps/bad": "/nix/store/invalid-name/logo",
            },
        )
        self.assertEqual(self.scan(f"app {app}")["app"]["icons"], {})
        self.assertEqual(self.downloads(), ["a"])
        self.assertEqual(self.requests.count("b" * 32 + ".ls"), 1)
        self.assertIn("c" * 32 + ".ls", self.requests)
        self.assertNotIn("d" * 32 + ".ls", self.requests)
        self.assertNotIn("invalid.ls", self.requests)

    def test_linked_listing_budget_counts_misses(self) -> None:
        limit = index["MAX_ICON_OUTPUTS"]
        links = {f"/share/icons/{i}": f"/nix/store/{i:032d}-theme/icons" for i in range(limit + 5)}
        app = self.output(
            store("a"), {desktop: b"[Desktop Entry]\nIcon=app", **links, picture: b"local"}
        )
        icons = self.scan(f"app {app}")["app"]["icons"]
        self.assertEqual((self.images / icons["app"]).read_bytes(), b"local")
        self.assertEqual(sum(name.endswith(".ls") for name in self.requests), limit + 1)
        self.assertEqual(self.downloads(), ["a"])

    def test_absolute_icons(self) -> None:
        root = self.output(store("b", "image.png"), {"/": b"root"})
        nested = self.output(store("c"), {picture: b"nested"}) + picture
        self.output(store("j", "real.png"), {"/": b"wrong"})
        cycle = store("k") + picture
        self.output(store("k"), {picture: cycle})
        icons = [
            root,
            root,
            nested,
            cycle,
            store("j", "wrong.png"),
            "/tmp/image.png",
            store("p") + "/../image.png",
            store("e") + "/image.png",
            store("f") + "//image.png",
            store("g") + "/missing.png",
            store("h", "image.txt"),
            "/nix/store/bad-image.png",
        ]
        app = self.output(
            store("a"),
            {
                f"/share/applications/{i}.desktop": f"[Desktop Entry]\nIcon={icon}".encode()
                for i, icon in enumerate(icons)
            },
        )
        wrapper = self.output(store("m"), {"/share/applications": app + "/share/applications"})
        paths = f"app {wrapper}"
        self.assertEqual(self.scan(paths, images=False)["app"]["icons"], {})
        self.assertFalse(any(name.startswith("b") for name in self.requests))
        self.requests.clear()
        files = self.scan(paths)["app"]["icons"]
        self.assertEqual(set(files), {root, nested})
        for icon, data in [(root, b"root"), (nested, b"nested")]:
            self.assertTrue(files[icon].endswith(".png"))
            self.assertEqual((self.images / files[icon]).read_bytes(), data)
        self.assertCountEqual(self.downloads(), ["a", "b", "c"])
        self.assertFalse(
            any(name.startswith(("bad", "e", "p", "f", "h")) for name in self.requests)
        )


if __name__ == "__main__":
    unittest.main()
