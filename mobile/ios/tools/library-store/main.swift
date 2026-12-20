// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

// The command-line half of the iOS library checks: the same
// `LibraryChecks.run` the app runs under `-selftest`, compiled against the same
// sources, so a machine without a simulator can still see the two lists and the
// settings file behave. Built by `scripts/check-ios-library.sh`.

import Foundation

let directory = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("fdn-library-checks-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }

let result = LibraryChecks.run(directory: directory) { line in
    print(line)
}

if result.passed {
    print("ios library: \(result.checks) checks passed")
    exit(0)
} else {
    print("ios library: \(result.failures.count) of \(result.checks) checks failed")
    for failure in result.failures {
        print("  failed: \(failure)")
    }
    exit(1)
}
