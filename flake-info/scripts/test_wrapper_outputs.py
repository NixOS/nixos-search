import json
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch

read_outpaths = runpy.run_path(str(Path(__file__).with_name("desktop-entries-index.py")))[
    "read_outpaths"
]


class WrapperOutputsTest(unittest.TestCase):
    def test_only_missing_attributes_per_system(self) -> None:
        linux = "x86_64-linux"
        arm = "aarch64-linux"
        paths = [["group", "app"], ["other"]]

        def fake_nix(command: list[str], *, optional: bool = False) -> str:
            self.assertFalse(optional)
            if "result" in command:
                return json.dumps({"paths": paths})
            if command[0] == "nix-env":
                return (
                    f"group.app.{arm} /nix/store/a-app\n"
                    f"other.{arm} /nix/store/b-other\n"
                    f"other.{linux} /nix/store/c-other\n"
                )
            self.assertEqual(command[command.index("system") + 1], linux)
            batch = Path(command[command.index("paths") + 1])
            self.assertEqual(json.loads(batch.read_text()), [["group", "app"]])
            return json.dumps({f"group.app.{linux}": ["/nix/store/d-app", "/nix/store/e-data"]})

        with patch.dict(read_outpaths.__globals__, run_nix=fake_nix):
            outputs = read_outpaths(nixpkgs="/example", systems=f"{linux}, {arm}")
        self.assertEqual(len(outputs), 4)
        self.assertEqual(outputs[f"group.app.{arm}"], ["/nix/store/a-app"])
        self.assertEqual(outputs[f"group.app.{linux}"], ["/nix/store/d-app", "/nix/store/e-data"])


if __name__ == "__main__":
    unittest.main()
