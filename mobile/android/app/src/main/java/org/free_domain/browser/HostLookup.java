// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import java.net.InetAddress;
import java.net.UnknownHostException;

/**
 * A deliberately small public-DNS probe. It only decides whether the conflict
 * sheet is worth showing; it is not the registry's authority.
 */
final class HostLookup {
    private HostLookup() {
    }

    static boolean resolves(String host) {
        try {
            InetAddress.getByName(host);
            return true;
        } catch (UnknownHostException | SecurityException e) {
            return false;
        }
    }
}
