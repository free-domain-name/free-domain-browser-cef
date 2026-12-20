// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

/**
 * The registry itself could not be read, as opposed to a name that is simply
 * absent from it: callers fall through to public DNS instead of showing the
 * claim page.
 */
final class RegistryException extends Exception {
    RegistryException(String message) {
        super(message);
    }
}
