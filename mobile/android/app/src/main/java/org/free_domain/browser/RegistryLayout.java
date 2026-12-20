// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

/**
 * The parts of the registry contract that need no network and no JSON: where a
 * name lives in the sharded registry and what the registry's answer means.
 *
 * <p>The desktop core and the iOS client answer the same way, and
 * {@code verification/fixtures/registry-contract.txt} holds all three to it.
 * Keeping these two answers in a class of their own is what lets the Android
 * runner check them on a plain JVM: {@code RegistryClient} needs
 * {@code org.json}, which only exists on a device.
 */
final class RegistryLayout {
    private RegistryLayout() {}

    /** The body is a record. */
    static final String RECORD = "record";

    /** The name is not in the registry: the browser falls through to DNS. */
    static final String NOT_REGISTERED = "not-registered";

    /** The registry itself could not be read, which is not the same thing. */
    static final String UNREACHABLE = "unreachable";

    static String shardPath(String domain) {
        StringBuilder key = new StringBuilder(domain.replace(".", ""));
        while (key.length() < 4) {
            key.append('_');
        }
        String four = key.substring(0, 4);
        StringBuilder path = new StringBuilder();
        for (int i = 0; i < four.length(); i++) {
            path.append(four.charAt(i)).append('/');
        }
        return path.append(domain).append(".json").toString();
    }

    /**
     * Only a plain 200 carries a record. A redirect or a partial answer is a
     * broken registry, not a record, and the other two clients read it that way
     * too.
     */
    static String outcome(int status) {
        if (status == 200) {
            return RECORD;
        }
        if (status == 404) {
            return NOT_REGISTERED;
        }
        return UNREACHABLE;
    }
}
