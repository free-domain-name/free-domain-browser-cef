// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

/** One record from the Free Domain Name registry. */
final class RegistryRecord {
    final String domain;
    final String targetUrl;
    final String ownerGithub;
    final long ttl;

    RegistryRecord(String domain, String targetUrl, String ownerGithub, long ttl) {
        this.domain = domain;
        this.targetUrl = targetUrl;
        this.ownerGithub = ownerGithub;
        this.ttl = ttl;
    }
}
