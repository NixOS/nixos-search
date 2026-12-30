{
  targetFlake ? null,
  nixpkgsFlake ? builtins.getFlake "https://github.com/NixOS/nixpkgs/archive/refs/heads/nixpkgs-unstable.tar.gz",
  flake-schemas ? builtins.getFlake "github:DeterminateSystems/flake-schemas",
}:
let
  inherit (nixpkgsFlake) lib;
  resolved =
    if targetFlake == null then
      null
    else if lib.isAttrs targetFlake then
      targetFlake
    else
      builtins.getFlake targetFlake;
  nixpkgs = nixpkgsFlake.legacyPackages.${referenceSystem};

  # Reference system to use for extracting full package metadata
  # For other systems, we only check attribute names to avoid redundant evaluation
  referenceSystem = "x86_64-linux";

  withSystem = fn: lib.mapAttrs (system: drvs: (fn system drvs));

  safeEval = attr: lib.tryEval attr;

  evalDrvMetadata =
    drv:
    let
      derivResult = safeEval (lib.isDerivation drv);
      nameResult =
        if derivResult.success && derivResult.value then
          safeEval drv.name
        else
          {
            success = false;
            value = null;
          };
      brokenResult =
        if nameResult.success then
          safeEval (drv.meta.broken or false)
        else
          {
            success = true;
            value = false;
          };
      isBroken = brokenResult.success && brokenResult.value;
    in
    if nameResult.success && !isBroken then
      let
        versionResult = safeEval (drv.version or "");
        outputsResult = safeEval drv.outputs;
        outputNameResult = safeEval drv.outputName;
        descResult = safeEval (drv.meta.description or null);
        longDescResult = safeEval (drv.meta.longDescription or null);
        licenseResult = safeEval (drv.meta.license or null);
      in
      {
        name = nameResult.value;
        version = if versionResult.success then versionResult.value else "";
        outputs = if outputsResult.success then outputsResult.value else [ "out" ];
        default_output = if outputNameResult.success then outputNameResult.value else "out";
      }
      // lib.optionalAttrs (descResult.success && descResult.value != null) {
        description = descResult.value;
      }
      // lib.optionalAttrs (longDescResult.success && longDescResult.value != null) {
        longDescription = longDescResult.value;
      }
      // lib.optionalAttrs (licenseResult.success && licenseResult.value != null) {
        license = licenseResult.value;
      }
    else
      null;

  getSchemaInventory =
    key:
    if resolved ? ${key} && schemas ? ${key} then
      let
        inv = safeEval (schemas.${key}.inventory resolved.${key});
      in
      if inv.success && inv.value ? children then inv.value.children else { }
    else
      { };

  # Extract package and app entries using schema inventory functions
  readSchemaItems =
    schemaKey: entryType:
    lib.concatLists (
      lib.mapAttrsToList (
        system: sysNode:
        let
          # Forcing the per-system inventory node evaluates the flake's whole
          # output set for that system, which throws for e.g. a system nixpkgs
          # no longer supports. Skip that system rather than the whole flake.
          childrenResult = safeEval (sysNode.children or { });
        in
        lib.filter (x: x != null) (
          lib.mapAttrsToList (
            attribute_name: itemNode:
            let
              res = safeEval (
                let
                  rawVal = resolved.${schemaKey}.${system}.${attribute_name} or null;
                  val = lib.findFirst (x: x != null) rawVal [
                    (itemNode.value or null)
                    (itemNode.derivation or null)
                    (itemNode.app or null)
                  ];
                  binPath =
                    itemNode.program or (if lib.isAttrs val then (val.program or val.outPath or null) else null);
                in
                if entryType == "app" then
                  {
                    entry_type = "app";
                    inherit attribute_name system;
                  }
                  // lib.optionalAttrs (binPath != null) { bin = binPath; }
                  // lib.optionalAttrs (itemNode ? type || (lib.isAttrs val && val ? type)) {
                    type = itemNode.type or (if lib.isAttrs val then val.type or "app" else "app");
                  }
                else if system == referenceSystem then
                  let
                    meta = evalDrvMetadata val;
                  in
                  if meta != null then
                    {
                      entry_type = "package";
                      inherit attribute_name system;
                    }
                    // meta
                  else
                    null
                else
                  {
                    entry_type = "package";
                    inherit attribute_name system;
                  }
              );
            in
            if res.success then res.value else null
          ) (if childrenResult.success then childrenResult.value else { })
        )
      ) (getSchemaInventory schemaKey)
    );

  legacyPackages' = readSchemaItems "legacyPackages" "package";
  packages' = readSchemaItems "packages" "package";
  apps' = readSchemaItems "apps" "app";

  # Replace functions by the string <function>
  substFunction =
    x:
    if lib.isAttrs x then
      lib.mapAttrs (_: substFunction) x
    else if lib.isList x then
      map substFunction x
    else if lib.isFunction x then
      "function"
    else
      x;

  # Strip store-path prefix from a declaration path
  mkDeclaration =
    decl:
    if lib.hasPrefix builtins.storeDir decl then
      lib.concatStringsSep "/" (lib.drop 4 (lib.splitString "/" decl))
    else
      decl;

  # Clean up a raw option attrset for indexing
  cleanUpOption =
    extraAttrs: opt:
    let
      applyOnAttr = n: f: lib.optionalAttrs (opt ? ${n}) { ${n} = f opt.${n}; };
    in
    opt
    // {
      entry_type = extraAttrs.entry_type or "option";
    }
    // applyOnAttr "default" substFunction
    // applyOnAttr "example" substFunction
    // applyOnAttr "type" substFunction
    // applyOnAttr "declarations" (map mkDeclaration)
    // extraAttrs;

  # Filter for user-visible, non-internal options
  filterOptions = opts: lib.filter (x: x.visible && !x.internal && lib.head x.loc != "_module") opts;

  evalOptionsWith =
    {
      evalModules ? lib.evalModules,
      modules,
      specialArgs ? { },
      class ? null,
      extraAttrs ? { },
      # Gives more entries from the `config` and the visible options.
      extraEntries ? { config, opts }: [ ],
    }:
    let
      evaluated = evalModules (
        {
          modules = modules ++ [
            (
              { lib, ... }:
              {
                _module.check = lib.mkForce false;
              }
            )
          ];
          specialArgs = {
            pkgs = nixpkgs;
          }
          // specialArgs;
        }
        // lib.optionalAttrs (class != null) { inherit class; }
      );

      opts = filterOptions (lib.optionAttrSetToDocList evaluated.options);
    in
    map (cleanUpOption extraAttrs) (
      opts
      ++ extraEntries {
        inherit (evaluated) config;
        inherit opts;
      }
    );

  readNixOSOptions =
    {
      module,
      modulePath ? null,
      extraEntries ? { config, opts }: [ ],
    }:
    evalOptionsWith {
      inherit extraEntries;
      modules = if lib.isList module then module else [ module ];
      specialArgs = {
        # !!! NixOS-specific. Unfortunately, NixOS modules can rely on the `modulesPath`
        # argument to import modules from the nixos tree. However, most of the time
        # this is done to import *profiles* which do not declare any options, so we
        # can allow it.
        modulesPath = "${nixpkgsFlake}/nixos/modules";
      };
      extraAttrs = lib.optionalAttrs (modulePath != null) {
        flake = modulePath;
      };
    };

  # Merge a list of single-key attribute sets into a map to the distinct values.
  collectValues = entries: lib.zipAttrsWith (_: values: lib.unique values) entries;

  # For an option `<module>.package` with the default `pkgs.<attribute>`, gives
  # `[ { <attribute> = <module>; } ]`, else `[ ]`. A module that has instances
  # has the name of the part before them: `services.foo.<name>.package` gives
  # `services.foo`.
  moduleOfPackageOption =
    opt:
    let
      attribute = lib.match "[[:space:]]*pkgs\\.([A-Za-z0-9_.+-]+)[[:space:]]*" (opt.default.text or "");
      module = lib.head (lib.splitString ".<" (lib.removeSuffix ".package" opt.name));
    in
    lib.optional (lib.hasSuffix ".package" opt.name && attribute != null) {
      ${lib.head attribute} = module;
    };

  # The common parent of the options that one module file declares:
  # `services.foo` for `services.foo.enable` and `services.foo.settings.port`.
  # A file that also declares options elsewhere has no useful common parent. Its
  # name is then the parent of an `enable` option that has the name of the file.
  # Gives `null` if there is no such parent.
  moduleLoc =
    file: opts:
    let
      parents = map (opt: lib.init opt.loc) opts;
      common = lib.foldl' lib.lists.commonPrefix (lib.head parents) parents;

      path = lib.splitString "/" (toString file);
      fileName = lib.removeSuffix ".nix" (lib.last path);
      moduleName = if fileName == "default" then lib.last (lib.init path) else fileName;
      enabled = lib.filter (loc: lib.length loc >= 2 && lib.last loc == moduleName) (
        map (opt: lib.init opt.loc) (lib.filter (opt: lib.last opt.loc == "enable") opts)
      );
    in
    if opts == [ ] then
      null
    else if lib.length common >= 2 then
      common
    else if enabled != [ ] then
      lib.head (lib.sort (a: b: lib.length a < lib.length b) enabled)
    else
      null;

  # The page of a manual chapter below `https://docs.nixos.org/nixos/services/`.
  # The site names it after the Markdown file, or after the directory of a
  # `default.md`.
  chapterId =
    file:
    let
      name = lib.removeSuffix ".md" (baseNameOf file);
    in
    lib.unsafeDiscardStringContext (if name == "default" then baseNameOf (dirOf file) else name);

  # The introduction in the manual chapter of a module: the text between the
  # title and the first section, with links to other parts of the manual as full
  # URLs.
  moduleIntro =
    text:
    let
      manualUrl = "https://nixos.org/manual/nixos/unstable/";
      lines = lib.splitString "\n" text;
      body = if lib.hasPrefix "# " (lib.head lines) then lib.tail lines else lines;
      sectionIndex = lib.lists.findFirstIndex (lib.hasPrefix "## ") (lib.length body) body;
    in
    # `fix-xrefs.lua` handles the links to options.
    lib.replaceStrings
      [ "[](#opt-" "](#opt-" "[](#" "](#" ]
      [ "[](#opt-" "](#opt-" "[the manual](${manualUrl}#" "](${manualUrl}#" ]
      (lib.trim (lib.concatStringsSep "\n" (lib.take sectionIndex body)));

  # `meta.description` of a package in nixpkgs, or `null`.
  packageDescription =
    attribute:
    let
      result = safeEval (
        lib.attrByPath (
          lib.splitString "." attribute
          ++ [
            "meta"
            "description"
          ]
        ) null nixpkgs
      );
    in
    if result.success then result.value else null;

  # Entries for the modules themselves, such as `services.foo`. The contents come
  # from the `meta` block of the module. A module without an introduction in the
  # manual has the description of its default package. A module that has no
  # information has no entry.
  moduleEntries =
    {
      describePackage ? packageDescription,
    }:
    { config, opts }:
    let
      meta = config.meta or { };
      maintainers = meta.maintainers or { };
      teams = meta.teams or { };
      # Attribute names must not have a string context.
      fileKey = file: lib.unsafeDiscardStringContext (toString file);
      docs = lib.groupBy (doc: fileKey doc.file) (meta.doc or [ ]);

      optionNames = lib.listToAttrs (map (opt: lib.nameValuePair opt.name null) opts);
      optsByFile = lib.zipAttrs (
        lib.concatMap (opt: map (file: { ${fileKey file} = opt; }) opt.declarations) opts
      );
      packageDefaults = lib.zipAttrsWith (_: lib.head) (
        map (opt: { ${opt.name} = opt; }) (lib.filter (opt: lib.last opt.loc == "package") opts)
      );

      files = lib.attrNames (maintainers // teams // docs);
      located = lib.filter (x: x.loc != null && !(optionNames ? ${lib.showOption x.loc})) (
        map (file: {
          inherit file;
          loc = moduleLoc file (optsByFile.${file} or [ ]);
        }) files
      );

      mkEntry =
        name: modules:
        let
          collect = attrs: lib.unique (lib.concatMap (x: attrs.${x.file} or [ ]) modules);
          chapters = map (doc: doc.value) (collect docs);
          intros = lib.filter (intro: intro != "") (map (file: moduleIntro (lib.readFile file)) chapters);
          packages = lib.concatMap lib.attrNames (
            moduleOfPackageOption (packageDefaults."${name}.package" or { name = ""; })
          );
          descriptions = intros ++ lib.filter (text: text != null) (map describePackage packages);
        in
        {
          inherit name;
          inherit (lib.head modules) loc;
          declarations = map (x: x.file) modules;
          description = if descriptions == [ ] then null else lib.head descriptions;
          manual_id = if chapters == [ ] then null else chapterId (lib.head chapters);
          maintainers = map (lib.intersectAttrs {
            name = null;
            github = null;
            email = null;
          }) (collect maintainers);
          teams = map (team: {
            shortName = team.shortName or team.github or "";
            scope = team.scope or null;
            github = team.github or null;
          }) (collect teams);
        };
    in
    lib.filter (
      entry:
      entry.description != null
      || entry.manual_id != null
      || entry.maintainers != [ ]
      || entry.teams != [ ]
    ) (lib.mapAttrsToList mkEntry (lib.groupBy (x: lib.showOption x.loc) located));

  # Base schemas from official flake-schemas input extended with custom schemas
  schemas = flake-schemas.exportedSchemas // (resolved.schemas or { });

  readFlakeOptions =
    let
      invModules = lib.mapAttrs (
        name: n:
        if lib.isFunction (n.value or n.module or null) || lib.isAttrs (n.value or n.module or null) then
          n.value or n.module
        else
          resolved.nixosModules.${name} or n
      ) (getSchemaInventory "nixosModules");
      moduleSet = if invModules != { } then invModules else resolved.nixosModules or { };

      raw = lib.concatLists (
        lib.mapAttrsToList (
          moduleName: module:
          readNixOSOptions {
            inherit module;
            modulePath = [
              targetFlake
              moduleName
            ];
          }
        ) moduleSet
      );

      # When a flake re-exports the same module under multiple names
      # (e.g. `default` and `home-manager`), deduplicate by option name,
      # keeping the first occurrence.
      dedup = opts: lib.attrValues (lib.mapAttrs (_: lib.head) (lib.groupBy (opt: opt.name) opts));
    in
    dedup raw;

  # Extract options from home-manager's module system.
  # Evaluated separately during the nixpkgs channel import (via
  # `--arg targetFlake 'builtins.getFlake "github:nix-community/home-manager"'`) so that
  # home-manager options land in the channel index alongside NixOS options.
  readHomeManagerOptions =
    let
      # Home-manager modules use `lib.hm.*` helpers; extend nixpkgs' lib with
      # HM's custom library so module evaluation does not fail.
      hmLib = import "${resolved}/modules/lib/stdlib-extended.nix" lib;

      hmModulesPath = "${resolved}/modules/modules.nix";
      hmModuleList =
        let
          fn = import hmModulesPath;
        in
        if lib.isFunction fn then
          fn {
            lib = hmLib;
            pkgs = nixpkgs;
          }
        else
          fn;
    in
    evalOptionsWith {
      evalModules = hmLib.evalModules;
      modules = hmModuleList;
      extraAttrs = {
        entry_type = "home-manager-option";
      };
    };

  # Extract options from nix-darwin's module system.
  # Evaluated separately during the nixpkgs channel import (via
  # `--arg targetFlake 'builtins.getFlake "github:nix-darwin/nix-darwin"'`) so that
  # nix-darwin options land in the channel index alongside NixOS options.
  readDarwinOptions =
    let
      darwinModulesPath = "${resolved}/modules/module-list.nix";
      darwinModuleList = import darwinModulesPath;
    in
    evalOptionsWith {
      modules = darwinModuleList;
      extraAttrs = {
        entry_type = "darwin-option";
      };
    };

  # Helper to fully evaluate a package from a specific system when needed
  evaluatePackageFromSystem =
    outputKey: system: attribute_name:
    evalDrvMetadata (resolved.${outputKey}.${system}.${attribute_name} or null);

  collectSystems =
    outputKey: list:
    let
      grouped = lib.groupBy (x: x.attribute_name) list;
      mergeEntry =
        attribute_name: entries:
        let
          firstWithMeta =
            let
              found = lib.findFirst (e: e ? name || e ? bin) null entries;
            in
            if found != null then
              found
            else
              let
                firstEntry = lib.head entries;
                meta = evaluatePackageFromSystem outputKey firstEntry.system attribute_name;
              in
              if meta != null then firstEntry // meta else firstEntry;

          rawPlatforms = lib.unique (map (e: e.system) entries);
          targetOrder = [
            "x86_64-linux"
            "x86_64-darwin"
            "aarch64-linux"
            "aarch64-darwin"
          ];
          platforms =
            (lib.filter (x: lib.elem x rawPlatforms) targetOrder)
            ++ (lib.filter (x: !(lib.elem x targetOrder)) rawPlatforms);
        in
        # A package that never evaluated on any system carries no `name`, which
        # `FlakeEntry::Package` requires -- keeping it fails deserialization for
        # the entire flake. Apps have no `name` by design, so this is restricted
        # to packages. Dropped by `collectSystemEntries`.
        if (firstWithMeta.entry_type or null) == "package" && !(firstWithMeta ? name) then
          null
        else
          removeAttrs (firstWithMeta // { inherit platforms; }) [ "system" ];
    in
    lib.mapAttrs mergeEntry grouped;

  collectSystemEntries =
    outputKey: list: lib.filter (x: x != null) (lib.attrValues (collectSystems outputKey list));

  # nixpkgs-specific, doesn't use the flake argument
  nixpkgsBaseModules = import "${nixpkgsFlake}/nixos/modules/module-list.nix" ++ [
    "${nixpkgsFlake}/nixos/modules/virtualisation/qemu-vm.nix"
    { nixpkgs.hostPlatform = "x86_64-linux"; }
  ];

  readOptionsIf =
    {
      cond,
      reader,
    }:
    let
      check = lib.tryEval cond;
    in
    lib.optionals (check.success && check.value) reader;

in

rec {
  legacyPackages = collectSystemEntries "legacyPackages" legacyPackages';
  packages = collectSystemEntries "packages" packages';
  apps = collectSystemEntries "apps" apps';
  options = readFlakeOptions;
  darwin-options = readOptionsIf {
    cond =
      lib.pathExists "${resolved}/modules/module-list.nix"
      && lib.pathExists "${resolved}/modules/system/defaults-write.nix";
    reader = readDarwinOptions;
  };
  home-manager-options = readOptionsIf {
    # Require both `modules/modules.nix` and `modules/lib/stdlib-extended.nix`
    # to avoid false positives. Other flakes (e.g. `nix-bitcoin`) ship a
    # `modules/modules.nix` that is unrelated to home-manager; only
    # home-manager itself also provides the `stdlib-extended.nix` helper
    # that `readHomeManagerOptions` imports.
    cond =
      lib.pathExists "${resolved}/modules/modules.nix"
      && lib.pathExists "${resolved}/modules/lib/stdlib-extended.nix";
    reader = readHomeManagerOptions;
  };
  all = packages ++ apps ++ options;

  nixos-options = readNixOSOptions {
    module = nixpkgsBaseModules;
    extraEntries = moduleEntries { };
  };

  inherit
    moduleEntries
    moduleOfPackageOption
    chapterId
    moduleIntro
    ;

  # Links from a package to the modules that use it.
  nixos-package-links = {
    # Map from package attribute name to the NixOS modules that use it. A
    # module tells this itself: its `.package` option has that package as the
    # default. Other defaults, such as a conditional on `stateVersion`, are
    # skipped because they do not identify one package.
    nixos_modules = collectValues (lib.concatMap moduleOfPackageOption nixos-options);
  };
}
