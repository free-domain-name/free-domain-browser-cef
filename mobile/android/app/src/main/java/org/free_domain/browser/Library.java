// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * The two lists the browser keeps for the person using it -- the pages they
 * asked to keep and the pages they have been to -- and the two settings this
 * shell has.
 *
 * <p>Nothing here touches Android: the app hands in a {@link Store} backed by
 * {@code SharedPreferences}, and the checks hand in a map, so the same rules run
 * on a JVM with no device. That is this shell's version of the iOS
 * {@code Library.swift}, with one difference: iOS writes one JSON file, this
 * writes one line per page, because a line needs no parser and a torn write can
 * only lose the row that was being written.
 */
public final class Library {
    /** A history longer than this stops being a convenience. */
    public static final int HISTORY_LIMIT = 500;

    /** The three values {@link #theme()} accepts. */
    public static final List<String> THEMES =
            Collections.unmodifiableList(Arrays.asList("system", "light", "dark"));

    private static final String KEY_BOOKMARKS = "library.bookmarks";
    private static final String KEY_HISTORY = "library.history";
    private static final String KEY_HOME = "settings.home";
    private static final String KEY_THEME = "settings.theme";
    /** Where a line that could not be read is kept instead of overwritten. */
    private static final String KEY_ASIDE = "library.unreadable";

    /** The storage the lists live in. */
    public interface Store {
        String get(String key);

        void put(String key, String value);
    }

    /** Where the answers go: Log on a device, nothing on a JVM. */
    public interface Logger {
        void log(String line);
    }

    /** One page in either list. */
    public static final class Row {
        public final String name;
        public final String address;

        Row(String name, String address) {
            this.name = name;
            this.address = address;
        }
    }

    private final Store store;
    private final Logger logger;
    private final List<Row> bookmarks = new ArrayList<>();
    private final List<Row> history = new ArrayList<>();
    private String home = "";
    private String theme = "system";

    public Library(Store store) {
        this(store, null);
    }

    public Library(Store store, Logger logger) {
        this.store = store;
        this.logger = logger;
        load();
    }

    public List<Row> bookmarks() {
        return Collections.unmodifiableList(bookmarks);
    }

    public List<Row> history() {
        return Collections.unmodifiableList(history);
    }

    public String home() {
        return home;
    }

    public String theme() {
        return theme;
    }

    // MARK: - Bookmarks

    public boolean isBookmarked(String address) {
        String key = key(address);
        if (key.isEmpty()) {
            return false;
        }
        for (Row row : bookmarks) {
            if (key(row.address).equals(key)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Keeps the page, or drops it if it was already kept: the star in the bar
     * is one button and it has to answer the question it asks.
     *
     * @return whether the page is kept afterwards
     */
    public boolean toggleBookmark(String name, String address) {
        String key = key(address);
        if (key.isEmpty()) {
            return false;
        }
        for (int i = 0; i < bookmarks.size(); i++) {
            if (key(bookmarks.get(i).address).equals(key)) {
                Row dropped = bookmarks.remove(i);
                saveBookmarks();
                log("[library] dropped the bookmark for " + dropped.address);
                return false;
            }
        }
        String title = title(name, address);
        bookmarks.add(0, new Row(title, address.trim()));
        saveBookmarks();
        log("[library] bookmarked " + address + " as " + title);
        return true;
    }

    public boolean removeBookmark(String address) {
        String key = key(address);
        for (int i = 0; i < bookmarks.size(); i++) {
            if (key(bookmarks.get(i).address).equals(key)) {
                Row dropped = bookmarks.remove(i);
                saveBookmarks();
                log("[library] dropped the bookmark for " + dropped.address);
                return true;
            }
        }
        return false;
    }

    /**
     * Renames what a list already holds for an address, in place. A page's
     * title usually arrives after the page has drawn, and a list that reordered
     * itself to learn the title would be a list nobody can trust.
     *
     * @return whether a row changed
     */
    public boolean rename(String address, String name) {
        String key = key(address);
        if (key.isEmpty()) {
            return false;
        }
        String title = title(name, address);
        boolean changed = rename(bookmarks, key, title);
        boolean inHistory = rename(history, key, title);
        if (changed) {
            saveBookmarks();
        }
        if (inHistory) {
            saveHistory();
        }
        if (changed || inHistory) {
            log("[library] renamed " + address + " to " + title);
        }
        return changed || inHistory;
    }

    private static boolean rename(List<Row> rows, String key, String title) {
        boolean changed = false;
        for (int i = 0; i < rows.size(); i++) {
            Row row = rows.get(i);
            if (!key(row.address).equals(key) || row.name.equals(title)) {
                continue;
            }
            rows.set(i, new Row(title, row.address));
            changed = true;
        }
        return changed;
    }

    // MARK: - History

    /**
     * Records a visit. The newest entry wins: visiting the same page twice
     * moves it to the front instead of growing the list with a second copy.
     */
    public void record(String name, String address) {
        String key = key(address);
        if (key.isEmpty()) {
            return;
        }
        String title = title(name, address);
        history.removeIf(row -> key(row.address).equals(key));
        history.add(0, new Row(title, address.trim()));
        while (history.size() > HISTORY_LIMIT) {
            history.remove(history.size() - 1);
        }
        saveHistory();
        log("[library] recorded " + address + " as " + title + ", " + history.size() + " in the list");
    }

    public boolean removeHistory(String address) {
        String key = key(address);
        for (int i = 0; i < history.size(); i++) {
            if (key(history.get(i).address).equals(key)) {
                Row dropped = history.remove(i);
                saveHistory();
                log("[library] removed " + dropped.address + " from the history");
                return true;
            }
        }
        return false;
    }

    public void clearHistory() {
        int count = history.size();
        history.clear();
        saveHistory();
        log("[library] cleared " + count + " history entries");
    }

    // MARK: - Settings

    /**
     * The page an empty address goes to. Empty means the start page, the same
     * rule the desktop build uses for its home button.
     */
    public void setHome(String next) {
        home = sanitizeHome(next);
        store.put(KEY_HOME, home);
        log("[settings] saved home=\"" + home + "\" theme=" + theme);
    }

    /** {@code system}, {@code light} or {@code dark}; anything else is system. */
    public void setTheme(String next) {
        theme = THEMES.contains(next) ? next : "system";
        store.put(KEY_THEME, theme);
        log("[settings] saved home=\"" + home + "\" theme=" + theme);
    }

    static String sanitizeHome(String next) {
        String trimmed = next == null ? "" : next.trim();
        return trimmed.length() > 2048 ? trimmed.substring(0, 2048) : trimmed;
    }

    // MARK: - Storage

    private void load() {
        home = sanitizeHome(store.get(KEY_HOME));
        String storedTheme = store.get(KEY_THEME);
        theme = THEMES.contains(storedTheme) ? storedTheme : "system";
        readRows(store.get(KEY_BOOKMARKS), bookmarks, KEY_BOOKMARKS);
        readRows(store.get(KEY_HISTORY), history, KEY_HISTORY);
        while (history.size() > HISTORY_LIMIT) {
            history.remove(history.size() - 1);
        }
    }

    /**
     * Reads lines of {@code name TAB address}, keeps the lines it understands
     * and parks the others under {@link #KEY_ASIDE} rather than overwriting
     * them on the next save.
     */
    private void readRows(String blob, List<Row> into, String storedKey) {
        if (blob == null || blob.isEmpty()) {
            return;
        }
        StringBuilder aside = new StringBuilder();
        for (String line : blob.split("\n")) {
            if (line.isEmpty()) {
                continue;
            }
            int tab = line.indexOf('\t');
            if (tab < 0) {
                aside.append(line).append('\n');
                continue;
            }
            String name = line.substring(0, tab);
            String address = line.substring(tab + 1);
            if (address.isEmpty()) {
                aside.append(line).append('\n');
                continue;
            }
            into.add(new Row(name, address));
        }
        if (aside.length() > 0) {
            store.put(KEY_ASIDE, aside.toString());
            log("[library] kept " + aside.toString().split("\n").length + " unreadable line(s) from " + storedKey);
        }
    }

    private void saveBookmarks() {
        store.put(KEY_BOOKMARKS, join(bookmarks));
    }

    private void saveHistory() {
        store.put(KEY_HISTORY, join(history));
    }

    private static String join(List<Row> rows) {
        StringBuilder builder = new StringBuilder();
        for (Row row : rows) {
            builder.append(cleanField(row.name)).append('\t').append(cleanField(row.address)).append('\n');
        }
        return builder.toString();
    }

    /** A field cannot carry the two characters the format uses. */
    private static String cleanField(String value) {
        return value == null ? "" : value.replace('\t', ' ').replace('\n', ' ').replace('\r', ' ');
    }

    private void log(String line) {
        if (logger != null) {
            logger.log(line);
        }
    }

    // MARK: - Comparing addresses

    /**
     * Addresses are compared without their surrounding space and without the
     * case of the scheme and host, because {@code FDN://Name} and
     * {@code fdn://name} are the same page to everyone except a string
     * comparison. Anything the parser cannot see as {@code scheme://authority}
     * is compared as a lowercased string, which keeps {@code data:} and
     * {@code about:blank} out of the lists without a special case.
     */
    public static String key(String address) {
        String trimmed = address == null ? "" : address.trim();
        String lower = trimmed.toLowerCase(Locale.ROOT);
        int separator = lower.indexOf("://");
        if (separator < 0) {
            return lower;
        }
        int start = separator + 3;
        int end = start;
        while (end < trimmed.length() && "/?#".indexOf(trimmed.charAt(end)) < 0) {
            end++;
        }
        return lower.substring(0, start)
                + trimmed.substring(start, end).toLowerCase(Locale.ROOT)
                + trimmed.substring(end);
    }

    /** The title a row shows: the page's own, or its address when it has none. */
    public static String title(String name, String fallback) {
        String trimmed = name == null ? "" : name.trim();
        return trimmed.isEmpty() ? fallback : trimmed;
    }
}
