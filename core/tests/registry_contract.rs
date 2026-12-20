// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

//! Holds the core to the shared registry contract.
//!
//! `verification/fixtures/registry-contract.txt` is the answer the desktop
//! core, the Android shell and the iOS shell all have to give to the same
//! questions: where a name lives in the sharded registry, what a record looks
//! like, and what each HTTP status means. The two phones have runners of their
//! own that read the same file, so a change made in one client and not in the
//! others fails here.

use std::path::PathBuf;

use fdn_core::registry::{LookupOutcome, RegistryClient, RegistryRecord};

fn fixture() -> String {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("verification")
        .join("fixtures")
        .join("registry-contract.txt");
    std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("cannot read {}: {error}", path.display()))
}

/// The fixture is line oriented: the first field says what the line is about
/// and the rest are tab separated, so a record body may hold spaces.
fn lines(kind: &str) -> Vec<Vec<String>> {
    fixture()
        .lines()
        .filter(|line| !line.trim_start().starts_with('#'))
        .filter(|line| !line.trim().is_empty())
        .map(|line| line.split('\t').map(str::to_string).collect::<Vec<_>>())
        .filter(|fields| fields[0] == kind)
        .collect()
}

#[test]
fn every_name_has_the_path_the_other_clients_compute() {
    let cases = lines("shard");
    assert!(cases.len() >= 6, "the fixture lost its shard cases");
    for fields in cases {
        assert_eq!(fields.len(), 3, "a shard line needs a name and a path");
        assert_eq!(
            RegistryClient::shard_path(&fields[1]),
            fields[2],
            "the shard path of {} moved",
            fields[1]
        );
    }
}

#[test]
fn a_record_decodes_into_the_fields_the_shells_read() {
    let cases = lines("record");
    assert!(!cases.is_empty(), "the fixture lost its record cases");
    for fields in cases {
        assert_eq!(
            fields.len(),
            6,
            "a record line is name, url, owner, ttl, body"
        );
        let record: RegistryRecord = serde_json::from_str(&fields[5])
            .unwrap_or_else(|error| panic!("cannot decode {}: {error}", fields[5]));
        assert_eq!(record.domain, fields[1]);
        assert_eq!(record.target_url, fields[2]);
        assert_eq!(record.owner_github, fields[3]);
        assert_eq!(record.ttl.to_string(), fields[4]);
    }
}

#[test]
fn every_status_means_what_the_fixture_says() {
    let cases = lines("status");
    assert!(!cases.is_empty(), "the fixture lost its status cases");
    for fields in cases {
        assert_eq!(fields.len(), 3, "a status line is a number and an outcome");
        let status: u16 = fields[1].parse().expect("a status is a number");
        let expected = match fields[2].as_str() {
            "record" => LookupOutcome::Record,
            "not-registered" => LookupOutcome::NotRegistered,
            "unreachable" => LookupOutcome::Unreachable,
            other => panic!("unknown outcome {other} in the fixture"),
        };
        assert_eq!(outcome(status), expected, "status {status} is misread",);
    }
}

fn outcome(status: u16) -> LookupOutcome {
    fdn_core::registry::outcome_for_status(status)
}
