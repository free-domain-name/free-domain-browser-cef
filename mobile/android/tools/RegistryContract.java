// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

/**
 * Holds the Android client to the shared registry contract.
 *
 * <p>{@code verification/fixtures/registry-contract.txt} is the answer the
 * desktop core and the iOS client give as well, and their runners read the same
 * file, so a change made here alone fails the check.
 *
 * <p>Compiled and run by {@code scripts/check-registry-contract.sh}:
 *
 * <pre>
 * javac -d out mobile/android/app/src/main/java/org/free_domain/browser/RegistryLayout.java \
 *   mobile/android/tools/RegistryContract.java
 * java -cp out org.free_domain.browser.RegistryContract verification/fixtures/registry-contract.txt
 * </pre>
 *
 * <p>Only the layout and the status answers are checked here. Reading a record
 * body needs {@code org.json}, which exists on a device rather than on a plain
 * JVM; the core and the iOS runners cover that half of the contract.
 */
public final class RegistryContract {
    private RegistryContract() {}

    public static void main(String[] args) throws IOException {
        if (args.length != 1) {
            fail("usage: RegistryContract <fixture>");
        }
        List<String> lines = Files.readAllLines(Path.of(args[0]), StandardCharsets.UTF_8);
        int checked = 0;
        for (String line : lines) {
            String trimmed = line.strip();
            if (trimmed.isEmpty() || trimmed.startsWith("#")) {
                continue;
            }
            // The fields are tab separated so a record body may hold spaces.
            String[] fields = line.split("\t", -1);
            if ("shard".equals(fields[0])) {
                if (fields.length != 3) {
                    fail("a shard line needs a name and a path");
                }
                String path = RegistryLayout.shardPath(fields[1]);
                if (!path.equals(fields[2])) {
                    fail("the shard path of " + fields[1] + " is " + path
                            + ", not " + fields[2]);
                }
                checked++;
            } else if ("status".equals(fields[0])) {
                if (fields.length != 3) {
                    fail("a status line is a number and an outcome");
                }
                int status;
                try {
                    status = Integer.parseInt(fields[1]);
                } catch (NumberFormatException error) {
                    fail(fields[1] + " is not a status");
                    return;
                }
                String outcome = RegistryLayout.outcome(status);
                if (!outcome.equals(fields[2])) {
                    fail("status " + status + " is read as " + outcome
                            + ", not " + fields[2]);
                }
                checked++;
            }
        }
        if (checked == 0) {
            fail("the fixture held no cases");
        }
        System.out.println("android: " + checked + " cases match the contract");
    }

    private static void fail(String message) {
        System.err.println("android: " + message);
        System.exit(1);
    }
}
