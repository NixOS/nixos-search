{
  lib,
  buildNpmPackage,
  fetchurl,
  importNpmLock,
  stdenvNoCC,
  packageJSON ? lib.importJSON ./package.json,
  packageLock ? lib.importJSON ./package-lock.json,
  nixosChannels,
  version,
  tailwind-css,
}:
buildNpmPackage (finalAttrs: {
  inherit (packageJSON) name;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.difference (lib.fileset.fromSource (lib.sources.cleanSource ./.)) ./default.nix;
  };

  npmDeps = importNpmLock {
    npmRoot = finalAttrs.src;

    #TODO: remove once @nixos/branding publishes a release containing colors/tailwind.css
    # See https://github.com/NixOS/branding/pull/75
    packageSourceOverrides."node_modules/@nixos/branding" =
      let
        branding = packageLock.packages."node_modules/@nixos/branding";
      in
      stdenvNoCC.mkDerivation {
        pname = "nixos-branding-sources";
        inherit (branding) version;

        src = fetchurl {
          url = branding.resolved;
          hash = branding.integrity;
        };

        installPhase = ''
          mkdir -p $out
          cp -R . $out/
          cp ${tailwind-css}/tailwind.css $out/colors/tailwind.css
        '';
      };
  };

  ELASTICSEARCH_MAPPING_SCHEMA_VERSION = version;
  NIXOS_CHANNELS = builtins.toJSON nixosChannels;

  npmConfigHook = importNpmLock.npmConfigHook;
  npmBuildScript = "build";

  passthru = {
    inherit packageJSON;
  };
})
