// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Resolution and tabs, kept out of the activity.
 *
 * <p>A registry name is resolved here and opened at its target origin: unlike
 * the iOS shell, which serves it through a scheme handler and therefore keeps
 * an opaque origin, Android opens the target URL directly, so subresources,
 * cookies and media behave like any other page. The address bar keeps the name
 * the reader asked for.
 */
final class BrowserModel {
    private static final String TAG = "FreeDomainBrowser";

    private final MainActivity ui;
    private final ExecutorService worker = Executors.newSingleThreadExecutor(runnable -> {
        Thread thread = new Thread(runnable, "fdn-lookup");
        thread.setDaemon(true);
        return thread;
    });
    private final Handler main = new Handler(Looper.getMainLooper());
    private final RegistryClient registry = new RegistryClient();
    private final List<Tab> tabs = new ArrayList<>();

    private Tab active;
    private int nextId = 1;
    private AlertDialog conflictDialog;
    private Library library;

    BrowserModel(MainActivity ui) {
        this.ui = ui;
    }

    /** The lists the shell keeps, or none when a run has no business recording. */
    void attachLibrary(Library library) {
        this.library = library;
    }

    MainActivity activity() {
        return ui;
    }

    Tab activeTab() {
        return active;
    }

    List<Tab> tabs() {
        return tabs;
    }

    int tabCount() {
        return tabs.size();
    }

    // MARK: - Tabs

    void start(String startUrl) {
        if (startUrl == null || startUrl.isEmpty()) {
            newTab(true);
        } else {
            newTab(false);
            navigate(startUrl);
        }
    }

    void newTab(boolean startPage) {
        Tab tab = new Tab(this, nextId++);
        tabs.add(tab);
        if (startPage) {
            tab.showHtml(Pages.start(), Tab.Source.START, "");
        }
        select(tab);
    }

    void select(Tab tab) {
        active = tab;
        ui.refresh();
    }

    void selectActive() {
        if (active == null && !tabs.isEmpty()) {
            active = tabs.get(tabs.size() - 1);
        }
    }

    void close(Tab tab) {
        if (tabs.size() <= 1) {
            return;
        }
        tabs.remove(tab);
        tab.webView.destroy();
        if (active == tab) {
            active = tabs.get(tabs.size() - 1);
        }
        ui.refresh();
    }

    void closeActive() {
        if (active != null) {
            close(active);
        }
    }

    // MARK: - Navigation

    void submit(String text) {
        String value = text == null ? "" : text.trim();
        if (!value.isEmpty()) {
            navigate(value);
        }
    }

    void navigate(String raw) {
        String text = raw == null ? "" : raw.trim();
        if (text.isEmpty()) {
            return;
        }
        if (active == null) {
            newTab(false);
        }
        Tab tab = active;

        Uri parsed = Uri.parse(text);
        String scheme = parsed.getScheme() == null ? "" : parsed.getScheme().toLowerCase(Locale.ROOT);
        if (scheme.equals("http") || scheme.equals("https")) {
            openPublic(tab, text);
            return;
        }
        if (scheme.equals("fdn")) {
            openFdn(tab, text);
            return;
        }

        boolean looksLikeHost = text.contains(".") || text.contains(":");
        if (!looksLikeHost || text.contains(" ")) {
            openPublic(tab, "https://duckduckgo.com/?q=" + Uri.encode(text));
            return;
        }

        String host = text;
        String suffix = "";
        int slash = text.indexOf('/');
        if (slash >= 0) {
            host = text.substring(0, slash);
            suffix = text.substring(slash);
        }
        host = RegistryClient.normalize(host);
        if (host.isEmpty()) {
            return;
        }

        if (host.endsWith(".fdn")) {
            openFdn(tab, "fdn://" + host + suffix);
            return;
        }

        resolveOrdinaryName(tab, host, suffix);
    }

    /** Opens a {@code fdn://} address through the registry, or the claim page. */
    void openFdn(Tab tab, String fdnUrl) {
        Uri uri = Uri.parse(fdnUrl);
        String host = uri.getHost();
        if (host == null || host.isEmpty()) {
            return;
        }
        String name = RegistryClient.normalize(host);
        String path = uri.getEncodedPath() == null ? "" : uri.getEncodedPath();
        if (uri.getEncodedQuery() != null) {
            path = path + "?" + uri.getEncodedQuery();
        }
        final String suffix = path;

        worker.execute(() -> {
            try {
                RegistryRecord record = registry.lookup(name);
                main.post(() -> {
                    if (record == null || record.targetUrl.isEmpty()) {
                        tab.showHtml(Pages.claim(name), Tab.Source.CLAIM, name);
                    } else {
                        tab.loadRegistry("fdn://" + name + suffix, join(record.targetUrl, suffix));
                    }
                    ui.refresh();
                });
            } catch (RegistryException e) {
                main.post(() -> {
                    tab.showHtml(
                            Pages.error("The registry could not be reached. Check the connection and try again.", name),
                            Tab.Source.ERROR,
                            name);
                    ui.refresh();
                });
            }
        });
    }

    /**
     * An ordinary name goes through the registry first, then the public web. A
     * name that has both a record and a public address is the Conflict case:
     * the reader picks, and nothing is remembered.
     */
    private void resolveOrdinaryName(Tab tab, String host, String suffix) {
        final String name = host;
        final String path = suffix;
        worker.execute(() -> {
            RegistryRecord record = null;
            try {
                record = registry.lookup(name);
            } catch (RegistryException e) {
                Log.i(TAG, "registry unavailable for " + name + ": " + e.getMessage());
            }

            if (record != null && !record.targetUrl.isEmpty()) {
                boolean resolves = HostLookup.resolves(name);
                final boolean conflicted = resolves;
                final RegistryRecord found = record;
                main.post(() -> {
                    if (conflicted) {
                        offerConflict(tab, name, path);
                    } else {
                        tab.loadRegistry("fdn://" + name + path, join(found.targetUrl, path));
                        ui.refresh();
                    }
                });
                return;
            }

            main.post(() -> openPublic(tab, "https://" + name + path));
        });
    }

    private void offerConflict(Tab tab, String host, String suffix) {
        final String registryUrl = "fdn://" + host + suffix;
        final String publicUrl = "https://" + host + suffix;
        if (conflictDialog != null) {
            conflictDialog.dismiss();
        }
        conflictDialog = new AlertDialog.Builder(ui)
                .setTitle(host)
                .setMessage("This name is in the registry and also answers in public DNS. Which copy do you want?")
                .setPositiveButton("Registry", (dialog, which) -> openFdn(tab, registryUrl))
                .setNegativeButton("Public DNS", (dialog, which) -> openPublic(tab, publicUrl))
                .setNeutralButton("Cancel", null)
                .create();
        conflictDialog.show();
    }

    void openPublic(Tab tab, String url) {
        tab.loadPublic(url);
        ui.refresh();
    }

    void openExternal(Uri uri) {
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, uri);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            ui.startActivity(intent);
        } catch (ActivityNotFoundException e) {
            Log.i(TAG, "no application handles " + uri);
        }
    }

    // MARK: - Chrome actions

    void goBack() {
        if (active != null && active.webView.canGoBack()) {
            active.webView.goBack();
            ui.refresh();
        }
    }

    void goForward() {
        if (active != null && active.webView.canGoForward()) {
            active.webView.goForward();
            ui.refresh();
        }
    }

    void reload() {
        if (active != null) {
            active.webView.reload();
        }
    }

    // MARK: - Tab callbacks

    void onTabChanged(Tab tab) {
        if (tab == active) {
            ui.refresh();
        }
    }

    void onProgress(Tab tab, int progress) {
        if (tab == active) {
            ui.showProgress(progress);
        }
    }

    void onRendered(Tab tab, String value) {
        if (tab == active) {
            ui.showProgress(100);
        }
    }

    /**
     * Records a page that really loaded. The rule is about where the page came
     * from, not about the address bar: a registry name and a public address are
     * pages of the web, while the start page, the claim page and the error page
     * are the shell talking.
     */
    void recordVisit(Tab tab) {
        if (library == null) {
            return;
        }
        if (tab.source != Tab.Source.REGISTRY && tab.source != Tab.Source.PUBLIC) {
            return;
        }
        String key = Library.key(tab.address);
        if (!key.startsWith("http://") && !key.startsWith("https://") && !key.startsWith("fdn://")) {
            return;
        }
        library.record(tab.title, tab.address);
    }

    /** A title that arrives after the page has drawn renames its row in place. */
    void renameVisit(Tab tab) {
        if (library == null) {
            return;
        }
        library.rename(tab.address, tab.title);
    }

    void onLoadError(Tab tab, String url, String message) {
        Log.i(TAG, "load failed " + url + ": " + message);
        tab.markError();
        if (tab == active) {
            ui.refresh();
        }
    }

    // MARK: - Helpers

    /** Joins a registry origin with the path the reader asked for. */
    static String join(String target, String path) {
        if (path == null || path.isEmpty()) {
            return target;
        }
        String base = target.endsWith("/") ? target.substring(0, target.length() - 1) : target;
        return path.startsWith("/") ? base + path : base + "/" + path;
    }
}
