{
  pkgs,
  flake-schemas,
}:

let
  inherit (pkgs) lib;
  runTestCase =
    {
      name,
      flakeUri ? null,
      expectedOutput,
    }:
    let
      # Evaluate flake_info.nix with the test flake
      actualOutput =
        (import ../flake_info.nix {
          inherit flake-schemas;
          targetFlake = flakeUri;
          nixpkgsFlake = pkgs;
        }).all;

      sortByKey = lib.sort (
        a: b:
        let
          keyA = a.attribute_name or a.name;
          keyB = b.attribute_name or b.name;
        in
        keyA < keyB
      );

      rmDerivationHash =
        entry:
        if entry.entry_type == "app" && lib.hasAttr "bin" entry then
          entry
          // {
            # the bin field contains a derivation with a hash that changes on each eval
            # e.g "/nix/store/sqw9kyl8zrfnkklb3vp6gji9jw9qfgb5-hello-2.12.2/bin/hello"
            # replace to "hello-2.12.2/bin/hello" for stable comparison
            bin =
              let
                # Remove /nix/store/ and the hash (32 chars) from the path
                stripStoreHash =
                  s:
                  if lib.hasPrefix "/nix/store/" s then
                    lib.substring (lib.stringLength "/nix/store/" + 32 + 1) (
                      lib.stringLength s - (lib.stringLength "/nix/store/" + 32 + 1)
                    ) s
                  else
                    s;
              in
              stripStoreHash entry.bin;

          }
        else
          entry;

      sortedExpected = sortByKey (map rmDerivationHash expectedOutput);
      sortedActual = sortByKey (map rmDerivationHash actualOutput);

      passed = sortedExpected == sortedActual;

      # Build maps for comparison
      expectedMap = lib.listToAttrs (
        map (e: {
          name = e.attribute_name or e.name;
          value = e;
        }) sortedExpected
      );
      actualMap = lib.listToAttrs (
        map (e: {
          name = e.attribute_name or e.name;
          value = e;
        }) sortedActual
      );

      # Find differences
      expectedKeys = lib.attrNames expectedMap;
      actualKeys = lib.attrNames actualMap;

      missingKeys = lib.filter (k: !(actualMap ? ${k})) expectedKeys;
      extraKeys = lib.filter (k: !(expectedMap ? ${k})) actualKeys;
      commonKeys = lib.filter (k: expectedMap ? ${k} && actualMap ? ${k}) expectedKeys;
      mismatchedKeys = lib.filter (k: expectedMap.${k} != actualMap.${k}) commonKeys;
    in
    {
      inherit
        name
        passed
        sortedExpected
        sortedActual
        missingKeys
        extraKeys
        mismatchedKeys
        expectedMap
        actualMap
        ;
    };

  testCases =
    let
      readExpected = file: lib.fromJSON (lib.readFile file);
    in
    [
      {
        name = "basic-flake";
        flakeUri = "path:${toString ./basic-flake}";
        expectedOutput = readExpected ./expected-outputs/basic-flake.json;
      }
      {
        name = "hydra";
        flakeUri = "github:NixOS/hydra/241ab718002ca5740b7e3f659d0fbd483ab40523";
        expectedOutput = readExpected ./expected-outputs/hydra.json;
      }
      {
        name = "agenix";
        flakeUri = "github:ryantm/agenix/fcdea223397448d35d9b31f798479227e80183f6";
        expectedOutput = readExpected ./expected-outputs/agenix.json;
      }
      {
        name = "deploy-rs";
        flakeUri = "github:serokell/deploy-rs/9c870f63e28ec1e83305f7f6cb73c941e699f74f";
        expectedOutput = readExpected ./expected-outputs/deploy-rs.json;
      }
    ];

  results = map runTestCase testCases;

  flakeInfo = import ../flake_info.nix {
    inherit flake-schemas;
    nixpkgsFlake = pkgs;
  };

  moduleOfPackageOption =
    name: text:
    flakeInfo.moduleOfPackageOption {
      inherit name;
      default.text = text;
    };

  # Entries of a set of modules, from their options as `{ <file> = [ <name> ]; }`.
  moduleEntries =
    { files, meta }:
    map (entry: removeAttrs entry [ "loc" ]) (
      flakeInfo.moduleEntries { describePackage = attribute: "The ${attribute} package"; } {
        config = { inherit meta; };
        opts = lib.concatLists (
          lib.mapAttrsToList (
            file:
            map (
              name:
              {
                inherit name;
                loc = lib.splitString "." name;
                declarations = [ file ];
              }
              // lib.optionalAttrs (lib.hasSuffix ".package" name) { default.text = "pkgs.foo"; }
            )
          ) files
        );
      }
    );

  moduleEntryNames =
    files:
    map (entry: entry.name) (moduleEntries {
      inherit files;
      meta.maintainers = lib.mapAttrs (_: _: [ { name = "Jane"; } ]) files;
    });

  fooChapter = builtins.toFile "foo.md" "# Foo {#module-foo}\n\nFoo serves.\n\n## Usage {#module-foo-usage}\n\nText\n";

  moduleEntryFailures = lib.runTests {
    testDocumentedModule = {
      expr = moduleEntries {
        files."/m/foo.nix" = [
          "services.foo.enable"
          "services.foo.package"
        ];
        meta = {
          doc = [
            {
              file = "/m/foo.nix";
              value = fooChapter;
            }
          ];
          maintainers."/m/foo.nix" = [
            {
              name = "Jane";
              github = "jane";
              githubId = 1;
            }
          ];
          teams."/m/foo.nix" = [
            {
              shortName = "Foo";
              github = "foo-team";
              members = [ ];
            }
          ];
        };
      };
      expected = [
        {
          name = "services.foo";
          declarations = [ "/m/foo.nix" ];
          description = "Foo serves.";
          manual_id = flakeInfo.chapterId fooChapter;
          maintainers = [
            {
              name = "Jane";
              github = "jane";
            }
          ];
          teams = [
            {
              shortName = "Foo";
              scope = null;
              github = "foo-team";
            }
          ];
        }
      ];
    };
    testPackageDescription = {
      expr = map (entry: entry.description) (moduleEntries {
        files."/m/foo.nix" = [
          "services.foo.enable"
          "services.foo.package"
        ];
        meta.maintainers."/m/foo.nix" = [ ];
      });
      expected = [ "The foo package" ];
    };
    testNestedOptions = {
      expr = moduleEntryNames {
        "/m/foo.nix" = [
          "services.foo.settings.port"
          "services.foo.settings.host"
          "services.foo.enable"
        ];
      };
      expected = [ "services.foo" ];
    };
    testSharedParent = {
      expr = moduleEntryNames {
        "/m/a.nix" = [ "services.foo.a" ];
        "/m/b.nix" = [ "services.foo.b" ];
      };
      expected = [ "services.foo" ];
    };
    testSpreadOptions = {
      expr = moduleEntryNames {
        "/m/foo/default.nix" = [
          "environment.foo.excludePackages"
          "services.foo.enable"
          "services.bar.enable"
        ];
      };
      expected = [ "services.foo" ];
    };
    testNoCommonParent = {
      expr = moduleEntryNames {
        "/m/foo.nix" = [
          "services.a"
          "programs.b"
        ];
      };
      expected = [ ];
    };
    testExistingOption = {
      expr = moduleEntryNames {
        "/m/foo.nix" = [ "services.foo.<name>.enable" ];
        "/m/bar.nix" = [
          "services.bar"
          "services.bar.enable"
        ];
      };
      expected = [ "services.foo.<name>" ];
    };
    testNoInformation = {
      expr = moduleEntries {
        files."/m/foo.nix" = [ "services.foo.enable" ];
        meta.maintainers."/m/foo.nix" = [ ];
      };
      expected = [ ];
    };
    testDocWithoutIntroduction = {
      expr = flakeInfo.moduleIntro "# Foo {#foo}\n\n## Usage {#foo-usage}\n\nText\n";
      expected = "";
    };
    testChapterId = {
      expr = map flakeInfo.chapterId [
        /m/web-apps/discourse.md
        /m/misc/gitlab/default.md
      ];
      expected = [
        "discourse"
        "gitlab"
      ];
    };
    testDocLinks = {
      expr = flakeInfo.moduleIntro "# Foo {#foo}\n\n[](#opt-services.foo.enable), [](#bar) and [baz](#baz)\n";
      expected = "[](#opt-services.foo.enable), [the manual](https://nixos.org/manual/nixos/unstable/#bar) and [baz](https://nixos.org/manual/nixos/unstable/#baz)";
    };
  };

  moduleLinkFailures = lib.runTests {
    testPackage = {
      expr = moduleOfPackageOption "programs.fish.package" "pkgs.fish";
      expected = [ { fish = "programs.fish"; } ];
    };
    testNestedAttribute = {
      expr = moduleOfPackageOption "services.displayManager.sddm.package" "pkgs.kdePackages.sddm";
      expected = [ { "kdePackages.sddm" = "services.displayManager.sddm"; } ];
    };
    testSurroundingWhitespace = {
      expr = moduleOfPackageOption "services.foo.package" "\n  pkgs.foo\n";
      expected = [ { foo = "services.foo"; } ];
    };
    testInstances = {
      expr = moduleOfPackageOption "services.foo.<name>.package" "pkgs.foo";
      expected = [ { foo = "services.foo"; } ];
    };
    testOtherOption = {
      expr = moduleOfPackageOption "services.foo.jdk" "pkgs.jdk";
      expected = [ ];
    };
    testConditionalDefault = {
      expr = moduleOfPackageOption "services.foo.package" "if x then pkgs.foo else pkgs.bar";
      expected = [ ];
    };
    testOverriddenDefault = {
      expr = moduleOfPackageOption "services.foo.package" "pkgs.foo.override { }";
      expected = [ ];
    };
    testConfigDefault = {
      expr = moduleOfPackageOption "services.openssh.package" "config.programs.ssh.package";
      expected = [ ];
    };
    testNoDefault = {
      expr = moduleOfPackageOption "services.foo.package" "";
      expected = [ ];
    };
  };

  allPassed = lib.all (r: r.passed) results;

  failedTests = lib.filter (r: !r.passed) results;

  successOutput = lib.concatMapStringsSep "\n" (
    result:
    let
      entries = result.sortedExpected;
      entryCount = lib.length entries;
      packageCount = lib.length (lib.filter (e: e.entry_type == "package") entries);
      optionCount = lib.length (lib.filter (e: e.entry_type == "option") entries);
    in
    ''
      echo "✓ ${result.name} (${toString entryCount} entries: ${toString packageCount} packages, ${toString optionCount} options)"
    ''
  ) results;

  failureOutput = lib.concatMapStringsSep "\n\n" (
    result:
    let
      expectedCount = lib.length result.sortedExpected;
      actualCount = lib.length result.sortedActual;
      missingCount = lib.length result.missingKeys;
      extraCount = lib.length result.extraKeys;
      mismatchedCount = lib.length result.mismatchedKeys;

      showSample = list: limit: lib.concatStringsSep ", " (lib.take limit list);
    in
    ''
      ❌ ${result.name} failed!

      Expected: ${toString expectedCount} entries
      Actual:   ${toString actualCount} entries

      ${lib.optionalString (missingCount > 0) ''
        Missing entries (${toString missingCount}):
        ${showSample result.missingKeys 10}${lib.optionalString (missingCount > 10) "..."}
      ''}
      ${lib.optionalString (extraCount > 0) ''
        Extra entries (${toString extraCount}):
        ${showSample result.extraKeys 10}${lib.optionalString (extraCount > 10) "..."}
      ''}
      ${
        if mismatchedCount > 0 then
          ''
            Mismatched entries (${toString mismatchedCount}):
            ${
              lib.concatMapStringsSep "\n" (
                k:
                let
                  exp = result.expectedMap.${k};
                  act = result.actualMap.${k};
                  expJson = lib.toJSON exp;
                  actJson = lib.toJSON act;
                in
                "  ${k}:\n    Expected: ${expJson}\n    Actual:   ${actJson}"
              ) (lib.take 3 result.mismatchedKeys)
            }${lib.optionalString (mismatchedCount > 3) "\n  ... and ${toString (mismatchedCount - 3)} more"}
          ''
        else
          ''
            Want: ${lib.toJSON result.sortedExpected}
            Got:  ${lib.toJSON result.sortedActual}
          ''
      }
    ''
  ) failedTests;

in
assert lib.assertMsg (
  moduleLinkFailures == [ ]
) "moduleOfPackageOption tests failed: ${builtins.toJSON moduleLinkFailures}";
assert lib.assertMsg (
  moduleEntryFailures == [ ]
) "moduleEntries tests failed: ${builtins.toJSON moduleEntryFailures}";
if allPassed then
  pkgs.runCommand "flake-info-tests-passed"
    {
      preferLocalBuild = true;
      allowSubstitutes = false;
    }
    ''
      echo "=============================="
      echo "flake_info.nix Tests"
      echo "=============================="
      echo ""
      ${successOutput}
      echo ""
      echo "=============================="
      echo "All ${toString (lib.length results)} test(s) passed!"
      echo "=============================="

      mkdir -p $out
      echo "success" > $out/result
    ''
else
  throw ''
    ==============================
    Test Failures
    ==============================

    ${failureOutput}

    ${toString (lib.length failedTests)} of ${toString (lib.length results)} test(s) failed.
  ''
