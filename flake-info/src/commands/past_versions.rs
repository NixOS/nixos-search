use std::cmp::Reverse;
use std::collections::HashMap;

use anyhow::{Context, Result, ensure};
use log::info;
use serde::Deserialize;
use serde::de::DeserializeOwned;

use crate::data::import::PastVersion;

const BASE_URL: &str = "https://raw.githubusercontent.com/fzakaria/nixpkgs-multiverse/main";

/// The `index/versions.json` file of `nixpkgs-multiverse`.
#[derive(Debug, Deserialize)]
struct VersionIndex {
    /// Number of revisions that this index refers to.
    #[serde(rename = "revisionCount")]
    revision_count: usize,
    /// For each attribute and version, the position in `revisions.json` of the
    /// last revision that has the version. It is `None` for a version that is
    /// still in the newest revision.
    attrs: HashMap<String, HashMap<String, Option<usize>>>,
}

/// An entry of the `revisions.json` file of `nixpkgs-multiverse`, which lists
/// the oldest revision first.
#[derive(Debug, Deserialize)]
struct Revision {
    rev: String,
    date: String,
}

/// The versions that `nixos-unstable` had in the past, for each attribute, with
/// the newest first. The source is <https://github.com/fzakaria/nixpkgs-multiverse>.
pub fn get_past_versions(user_agent: Option<&str>) -> Result<HashMap<String, Vec<PastVersion>>> {
    info!("Fetching past package versions from {}", BASE_URL);

    let client = reqwest::blocking::Client::builder()
        .user_agent(crate::user_agent::resolve(user_agent))
        .build()?;
    let index = fetch(&client, "index/versions.json")?;
    let revisions: Vec<Revision> = fetch(&client, "revisions.json")?;
    let versions = join(index, &revisions)?;

    info!("Past versions cover {} attributes", versions.len());
    Ok(versions)
}

fn fetch<T: DeserializeOwned>(client: &reqwest::blocking::Client, path: &str) -> Result<T> {
    let url = format!("{}/{}", BASE_URL, path);
    client
        .get(&url)
        .send()
        .and_then(|response| response.error_for_status())
        .with_context(|| format!("Failed to download {}", url))?
        .json()
        .with_context(|| format!("Could not parse {}", url))
}

/// Replace the positions in the index with the revisions they refer to. The two
/// files are separate downloads, thus an update between them can make the
/// positions refer to the wrong revisions. A different length shows this.
fn join(index: VersionIndex, revisions: &[Revision]) -> Result<HashMap<String, Vec<PastVersion>>> {
    ensure!(
        index.revision_count == revisions.len(),
        "the version index refers to {} revisions, but the revision list has {}",
        index.revision_count,
        revisions.len(),
    );

    Ok(index
        .attrs
        .into_iter()
        .filter_map(|(attribute, versions)| {
            let mut versions: Vec<(usize, String)> = versions
                .into_iter()
                .filter_map(|(version, position)| Some((position?, version)))
                .collect();
            versions.sort_unstable_by_key(|entry| Reverse(entry.clone()));
            let versions: Vec<PastVersion> = versions
                .into_iter()
                .filter_map(|(position, version)| {
                    let revision = revisions.get(position)?;
                    Some(PastVersion {
                        version,
                        rev: revision.rev.clone(),
                        date: revision.date.clone(),
                    })
                })
                .collect();
            (!versions.is_empty()).then_some((attribute, versions))
        })
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn revisions() -> Vec<Revision> {
        serde_json::from_str(
            r#"[
                {"rev": "aaa", "date": "2012-07-05", "name": "nixos-0.1", "narHash": "sha256-a"},
                {"rev": "bbb", "date": "2020-01-01", "name": "nixos-20.03", "narHash": "sha256-b"},
                {"rev": "ccc", "date": "2026-01-01", "name": "nixos-26.05", "narHash": "sha256-c"}
            ]"#,
        )
        .unwrap()
    }

    fn index(revision_count: usize) -> VersionIndex {
        serde_json::from_value(serde_json::json!({
            "revisionCount": revision_count,
            "attrs": {
                "hello": {"2.7": 0, "2.10": 1, "2.12": null},
                "jetbrains.idea": {"2025.1": 1},
                "single": {"1.0": null},
            },
        }))
        .unwrap()
    }

    #[test]
    fn test_join() {
        let versions = join(index(3), &revisions()).unwrap();

        let past = |version: &str, rev: &str, date: &str| PastVersion {
            version: version.to_owned(),
            rev: rev.to_owned(),
            date: date.to_owned(),
        };
        assert_eq!(
            versions["hello"],
            vec![
                past("2.10", "bbb", "2020-01-01"),
                past("2.7", "aaa", "2012-07-05"),
            ]
        );
        assert_eq!(
            versions["jetbrains.idea"],
            vec![past("2025.1", "bbb", "2020-01-01")]
        );
        assert!(!versions.contains_key("single"));
    }

    #[test]
    fn test_join_rejects_files_of_different_updates() {
        assert!(join(index(4), &revisions()).is_err());
    }
}
