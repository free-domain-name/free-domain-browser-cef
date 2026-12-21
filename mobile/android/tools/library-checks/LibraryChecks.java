// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser.tools;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.free_domain.browser.Library;

/**
 * The checks the app runs on a device and a build machine runs with plain
 * javac and java: no SDK, no emulator, no WebView. Every run starts from an
 * empty map, so a failing check names one rule rather than the state its
 * neighbours left behind.
 *
 * <p>The store is a map because that is what {@code SharedPreferences} is from
 * the library's side of the wall; the app passes the real one.
 */
public final class LibraryChecks {
    /** A Store that keeps its values in a map, like SharedPreferences does. */
    static final class MemoryStore implements Library.Store {
        final Map<String, String> values = new HashMap<>();

        @Override
        public String get(String key) {
            return values.get(key);
        }

        @Override
        public void put(String key, String value) {
            values.put(key, value);
        }
    }

    private int passed;
    private int failed;

    public static void main(String[] args) {
        System.exit(run(System.out::println));
    }

    /**
     * Runs every check, printing each result through {@code out}.
     *
     * @return how many checks failed, so the app can log the same number the
     *     build machine prints
     */
    public static int run(java.util.function.Consumer<String> out) {
        LibraryChecks checks = new LibraryChecks();
        checks.out = out;
        return checks.run();
    }

    private java.util.function.Consumer<String> out = System.out::println;

    private int run() {
        check("a page is kept", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("Example Domain", "https://example.com");
            same(1, library.bookmarks().size());
            same("Example Domain", library.bookmarks().get(0).name);
        });

        check("a kept page is reported as kept", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("Example Domain", "https://example.com");
            yes(library.isBookmarked("https://example.com"));
            no(library.isBookmarked("https://example.org"));
        });

        check("the same page in another case is the same page", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("Example Domain", "https://example.com");
            yes(library.isBookmarked("HTTPS://EXAMPLE.COM"));
            same(1, library.bookmarks().size());
        });

        check("the star drops what it kept", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("Example Domain", "https://example.com");
            no(library.toggleBookmark("Example Domain", "https://example.com"));
            same(0, library.bookmarks().size());
        });

        check("a page with no address is not kept", () -> {
            Library library = new Library(new MemoryStore());
            no(library.toggleBookmark("nowhere", "   "));
            same(0, library.bookmarks().size());
        });

        check("the newest visit is first", () -> {
            Library library = new Library(new MemoryStore());
            library.record("First", "https://first.example");
            library.record("Second", "https://second.example");
            same("Second", library.history().get(0).name);
            same(2, library.history().size());
        });

        check("the same page twice is one row", () -> {
            Library library = new Library(new MemoryStore());
            library.record("First", "https://first.example");
            library.record("Second", "https://second.example");
            library.record("Second again", "https://second.example");
            same(2, library.history().size());
            same("Second again", library.history().get(0).name);
        });

        check("a visit with no address is not recorded", () -> {
            Library library = new Library(new MemoryStore());
            library.record("nowhere", "  ");
            same(0, library.history().size());
            // What gets here at all is the tab's rule, not this one: it records
            // http, https and fdn pages and nothing else.
            library.record("Example Domain", "https://example.com");
            same(1, library.history().size());
        });

        check("history stops at its limit", () -> {
            Library library = new Library(new MemoryStore());
            for (int i = 0; i < Library.HISTORY_LIMIT + 5; i++) {
                library.record("Page " + i, "https://page" + i + ".example");
            }
            same(Library.HISTORY_LIMIT, library.history().size());
            same("Page " + (Library.HISTORY_LIMIT + 4), library.history().get(0).name);
        });

        check("one row can be removed", () -> {
            Library library = new Library(new MemoryStore());
            library.record("First", "https://first.example");
            library.record("Second", "https://second.example");
            yes(library.removeHistory("https://first.example"));
            same(1, library.history().size());
            no(library.removeHistory("https://first.example"));
        });

        check("the whole history can be cleared", () -> {
            Library library = new Library(new MemoryStore());
            library.record("First", "https://first.example");
            library.record("Second", "https://second.example");
            library.clearHistory();
            same(0, library.history().size());
        });

        check("bookmarks survive a reload", () -> {
            MemoryStore store = new MemoryStore();
            new Library(store).toggleBookmark("Example Domain", "https://example.com");
            Library again = new Library(store);
            same(1, again.bookmarks().size());
            same("Example Domain", again.bookmarks().get(0).name);
            same("https://example.com", again.bookmarks().get(0).address);
        });

        check("history survives a reload", () -> {
            MemoryStore store = new MemoryStore();
            new Library(store).record("Example Domain", "https://example.com");
            Library again = new Library(store);
            same(1, again.history().size());
            same("https://example.com", again.history().get(0).address);
        });

        check("a page with no title shows its address", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("", "https://example.com");
            same("https://example.com", library.bookmarks().get(0).name);
        });

        check("a title cannot break the file", () -> {
            MemoryStore store = new MemoryStore();
            Library library = new Library(store);
            library.toggleBookmark("two\tlines\nhere", "https://example.com");
            Library again = new Library(store);
            same(1, again.bookmarks().size());
            same("two lines here", again.bookmarks().get(0).name);
        });

        check("an unreadable line is kept aside", () -> {
            MemoryStore store = new MemoryStore();
            store.put("library.bookmarks", "no tab in this line\nExample Domain\thttps://example.com\n");
            Library library = new Library(store);
            same(1, library.bookmarks().size());
            same("no tab in this line\n", store.get("library.unreadable"));
        });

        check("home starts empty", () -> {
            Library library = new Library(new MemoryStore());
            same("", library.home());
        });

        check("home is trimmed and capped", () -> {
            Library library = new Library(new MemoryStore());
            library.setHome("  fdn://hello.fdn  ");
            same("fdn://hello.fdn", library.home());
            StringBuilder longText = new StringBuilder();
            for (int i = 0; i < 3000; i++) {
                longText.append('x');
            }
            library.setHome(longText.toString());
            same(2048, library.home().length());
        });

        check("a hand-edited theme falls back to system", () -> {
            MemoryStore store = new MemoryStore();
            store.put("settings.theme", "neon");
            same("system", new Library(store).theme());
        });

        check("the theme and home survive a reload", () -> {
            MemoryStore store = new MemoryStore();
            Library library = new Library(store);
            library.setHome("fdn://hello.fdn");
            library.setTheme("dark");
            Library again = new Library(store);
            same("fdn://hello.fdn", again.home());
            same("dark", again.theme());
        });

        check("a title learned later renames the row where it is", () -> {
            Library library = new Library(new MemoryStore());
            library.record("https://example.com", "https://example.com");
            library.record("Second", "https://second.example");
            yes(library.rename("https://example.com", "Example Domain"));
            same(2, library.history().size());
            same("Example Domain", library.history().get(1).name);
            no(library.rename("https://example.com", "Example Domain"));
        });

        check("the two lists are separate", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("Kept", "https://kept.example");
            library.record("Visited", "https://visited.example");
            same(1, library.bookmarks().size());
            same(1, library.history().size());
            no(library.isBookmarked("https://visited.example"));
        });

        check("an address is its key", () -> {
            same("fdn://hello.fdn", Library.key("FDN://Hello.FDN"));
            same("https://example.com/x", Library.key("  https://EXAMPLE.com/x  "));
            same("", Library.key("   "));
            same("about:blank", Library.key("ABOUT:BLANK"));
        });

        check("two different pages both stay", () -> {
            Library library = new Library(new MemoryStore());
            library.toggleBookmark("One", "https://one.example");
            library.toggleBookmark("Two", "https://two.example");
            same(2, library.bookmarks().size());
            same("Two", library.bookmarks().get(0).name);
        });

        check("the log says what happened", () -> {
            List<String> lines = new ArrayList<>();
            Library library = new Library(new MemoryStore(), lines::add);
            library.toggleBookmark("Example Domain", "https://example.com");
            library.record("Example Domain", "https://example.com");
            yes(lines.get(0).startsWith("[library] bookmarked "));
            yes(lines.get(1).startsWith("[library] recorded "));
        });

        check("an unreadable file is kept aside", () -> {
            MemoryStore store = new MemoryStore();
            store.put("library.history", "half a line\u0000\n");
            Library library = new Library(store);
            same(0, library.history().size());
            yes(store.get("library.unreadable") != null);
        });

        out.accept("");
        if (failed > 0) {
            out.accept("android library: " + failed + " check(s) failed");
            return failed;
        }
        out.accept("android library: " + passed + " checks passed");
        return 0;
    }

    // MARK: - The little language the checks are written in

    interface Body {
        void run() throws Exception;
    }

    private int seen;

    private void check(String name, Body body) {
        seen++;
        try {
            body.run();
            passed++;
            out.accept("[checks] " + seen + " ok: " + name);
        } catch (Throwable problem) {
            failed++;
            out.accept("[checks] " + seen + " FAILED: " + name + " -- " + problem.getMessage());
        }
    }

    private static void yes(boolean condition) {
        if (!condition) {
            throw new AssertionError("expected yes");
        }
    }

    private static void no(boolean condition) {
        if (condition) {
            throw new AssertionError("expected no");
        }
    }

    private static void same(Object expected, Object actual) {
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError("expected <" + expected + "> but was <" + actual + ">");
        }
    }
}
