/// This module defines the unified output format we use to store information in elastic search
/// Additionally, we implement converseions from the two possible input formats, i.e.
/// Flakes, or Nixpkgs.
///
/// The output format can be kept as simple as possible and does
/// not need to use utilities like OneOrMany, as we can evolve
/// the schema and keep it as simple as possible.
///
/// When merging a PR that changes the schema, also update the
/// version.nix `import` version in the root of the repo,
/// so a fresh index will be created.
use std::{
    collections::{BTreeMap, BTreeSet, HashMap, HashSet},
    convert::{TryFrom, TryInto},
    path::PathBuf,
};

use serde::{Deserialize, Serialize};

use super::{
    import::{self, DocString, DocValue, ModulePath, NixOption},
    pandoc::PandocExt,
    utility::{Flatten, OneOrMany},
};

type Flake = super::Flake;

/// Already flat and simple enough to store as-is, unlike the license and
/// maintainer shapes this module redefines. Its translations are the one part
/// that does not go into the index with it; see [Derivation::Localization].
type DesktopEntry = import::DesktopEntry;

/// An AppStream screenshot, as a package carries it into the index. Its caption
/// translations stay behind for the same reason a desktop entry's do.
type Screenshot = import::Screenshot;

#[allow(non_snake_case)]
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct License {
    url: Option<String>,
    fullName: Option<String>,
    shortName: Option<String>,
    spdxId: Option<String>,
}

impl License {
    pub fn display_name(&self) -> String {
        self.spdxId
            .as_ref()
            .or(self.shortName.as_ref())
            .or(self.fullName.as_ref())
            .cloned()
            .unwrap_or_else(|| "custom".to_string())
    }
}

impl From<import::License> for License {
    #[allow(non_snake_case)]
    fn from(license: import::License) -> Self {
        match license {
            import::License::None { .. } => License {
                url: None,
                fullName: Some("no license specified".to_string()),
                shortName: None,
                spdxId: None,
            },
            import::License::Simple { license } => License {
                url: None,
                fullName: Some(license),
                shortName: None,
                spdxId: None,
            },
            import::License::Full {
                fullName,
                shortName,
                spdxId,
                url,
                ..
            } => License {
                url,
                fullName,
                shortName,
                spdxId,
            },
            // Compound variants should be flattened before reaching this point;
            // if one slips through, use its SPDX expression as the display name.
            other => License {
                url: None,
                fullName: Some(other.spdx_expression()),
                shortName: None,
                spdxId: None,
            },
        }
    }
}

/// A tree representation of a compound license expression, preserving the
/// structural AND/OR/WITH/PLUS operators so the frontend can distinguish
/// licenses that are jointly required from licenses the user may choose
/// between.  Leaves carry the displayable fullName and (optional) URL so they
/// can still render as links.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub enum LicenseExpression {
    Leaf {
        #[serde(rename = "fullName")]
        full_name: Option<String>,
        #[serde(rename = "shortName")]
        short_name: Option<String>,
        #[serde(rename = "spdxId")]
        spdx_id: Option<String>,
        url: Option<String>,
    },
    And {
        licenses: Vec<LicenseExpression>,
    },
    Or {
        licenses: Vec<LicenseExpression>,
    },
    With {
        license: Box<LicenseExpression>,
        exception: Box<LicenseExpression>,
    },
    Plus {
        license: Box<LicenseExpression>,
    },
}

impl From<import::License> for LicenseExpression {
    fn from(license: import::License) -> Self {
        match license {
            import::License::None { .. } => LicenseExpression::Leaf {
                full_name: Some("no license specified".to_string()),
                short_name: None,
                spdx_id: None,
                url: None,
            },
            import::License::Simple { license } => LicenseExpression::Leaf {
                full_name: Some(license),
                short_name: None,
                spdx_id: None,
                url: None,
            },
            import::License::Full {
                fullName,
                shortName,
                spdxId,
                url,
                ..
            } => LicenseExpression::Leaf {
                full_name: fullName,
                short_name: shortName,
                spdx_id: spdxId,
                url,
            },
            import::License::Compound {
                operator, licenses, ..
            } => {
                let children: Vec<LicenseExpression> =
                    licenses.into_iter().map(|l| l.0.into()).collect();
                if operator == "OR" {
                    LicenseExpression::Or { licenses: children }
                } else {
                    LicenseExpression::And { licenses: children }
                }
            }
            import::License::Exception {
                license, exception, ..
            } => LicenseExpression::With {
                license: Box::new((*license).0.into()),
                exception: Box::new((*exception).0.into()),
            },
            import::License::Plus { license, .. } => LicenseExpression::Plus {
                license: Box::new((*license).0.into()),
            },
        }
    }
}

/// Build an optional license-expression tree from a list of top-level licenses.
/// Returns `None` if no license in the list uses compound operators (the flat
/// `package_license` list is sufficient in that case).  Multiple top-level
/// licenses are implicitly joined with AND, matching the historical nixpkgs
/// convention that a list of licenses means "all of them apply".
fn build_license_expression(
    licenses: &[import::StringOrStruct<import::License>],
) -> Option<LicenseExpression> {
    if !licenses.iter().any(|l| l.0.is_compound()) {
        return None;
    }
    let items: Vec<LicenseExpression> = licenses.iter().map(|l| l.0.clone().into()).collect();
    if items.len() == 1 {
        items.into_iter().next()
    } else {
        Some(LicenseExpression::And { licenses: items })
    }
}

/// The `meta.problems` kinds that have a negated value in
/// `package_problem_kinds_set`. A kind that is not in this list can still be
/// selected, but the search index cannot find the packages without it.
const PROBLEM_KINDS: [&str; 4] = ["broken", "deprecated", "maintainerless", "removal"];

/// The prefix of a negated value in `package_problem_kinds_set`.
const NO_PROBLEM_PREFIX: &str = "not ";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PackageProblem {
    pub kind: String,
    pub message: Option<String>,
    pub urls: Vec<String>,
}

/// Convert `meta.problems` to `package_problems` and
/// `package_problem_kinds_set`.
///
/// The set has `<kind>` for each kind that the package has, and `not <kind>`
/// for each of the other `PROBLEM_KINDS`, so that a term filter and a term
/// aggregation can use both values. If `problems` is `None`, the channel does
/// not supply `meta.problems`. Thus, the set stays empty: the package possibly
/// has a problem that is not known.
fn convert_problems(
    problems: Option<BTreeMap<String, import::Problem>>,
) -> (Vec<PackageProblem>, Vec<String>) {
    let Some(problems) = problems else {
        return (Vec::new(), Vec::new());
    };

    let problems: Vec<PackageProblem> = problems
        .into_iter()
        .map(|(name, problem)| PackageProblem {
            kind: problem.kind.unwrap_or(name),
            message: problem.message,
            urls: problem.urls.unwrap_or_default(),
        })
        .collect();

    let mut kinds: Vec<String> = problems.iter().map(|p| p.kind.clone()).collect();
    kinds.extend(
        PROBLEM_KINDS
            .iter()
            .filter(|kind| !problems.iter().any(|p| p.kind == **kind))
            .map(|kind| format!("{NO_PROBLEM_PREFIX}{kind}")),
    );
    kinds.sort();
    kinds.dedup();

    (problems, kinds)
}

// ----- Unified derivation representation

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type")]
pub enum Derivation {
    #[serde(rename = "package")]
    #[allow(non_snake_case)]
    Package {
        package_attr_name: String,
        package_attr_set: String,
        package_pname: String,
        package_pversion: String,
        package_platforms: Vec<String>,
        package_outputs: Vec<String>,
        package_default_output: Option<String>,
        package_programs: Vec<String>,
        package_mainProgram: Option<String>,
        package_license: Vec<License>,
        package_license_set: Vec<String>,
        package_license_expression: Option<LicenseExpression>,
        package_maintainers: Vec<Maintainer>,
        package_maintainers_set: Vec<String>,
        package_teams: Vec<Team>,
        package_teams_set: Vec<String>,
        package_description: Option<String>,
        package_longDescription: Option<String>,
        package_hydra: (),
        package_system: String,
        package_homepage: Vec<String>,
        package_position: Option<String>,
        /// Prefixes of the NixOS modules that use this package, such as
        /// `programs.fish`.
        package_nixos_modules: Vec<String>,
        /// The package's desktop entries, for rendering. Kept nested rather than
        /// flattened: an entry's `type` would otherwise collide with the tag
        /// this enum is discriminated by.
        package_desktop_entries: Vec<DesktopEntry>,
        /// File names for the entries' icons, keyed by the name an entry's
        /// `icon` refers to. Held once per package because a package's entries
        /// commonly share one icon. The images themselves are [Derivation::Icon]
        /// documents, which the frontend build turns into static files.
        package_desktop_icons: HashMap<String, String>,
        /// Heading icon for packages without desktop entries.
        #[serde(skip_serializing_if = "Option::is_none")]
        package_icon: Option<String>,
        /// Flattened out of the entries so they can be aggregated on, following
        /// `package_license_set` and `package_maintainers_set`.
        package_categories_set: Vec<String>,
        package_mime_types_set: Vec<String>,
        package_problems: Vec<PackageProblem>,
        package_problem_kinds_set: Vec<String>,
        /// The categories the package is listed under as an application: those
        /// of the entries it shows. Empty where another attribute ships the same
        /// application, which is then listed in its place.
        package_app_categories: Vec<String>,
        /// The identifiers of the package's AppStream components, which name
        /// the same application in every other catalog.
        package_component_ids: Vec<String>,
        /// The package's mirrored screenshots, for rendering. Kept nested for
        /// the same reason the entries are. The images themselves are
        /// [Derivation::Screenshot] documents, which the frontend build turns
        /// into static files.
        package_screenshots: Vec<Screenshot>,
        #[serde(skip_serializing_if = "Option::is_none")]
        package_dep_count: Option<u64>,
        #[serde(skip_serializing_if = "Option::is_none")]
        package_repology_repos: Option<u64>,
    },
    #[serde(rename = "app")]
    App {
        app_attr_name: String,
        app_platforms: Vec<String>,

        app_type: Option<String>,

        app_bin: Option<PathBuf>,
    },
    #[serde(rename = "option")]
    Option {
        option_source: Option<String>,
        option_name: String,

        option_description: Option<DocString>,

        option_type: Option<String>,

        option_default: Option<DocValue>,

        option_example: Option<DocValue>,

        option_flake: Option<ModulePath>,

        // Only entries for a module as a whole have the fields below.
        #[serde(default, skip_serializing_if = "Vec::is_empty")]
        option_maintainers: Vec<Maintainer>,
        #[serde(default, skip_serializing_if = "Vec::is_empty")]
        option_teams: Vec<Team>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        option_manual_id: Option<String>,
    },
    #[serde(rename = "home-manager-option")]
    HomeManagerOption {
        option_source: Option<String>,
        option_name: String,
        option_description: Option<DocString>,
        option_type: Option<String>,
        option_default: Option<DocValue>,
        option_example: Option<DocValue>,
        option_flake: Option<ModulePath>,
    },
    #[serde(rename = "darwin-option")]
    DarwinOption {
        option_source: Option<String>,
        option_name: String,
        option_description: Option<DocString>,
        option_type: Option<String>,
        option_default: Option<DocValue>,
        option_example: Option<DocValue>,
        option_flake: Option<ModulePath>,
    },
    /// A desktop entry icon, kept apart from the packages that point at it so
    /// that images travel to the browser as cacheable files rather than inside
    /// every search response. The frontend build writes one static file per
    /// document; `package_desktop_icons` maps an entry's icon name to
    /// [Derivation::Icon::icon_file].
    #[serde(rename = "icon")]
    Icon {
        icon_file: String,
        icon_data: String,
    },
    /// A mirrored AppStream screenshot, kept apart from the packages that point
    /// at it for the same reason an icon is. `package_screenshots` names the
    /// file each one is served under.
    #[serde(rename = "screenshot")]
    Screenshot {
        screenshot_file: String,
        screenshot_data: String,
    },
    /// Every desktop entry translation into one locale, kept apart from the
    /// packages for the same reason icons are: all 146 locales inside every
    /// search response would cost more than the images did. The frontend build
    /// writes one static file per document, which a visitor who picks that
    /// language fetches once and then has for the whole corpus.
    #[serde(rename = "localization")]
    Localization {
        localization_locale: String,
        /// Keyed by the string translated rather than by the package that
        /// carried it, so that one English string is translated once however
        /// many packages use it, and a file written by an earlier deploy still
        /// translates every string it knows after an import adds packages.
        localization_strings: BTreeMap<String, String>,
    },
}

// ----- Conversions

impl TryFrom<(import::FlakeEntry, super::Flake)> for Derivation {
    type Error = anyhow::Error;

    fn try_from((d, f): (import::FlakeEntry, super::Flake)) -> Result<Self, Self::Error> {
        Ok(match d {
            import::FlakeEntry::Package {
                attribute_name,
                name,
                version,
                platforms,
                outputs,
                default_output,
                description,
                long_description,
                license,
            } => {
                let package_attr_set: Vec<_> = attribute_name.split(".").collect();
                let package_attr_set: String = (if package_attr_set.len() > 1 {
                    package_attr_set[0]
                } else {
                    "No package set"
                })
                .into();

                let long_description = long_description.map(|s| s.render_markdown()).transpose()?;

                let license_list = license.map(OneOrMany::into_list).unwrap_or_default();

                let package_license_expression = build_license_expression(&license_list);

                let package_license: Vec<License> = license_list
                    .into_iter()
                    .flat_map(|sos| sos.0.flatten())
                    .map(|l| l.into())
                    .collect();
                let package_license_set: Vec<String> =
                    package_license.iter().map(|l| l.display_name()).collect();

                let maintainer: Maintainer = f.into();

                Derivation::Package {
                    package_attr_name: attribute_name.clone(),
                    package_attr_set,
                    package_pname: name.clone(),
                    package_pversion: version,
                    package_platforms: platforms,
                    package_outputs: outputs,
                    package_default_output: Some(default_output),
                    package_programs: Vec::new(),
                    package_mainProgram: None,
                    package_license,
                    package_license_set,
                    package_license_expression,
                    package_description: description.clone(),
                    package_maintainers: vec![maintainer.clone()],
                    package_maintainers_set: maintainer.name.map_or(vec![], |n| vec![n]),
                    package_teams: Vec::new(),
                    package_teams_set: Vec::new(),
                    package_longDescription: long_description,
                    package_hydra: (),
                    package_system: String::new(),
                    package_homepage: Vec::new(),
                    package_position: None,
                    package_nixos_modules: Vec::new(),
                    // Flakes carry no desktop entries; only nixpkgs indexes them.
                    package_desktop_entries: Vec::new(),
                    package_desktop_icons: HashMap::new(),
                    package_icon: None,
                    package_categories_set: Vec::new(),
                    package_mime_types_set: Vec::new(),
                    package_problems: Vec::new(),
                    package_problem_kinds_set: Vec::new(),
                    package_app_categories: Vec::new(),
                    package_component_ids: Vec::new(),
                    package_screenshots: Vec::new(),
                    package_dep_count: None,
                    package_repology_repos: None,
                }
            }
            import::FlakeEntry::App {
                bin,
                attribute_name,
                platforms,
                app_type,
            } => Derivation::App {
                app_attr_name: attribute_name,
                app_platforms: platforms,
                app_bin: bin,
                app_type,
            },
            import::FlakeEntry::Option(option) => option.try_into()?,
        })
    }
}

impl TryFrom<import::NixpkgsEntry> for Derivation {
    type Error = anyhow::Error;

    fn try_from(entry: import::NixpkgsEntry) -> Result<Self, Self::Error> {
        Ok(match entry {
            import::NixpkgsEntry::Derivation {
                attribute,
                package,
                programs,
                nixos_modules,
                dep_count,
                repology_repos,
                duplicate_app,
            } => {
                let package_attr_set: Vec<_> = attribute.split(".").collect();
                let package_attr_set: String = (if package_attr_set.len() > 1 {
                    package_attr_set[0]
                } else {
                    "No package set"
                })
                .into();

                let license_list = package
                    .meta
                    .license
                    .map_or(Default::default(), OneOrMany::into_list);

                let package_license_expression = build_license_expression(&license_list);

                let package_license: Vec<License> = license_list
                    .into_iter()
                    .flat_map(|sos| sos.0.flatten())
                    .map(|l| l.into())
                    .collect();

                let package_license_set = package_license
                    .iter()
                    .map(|l: &License| l.display_name())
                    .collect();

                let platforms: HashSet<String> =
                    package.meta.platforms.unwrap_or_default().collect();

                let bad_platforms: HashSet<String> =
                    package.meta.bad_platforms.unwrap_or_default().collect();

                let platforms: Vec<String> =
                    platforms.difference(&bad_platforms).cloned().collect();

                let package_maintainers: Vec<Maintainer> = package
                    .meta
                    .maintainers
                    .map_or(Default::default(), Flatten::flatten)
                    .into_iter()
                    .map(Into::into)
                    .collect();

                let package_maintainers_set = package_maintainers
                    .iter()
                    .flat_map(|m| m.name.to_owned())
                    .collect();

                let package_teams: Vec<Team> = package
                    .meta
                    .teams
                    .map_or(Default::default(), Flatten::flatten)
                    .into_iter()
                    .map(Into::into)
                    .collect();

                let package_teams_set = package_teams
                    .iter()
                    .flat_map(|m| m.shortName.to_owned())
                    .collect();

                let desktop_entries = package.desktop_entries;

                // A package's entries repeat the same categories often enough
                // that aggregating on the raw lists would double-count it.
                let flatten_entries = |pick: fn(&DesktopEntry) -> &Vec<String>| {
                    let mut values: Vec<String> = desktop_entries
                        .iter()
                        .flat_map(|entry| pick(entry).iter().cloned())
                        .collect::<HashSet<String>>()
                        .into_iter()
                        .collect();
                    values.sort();
                    values
                };
                let package_categories_set = flatten_entries(|entry| &entry.categories);
                let package_mime_types_set = flatten_entries(|entry| &entry.mime_types);
                let (package_problems, package_problem_kinds_set) =
                    convert_problems(package.meta.problems);
                let package_app_categories = if duplicate_app {
                    Vec::new()
                } else {
                    desktop_entries
                        .iter()
                        .filter(|entry| !entry.no_display)
                        .flat_map(|entry| entry.categories.iter().cloned())
                        .collect::<BTreeSet<String>>()
                        .into_iter()
                        .collect()
                };

                let long_description = package
                    .meta
                    .long_description
                    .map(|s| s.render_markdown())
                    .transpose()?;

                let position: Option<String> = package.meta.position.map(|p| {
                    if p.starts_with("/nix/store") {
                        p.split("/").skip(4).collect::<Vec<&str>>().join("/")
                    } else {
                        p
                    }
                });

                Derivation::Package {
                    package_attr_name: attribute.clone(),
                    package_attr_set,
                    package_pname: package.pname.clone(),
                    package_pversion: package.version,
                    package_platforms: platforms,
                    package_outputs: package.outputs.into_keys().collect(),
                    package_default_output: package.default_output,
                    package_programs: programs,
                    package_mainProgram: package.meta.main_program,
                    package_license,
                    package_license_set,
                    package_license_expression,
                    package_maintainers,
                    package_maintainers_set,
                    package_teams,
                    package_teams_set,
                    package_description: package.meta.description.clone(),
                    package_longDescription: long_description,
                    package_hydra: (),
                    package_system: package.system,
                    package_homepage: package
                        .meta
                        .homepage
                        .map_or(Default::default(), OneOrMany::into_list),
                    package_position: position,
                    package_nixos_modules: nixos_modules,
                    package_desktop_entries: desktop_entries,
                    package_desktop_icons: package.icons,
                    package_icon: package.fallback_icon,
                    package_categories_set,
                    package_mime_types_set,
                    package_problems,
                    package_problem_kinds_set,
                    package_app_categories,
                    package_component_ids: package.component_ids,
                    package_screenshots: package.screenshots,
                    package_dep_count: dep_count,
                    package_repology_repos: repology_repos,
                }
            }
            import::NixpkgsEntry::Option(option) => option.try_into()?,
            import::NixpkgsEntry::HomeManagerOption(NixOption {
                declarations,
                description,
                name,
                option_type,
                default,
                example,
                flake,
                ..
            }) => Derivation::HomeManagerOption {
                option_source: declarations.get(0).map(Clone::clone),
                option_name: name,
                option_description: description,
                option_default: default,
                option_example: example,
                option_flake: flake,
                option_type,
            },
            import::NixpkgsEntry::DarwinOption(NixOption {
                declarations,
                description,
                name,
                option_type,
                default,
                example,
                flake,
                ..
            }) => Derivation::DarwinOption {
                option_source: declarations.get(0).map(Clone::clone),
                option_name: name,
                option_description: description,
                option_default: default,
                option_example: example,
                option_flake: flake,
                option_type,
            },
            import::NixpkgsEntry::Icon { file, data } => Derivation::Icon {
                icon_file: file,
                icon_data: data,
            },
            import::NixpkgsEntry::Screenshot { file, data } => Derivation::Screenshot {
                screenshot_file: file,
                screenshot_data: data,
            },
            import::NixpkgsEntry::Localization { locale, strings } => Derivation::Localization {
                localization_locale: locale,
                localization_strings: strings,
            },
        })
    }
}

impl TryFrom<import::NixOption> for Derivation {
    type Error = anyhow::Error;

    fn try_from(
        NixOption {
            declarations,
            description,
            name,
            option_type,
            default,
            example,
            flake,
            maintainers,
            teams,
            manual_id,
        }: import::NixOption,
    ) -> Result<Self, Self::Error> {
        Ok(Derivation::Option {
            option_source: declarations.get(0).map(Clone::clone),
            option_name: name.clone(),
            option_description: description,
            option_default: default,
            option_example: example,
            option_flake: flake,
            option_type,
            option_maintainers: maintainers
                .map_or_else(Vec::new, Flatten::flatten)
                .into_iter()
                .map(Into::into)
                .collect(),
            option_teams: teams
                .map_or_else(Vec::new, Flatten::flatten)
                .into_iter()
                .map(Into::into)
                .collect(),
            option_manual_id: manual_id,
        })
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Maintainer {
    name: Option<String>,
    github: Option<String>,
    email: Option<String>,
}

impl From<import::Maintainer> for Maintainer {
    fn from(import: import::Maintainer) -> Self {
        match import {
            import::Maintainer::Full {
                name,
                github,
                email,
            } => Maintainer {
                name,
                github,
                email,
            },
            import::Maintainer::Simple(name) => Maintainer {
                name: Some(name),
                github: None,
                email: None,
            },
        }
    }
}

impl From<super::Flake> for Maintainer {
    fn from(flake: super::Flake) -> Self {
        let github = flake
            .source
            .and_then(|source| match source {
                super::Source::Github { owner, .. } => Some(owner),
                _ => None,
            })
            .unwrap_or_else(|| "Maintainer Unknown".to_string());

        Maintainer {
            github: Some(github),
            email: None,
            name: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[allow(non_snake_case)]
pub struct Team {
    members: Vec<Maintainer>,
    scope: Option<String>,
    shortName: Option<String>,
    githubTeams: Vec<String>,
}

impl From<import::Team> for Team {
    fn from(import: import::Team) -> Self {
        match import {
            import::Team::Full {
                members,
                scope,
                shortName,
                githubTeams,
            } => Team {
                members: members
                    .map(OneOrMany::into_list)
                    .unwrap_or_default()
                    .into_iter()
                    .map(Maintainer::from)
                    .collect(),
                scope,
                shortName,
                githubTeams: githubTeams
                    .map(OneOrMany::into_list)
                    .unwrap_or_default()
                    .into_iter()
                    .collect(),
            },
            #[allow(non_snake_case)]
            import::Team::Simple(shortName) => Team {
                shortName: Some(shortName),
                scope: None,
                members: Vec::new(),
                githubTeams: Vec::new(),
            },
        }
    }
}

// ----- output type

/// Export type that brings together derivation and optional flake info
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Export {
    #[serde(flatten)]
    flake: Option<Flake>,

    #[serde(flatten)]
    item: Derivation,
}

impl Export {
    /// Construct Export from Flake and Flake entry
    pub fn flake(flake: Flake, item: import::FlakeEntry) -> anyhow::Result<Self> {
        Ok(Self {
            flake: Some(flake.clone()),
            item: Derivation::try_from((item, flake))?,
        })
    }

    /// Construct Export from NixpkgsEntry
    pub fn nixpkgs(item: import::NixpkgsEntry) -> anyhow::Result<Self> {
        Ok(Self {
            flake: None,
            item: Derivation::try_from(item)?,
        })
    }

    /// The id of an image document in the shared image index: its type and
    /// its file name. The file name contains a hash of the image, thus one id
    /// always identifies the same image. `None` if the document is not an
    /// image.
    pub fn image_id(&self) -> Option<String> {
        match &self.item {
            Derivation::Icon { icon_file, .. } => Some(format!("icon-{icon_file}")),
            Derivation::Screenshot {
                screenshot_file, ..
            } => Some(format!("screenshot-{screenshot_file}")),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_convert_team_github() {
        let team = serde_json::from_str::<import::Team>(
            r#"{
                "github": "podman",
                "githubId": 3806184,
                "members": [],
                "scope": "Maintain Podman and CRI-O related packages and modules.",
                "shortName": "podman"
            }"#,
        )
        .unwrap();
        assert_eq!(Team::from(team).githubTeams, ["podman"]);
    }

    #[test]
    fn test_convert_problems() {
        let problems = serde_json::from_str(
            r#"{
                "unsupportedPython": {"kind": "broken", "message": "not for python3.14"},
                "broken": {"message": "This package is broken."},
                "removal": {
                    "kind": "removal",
                    "message": "Remove it.",
                    "urls": ["https://example.org/"]
                }
            }"#,
        )
        .unwrap();

        let (problems, kinds) = convert_problems(Some(problems));

        assert_eq!(
            problems,
            vec![
                PackageProblem {
                    kind: "broken".into(),
                    message: Some("This package is broken.".into()),
                    urls: vec![],
                },
                PackageProblem {
                    kind: "removal".into(),
                    message: Some("Remove it.".into()),
                    urls: vec!["https://example.org/".into()],
                },
                PackageProblem {
                    kind: "broken".into(),
                    message: Some("not for python3.14".into()),
                    urls: vec![],
                },
            ]
        );
        assert_eq!(
            kinds,
            vec!["broken", "not deprecated", "not maintainerless", "removal"]
        );
    }

    #[test]
    fn test_convert_problems_without_problems() {
        let (problems, kinds) = convert_problems(Some(BTreeMap::new()));
        assert!(problems.is_empty());
        assert_eq!(
            kinds,
            vec![
                "not broken",
                "not deprecated",
                "not maintainerless",
                "not removal"
            ]
        );
    }

    /// A kind that is not in `PROBLEM_KINDS` must not be lost.
    #[test]
    fn test_convert_problems_unknown_kind() {
        let problems = serde_json::from_str(r#"{"new": {}}"#).unwrap();
        let (_, kinds) = convert_problems(Some(problems));
        assert!(kinds.contains(&"new".to_string()));
        assert!(kinds.contains(&"not broken".to_string()));
    }

    /// Channels from before `meta.problems` do not tell if a package is
    /// broken, so the index must not claim that it is `not broken`.
    #[test]
    fn test_convert_problems_missing() {
        let (problems, kinds) = convert_problems(None);
        assert!(problems.is_empty());
        assert!(kinds.is_empty());
    }

    #[test]
    fn test_option() {
        let option: NixOption = serde_json::from_str(r#"
        {
            "declarations":["/nix/store/s1q1238ahiks5a4g6j6qhhfb3rlmamvz-source/nixos/modules/system/boot/luksroot.nix"],
            "default": {"one": 1, "two" : { "three": "tree", "four": []}},
            "description":"Commands that should be run right after we have mounted our LUKS device.\n",
            "example":null,
            "internal":false,
            "loc":["boot","initrd","luks","devices","<name>","postOpenCommands"],
            "name":"boot.initrd.luks.devices.<name>.postOpenCommands",
            "readOnly":false,
            "type": "boolean",
            "visible":true
        }"#).unwrap();

        let option: Derivation = option.try_into().unwrap();

        println!("{}", serde_json::to_string_pretty(&option).unwrap());
    }

    #[test]
    fn test_module_entry() {
        let option: NixOption = serde_json::from_str(
            r#"
        {
            "declarations": ["nixos/modules/services/web-apps/foo.nix"],
            "description": "Foo serves.",
            "entry_type": "option",
            "loc": ["services", "foo"],
            "name": "services.foo",
            "maintainers": [{"name": "Jane", "github": "jane", "email": "jane@example.com"}],
            "teams": [{"shortName": "Foo", "scope": null, "github": "foo-team"}],
            "manual_id": "foo"
        }"#,
        )
        .unwrap();
        let option: Derivation = option.try_into().unwrap();
        let option = serde_json::to_value(&option).unwrap();

        assert_eq!(option["type"], "option");
        assert_eq!(option["option_type"], serde_json::Value::Null);
        assert_eq!(option["option_manual_id"], "foo");
        assert_eq!(option["option_maintainers"][0]["github"], "jane");
        assert_eq!(option["option_teams"][0]["shortName"], "Foo");
        assert_eq!(option["option_teams"][0]["githubTeams"][0], "foo-team");
    }

    #[test]
    fn test_license_from_import() {
        use crate::data::import;
        let import_license = import::License::Full {
            fullName: Some("GNU General Public License v3.0 only".to_string()),
            shortName: Some("GPL v3".to_string()),
            spdxId: Some("GPL-3.0-only".to_string()),
            url: Some("https://spdx.org/licenses/GPL-3.0-only.html".to_string()),
        };

        let export_license = License::from(import_license.clone());
        assert_eq!(
            export_license.fullName,
            Some("GNU General Public License v3.0 only".to_string())
        );
        assert_eq!(export_license.shortName, Some("GPL v3".to_string()));
        assert_eq!(export_license.spdxId, Some("GPL-3.0-only".to_string()));
        assert_eq!(
            export_license.url,
            Some("https://spdx.org/licenses/GPL-3.0-only.html".to_string())
        );

        let export_expr = LicenseExpression::from(import_license);
        if let LicenseExpression::Leaf {
            full_name,
            short_name,
            spdx_id,
            url,
        } = export_expr
        {
            assert_eq!(
                full_name,
                Some("GNU General Public License v3.0 only".to_string())
            );
            assert_eq!(short_name, Some("GPL v3".to_string()));
            assert_eq!(spdx_id, Some("GPL-3.0-only".to_string()));
            assert_eq!(
                url,
                Some("https://spdx.org/licenses/GPL-3.0-only.html".to_string())
            );
        } else {
            panic!("Expected LicenseExpression::Leaf");
        }
    }

    #[test]
    fn test_license_display_name_fallback() {
        let l1 = License {
            fullName: Some("MIT License".to_string()),
            shortName: Some("mit".to_string()),
            spdxId: Some("MIT".to_string()),
            url: None,
        };
        assert_eq!(l1.display_name(), "MIT");

        let l2 = License {
            fullName: Some("MIT License".to_string()),
            shortName: Some("mit".to_string()),
            spdxId: None,
            url: None,
        };
        assert_eq!(l2.display_name(), "mit");

        let l3 = License {
            fullName: Some("Custom License".to_string()),
            shortName: None,
            spdxId: None,
            url: None,
        };
        assert_eq!(l3.display_name(), "Custom License");

        let l4 = License {
            fullName: None,
            shortName: None,
            spdxId: None,
            url: None,
        };
        assert_eq!(l4.display_name(), "custom");
    }
}
