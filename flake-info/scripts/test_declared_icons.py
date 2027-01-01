import runpy
import shutil
import tempfile
import unittest
from pathlib import Path

index = runpy.run_path(str(Path(__file__).with_name("desktop-entries-index.py")))
declared_icon = index["declared_icon"]
LAUNCHER = "[Desktop Entry]\nType=Application\nName=App\nExec=run %U\n"


class DeclaredIconsTest(unittest.TestCase):
    def test_only_main_icon(self) -> None:
        actions = "\n[Desktop Action Open]\nIcon=other\n"
        self.assertEqual(
            declared_icon(LAUNCHER + "Icon=org.example.App" + actions), "org.example.App"
        )
        for extra in (
            actions,
            "Icon[en]=localized",
            "Icon=",
            "Icon=/store/app.svg",
            "Icon=first\nIcon=second",
            "Hidden=true\nIcon=app",
            "NoDisplay=true\nIcon=app",
            "TryExec=run\nIcon=app",
            "OnlyShowIn=GNOME;\nIcon=app",
            "NotShowIn=KDE;\nIcon=app",
        ):
            with self.subTest(extra=extra):
                self.assertIsNone(declared_icon(LAUNCHER + extra))
        self.assertIsNone(declared_icon("[Desktop Entry]\nType=Application\nName=App\nIcon=app"))

    @unittest.skipUnless(shutil.which("nix-instantiate"), "requires Nix")
    def test_declarations_on_cache_misses(self) -> None:
        fixture = """
        { system, config }:
        assert system == "x86_64-linux";
        let
          item.text = "[Desktop Entry]\\nType=Application\\nName=App\\nExec=run\\nIcon=theme";
          copyDesktopItems.name = "copy-hook";
          other = { name = "other"; outPath = throw "unrelated"; };
          plural = { desktopItems = [ item ]; nativeBuildInputs = [ other copyDesktopItems ]; };
        in {
          inherit copyDesktopItems plural;
          lib = {
            inherit (builtins) concatMap concatStringsSep;
            importJSON = path: builtins.fromJSON (builtins.readFile path);
            attrByPath = path: default: set: set.${builtins.head path} or default;
            meta.availableOn = platform: pkg: platform == system;
          };
          stdenv.hostPlatform = system;
          missing.desktopItems = [ item ];
          disabled = plural // { dontCopyDesktopItems = true; };
          skipped = plural // { dontInstall = true; };
          singular.desktopItem = item;
          multiple = plural // { desktopItems = [ item item ]; };
          conflict = plural // { desktopItem = { text = "other"; }; };
          unused = plural // {
            buildCommand = "copyDesktopItems";
            meta = { hydraPlatforms = []; mainProgram = "server"; };
            outputs = [ "out" ];
            out.outPath = "/nix/store/server";
          };
          broken.desktopItem.text = throw "unavailable";
          built.desktopItem = item;
        }
        """
        names = [
            "plural",
            "singular",
            "missing",
            "disabled",
            "skipped",
            "multiple",
            "conflict",
            "unused",
            "broken",
            "built",
        ]
        packages = {f"{name}.x86_64-linux": {"status": "not-built"} for name in names}
        packages["built.x86_64-linux"]["status"] = "no-entries"
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "default.nix").write_text(fixture)
            index["add_declared_icons"](packages, tmp, "x86_64-linux", 3)
            wrappers = index["eval_packages"](tmp, [["unused"]], "x86_64-linux", 3)
            self.assertEqual(list(wrappers), [("unused.x86_64-linux", ["/nix/store/server"])])
        for name in names:
            expected = "theme" if name in ("plural", "singular") else None
            self.assertEqual(packages[f"{name}.x86_64-linux"].get("fallbackIcon"), expected, name)
