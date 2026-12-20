// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation

/// Holds the iOS client to the shared registry contract.
///
/// `verification/fixtures/registry-contract.txt` is the answer the desktop
/// core and the Android shell give as well, and their runners read the same
/// file, so a change made here alone fails the check.
///
///     swiftc -o registry-contract \
///       mobile/ios/FreeDomainBrowser/RegistryClient.swift \
///       mobile/ios/tools/registry-contract/main.swift
///     ./registry-contract verification/fixtures/registry-contract.txt
///
/// or, for all three clients at once, `./scripts/check-registry-contract.sh`.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("ios: " + message + "\n").utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    fail("usage: registry-contract <fixture>")
}

let text: String
do {
    text = try String(contentsOfFile: arguments[1], encoding: .utf8)
} catch {
    fail("cannot read \(arguments[1]): \(error)")
}

/// The fixture is line oriented: the first field says what the line is about
/// and the rest are tab separated, so a record body may hold spaces.
var cases: [String: [[String]]] = [:]
for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
    let fields = line.components(separatedBy: "\t")
    cases[fields[0], default: []].append(fields)
}

var checked = 0

for fields in cases["shard"] ?? [] {
    guard fields.count == 3 else { fail("a shard line needs a name and a path") }
    let path = RegistryClient.shardPath(for: fields[1])
    guard path == fields[2] else {
        fail("the shard path of \(fields[1]) is \(path), not \(fields[2])")
    }
    checked += 1
}

for fields in cases["record"] ?? [] {
    guard fields.count == 6 else { fail("a record line is name, url, owner, ttl, body") }
    let record: RegistryRecord
    do {
        record = try JSONDecoder().decode(RegistryRecord.self, from: Data(fields[5].utf8))
    } catch {
        fail("cannot decode \(fields[5]): \(error)")
    }
    guard record.domain == fields[1] else { fail("record domain is \(record.domain)") }
    guard record.target_url == fields[2] else { fail("record target is \(record.target_url)") }
    guard (record.owner_github ?? "-") == fields[3] else {
        fail("record owner is \(record.owner_github ?? "nil")")
    }
    guard String(record.ttl ?? -1) == fields[4] else {
        fail("record ttl is \(record.ttl.map(String.init) ?? "nil")")
    }
    checked += 1
}

for fields in cases["status"] ?? [] {
    guard fields.count == 3 else { fail("a status line is a number and an outcome") }
    guard let status = Int(fields[1]) else { fail("\(fields[1]) is not a status") }
    let outcome = RegistryClient.outcome(forStatus: status).rawValue
    guard outcome == fields[2] else {
        fail("status \(status) is read as \(outcome), not \(fields[2])")
    }
    checked += 1
}

guard checked > 0 else { fail("the fixture held no cases") }
print("ios: \(checked) cases match the contract")
