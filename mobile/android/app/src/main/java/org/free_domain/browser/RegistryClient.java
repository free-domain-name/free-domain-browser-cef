// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.MalformedURLException;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/**
 * Reads registry records from the raw GitHub CDN and caches them.
 *
 * <p>The shard path is the domain with the dots removed, padded to four
 * characters with {@code _} and split one character per directory:
 * {@code example.com -> e/x/a/m/example.com.json} and
 * {@code a.co -> a/c/o/_/a.co.json}.
 */
final class RegistryClient {
    static final String BASE = "https://raw.githubusercontent.com/free-domain-name/registry/main";

    private static final long NEGATIVE_TTL_MS = 300_000L;
    private static final int TIMEOUT_MS = 12_000;

    private static final class Entry {
        final RegistryRecord record;
        final long expiresAt;

        Entry(RegistryRecord record, long expiresAt) {
            this.record = record;
            this.expiresAt = expiresAt;
        }
    }

    private final Map<String, Entry> cache = new HashMap<>();

    static String normalize(String domain) {
        String value = domain == null ? "" : domain.trim().toLowerCase(java.util.Locale.ROOT);
        int start = 0;
        int end = value.length();
        while (start < end && value.charAt(start) == '.') {
            start++;
        }
        while (end > start && value.charAt(end - 1) == '.') {
            end--;
        }
        return value.substring(start, end);
    }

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
     * Returns the record, or {@code null} when the name is absent from the
     * registry. Throws when the registry itself could not be read, so callers
     * can tell "not registered" apart from "network trouble".
     */
    RegistryRecord lookup(String rawDomain) throws RegistryException {
        String domain = normalize(rawDomain);
        if (domain.isEmpty() || domain.contains("/")) {
            return null;
        }

        synchronized (cache) {
            Entry entry = cache.get(domain);
            if (entry != null && entry.expiresAt > System.currentTimeMillis()) {
                return entry.record;
            }
        }

        URL url;
        try {
            url = new URL(BASE + "/" + shardPath(domain));
        } catch (MalformedURLException e) {
            throw new RegistryException("The registry address is malformed.");
        }

        HttpURLConnection connection = null;
        try {
            connection = (HttpURLConnection) url.openConnection();
            connection.setConnectTimeout(TIMEOUT_MS);
            connection.setReadTimeout(TIMEOUT_MS);
            connection.setInstanceFollowRedirects(true);
            connection.setRequestProperty("Accept", "application/json");
            connection.setUseCaches(false);

            int status = connection.getResponseCode();
            if (status == HttpURLConnection.HTTP_NOT_FOUND) {
                store(domain, null, NEGATIVE_TTL_MS);
                return null;
            }
            if (status != HttpURLConnection.HTTP_OK) {
                throw new RegistryException("The registry answered " + status + ".");
            }

            String body = read(connection.getInputStream());
            JSONObject json = new JSONObject(body);
            RegistryRecord record = new RegistryRecord(
                    json.optString("domain", domain),
                    json.optString("target_url", ""),
                    json.has("owner_github") ? json.optString("owner_github") : null,
                    json.optLong("ttl", 3600L));
            store(domain, record, Math.max(1L, record.ttl) * 1000L);
            return record;
        } catch (IOException | JSONException e) {
            throw new RegistryException("The registry could not be read.");
        } finally {
            if (connection != null) {
                connection.disconnect();
            }
        }
    }

    private void store(String domain, RegistryRecord record, long ttlMs) {
        synchronized (cache) {
            cache.put(domain, new Entry(record, System.currentTimeMillis() + ttlMs));
        }
    }

    private static String read(InputStream stream) throws IOException {
        try (InputStream input = stream) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[8 * 1024];
            int count;
            while ((count = input.read(buffer)) != -1) {
                out.write(buffer, 0, count);
            }
            return out.toString(StandardCharsets.UTF_8.name());
        }
    }
}
