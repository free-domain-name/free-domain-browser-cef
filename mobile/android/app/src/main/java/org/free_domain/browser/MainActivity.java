// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.InputType;
import android.util.Log;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;
import android.webkit.WebView;

import java.util.List;

import org.free_domain.browser.tools.LibraryChecks;

/** The shell: a tab strip, one address bar, and one WebView per tab. */
public final class MainActivity extends Activity {
    private static final int COLOR_REGISTRY = Color.parseColor("#0F766E");
    private static final int COLOR_PUBLIC = Color.parseColor("#1D4ED8");
    private static final int COLOR_WARNING = Color.parseColor("#B45309");
    private static final int COLOR_START = Color.parseColor("#6B7280");

    private static final String TAG = "FreeDomainBrowser";

    private BrowserModel model;
    private LinearLayout tabStrip;
    private EditText address;
    private ProgressBar progress;
    private FrameLayout content;
    private TextView status;
    private Button star;
    private Library library;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        library = new Library(new PrefsStore(getSharedPreferences("library", MODE_PRIVATE)), this::log);
        applyTheme();
        model = new BrowserModel(this);
        model.attachLibrary(library);
        setContentView(buildUi());
        runExtras();
        model.start(initialStart());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        String target = intent.getDataString();
        if (target == null) {
            target = intent.getStringExtra("start");
        }
        if (target != null && !target.isEmpty()) {
            if (model.activeTab() == null) {
                model.newTab(false);
            }
            model.navigate(target);
        }
    }

    @Override
    public void onBackPressed() {
        Tab tab = model.activeTab();
        if (tab != null && tab.webView.canGoBack()) {
            tab.webView.goBack();
            refresh();
            return;
        }
        if (model.tabCount() > 1) {
            model.closeActive();
            return;
        }
        super.onBackPressed();
    }

    /** A deep link, or the {@code start} extra that adb and the README use. */
    private String initialStart() {
        Intent intent = getIntent();
        if (intent == null) {
            return null;
        }
        if (intent.getData() != null && "fdn".equals(intent.getData().getScheme())) {
            return intent.getDataString();
        }
        return intent.getStringExtra("start");
    }

    // MARK: - Chrome

    private View buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int padding = dp(8);
        root.setPadding(padding, padding, padding, 0);

        LinearLayout toolbar = new LinearLayout(this);
        toolbar.setOrientation(LinearLayout.HORIZONTAL);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.addView(navButton("\u2039", "Back", v -> model.goBack()));
        toolbar.addView(navButton("\u203a", "Forward", v -> model.goForward()));
        toolbar.addView(navButton("\u21bb", "Reload", v -> model.reload()));

        address = new EditText(this);
        address.setSingleLine(true);
        address.setInputType(InputType.TYPE_TEXT_VARIATION_URI);
        address.setImeOptions(EditorInfo.IME_ACTION_GO);
        address.setHint("name or address");
        address.setOnEditorActionListener((view, actionId, event) -> {
            if (actionId == EditorInfo.IME_ACTION_GO
                    || (event != null && event.getKeyCode() == KeyEvent.KEYCODE_ENTER)) {
                model.submit(address.getText().toString());
                hideKeyboard();
                return true;
            }
            return false;
        });
        LinearLayout.LayoutParams addressParams =
                new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        addressParams.setMarginStart(dp(4));
        addressParams.setMarginEnd(dp(4));
        toolbar.addView(address, addressParams);
        toolbar.addView(navButton("Go", "Go", v -> {
            model.submit(address.getText().toString());
            hideKeyboard();
        }));

        star = navButton("\u2606", "Bookmark this page", v -> toggleBookmark());
        toolbar.addView(star);
        toolbar.addView(navButton("\u22ee", "Bookmarks, history and settings", v -> showMenu()));
        root.addView(toolbar);

        HorizontalScrollView scroller = new HorizontalScrollView(this);
        tabStrip = new LinearLayout(this);
        tabStrip.setOrientation(LinearLayout.HORIZONTAL);
        scroller.addView(tabStrip);
        root.addView(scroller);

        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progress.setMax(100);
        progress.setVisibility(View.GONE);
        root.addView(progress, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(3)));

        content = new FrameLayout(this);
        root.addView(content, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));

        status = new TextView(this);
        status.setTextSize(12);
        status.setPadding(0, dp(6), 0, dp(6));
        root.addView(status);

        return root;
    }

    private Button navButton(String text, String description, View.OnClickListener listener) {
        Button button = new Button(this);
        button.setText(text);
        button.setAllCaps(false);
        button.setContentDescription(description);
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setPadding(dp(6), 0, dp(6), 0);
        button.setOnClickListener(listener);
        return button;
    }

    private void hideKeyboard() {
        InputMethodManager manager = (InputMethodManager) getSystemService(Context.INPUT_METHOD_SERVICE);
        if (manager != null) {
            manager.hideSoftInputFromWindow(address.getWindowToken(), 0);
        }
        address.clearFocus();
    }

    // MARK: - Rendering

    void refresh() {
        if (model.activeTab() == null) {
            return;
        }
        model.selectActive();
        renderTabs();

        Tab tab = model.activeTab();
        if (content.getChildCount() == 0 || content.getChildAt(0) != tab.webView) {
            content.removeAllViews();
            content.addView(tab.webView, new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        }
        if (!address.hasFocus()) {
            address.setText(tab.address);
        }
        status.setText(statusLabel(tab));
        status.setTextColor(statusColor(tab.source));
        updateStar(tab);
    }

    void showProgress(int value) {
        progress.setProgress(value);
        progress.setVisibility(value >= 100 ? View.GONE : View.VISIBLE);
    }

    private void renderTabs() {
        tabStrip.removeAllViews();
        for (Tab tab : model.tabs()) {
            LinearLayout item = new LinearLayout(this);
            item.setOrientation(LinearLayout.HORIZONTAL);
            item.setGravity(Gravity.CENTER_VERTICAL);

            Button chip = new Button(this);
            chip.setText(shortTitle(tab));
            chip.setAllCaps(false);
            chip.setTypeface(null, tab == model.activeTab() ? Typeface.BOLD : Typeface.NORMAL);
            chip.setContentDescription("Tab " + tab.title);
            chip.setOnClickListener(v -> model.select(tab));
            item.addView(chip);

            if (model.tabCount() > 1) {
                Button close = new Button(this);
                close.setText("\u00d7");
                close.setAllCaps(false);
                close.setContentDescription("Close " + tab.title);
                close.setOnClickListener(v -> model.close(tab));
                item.addView(close);
            }
            tabStrip.addView(item);
        }

        Button add = new Button(this);
        add.setText("+");
        add.setContentDescription("New tab");
        add.setAllCaps(false);
        add.setOnClickListener(v -> model.newTab(true));
        tabStrip.addView(add);
    }

    private static String shortTitle(Tab tab) {
        String title = tab.title == null || tab.title.isEmpty() ? tab.address : tab.title;
        if (title == null || title.isEmpty()) {
            return "New tab";
        }
        return title.length() <= 18 ? title : title.substring(0, 17) + "\u2026";
    }

    private static String webViewVersion;

    /** The engine this shell actually runs: the WebView the device ships. */
    private String engineVersion() {
        if (webViewVersion == null) {
            PackageInfo info = WebView.getCurrentWebViewPackage();
            webViewVersion = info == null || info.versionName == null ? "unknown" : info.versionName;
        }
        return webViewVersion;
    }

    private String statusLabel(Tab tab) {
        return "Free Domain Browser 0.1 \u00b7 WebView " + engineVersion()
                + " \u00b7 " + tab.source.label;
    }

    private static int statusColor(Tab.Source source) {
        switch (source) {
            case REGISTRY:
                return COLOR_REGISTRY;
            case PUBLIC:
                return COLOR_PUBLIC;
            case CLAIM:
            case ERROR:
                return COLOR_WARNING;
            default:
                return COLOR_START;
        }
    }

    // MARK: - The two lists and the settings

    /** Where the library's answers go: the same log the rest of the shell uses. */
    private void log(String line) {
        Log.i(TAG, line);
    }

    /**
     * The theme is the one setting that has to be decided before the first
     * view is inflated, which is why this runs before {@code setContentView}.
     * The platform's DayNight theme is the manifest's, and keeping it is what
     * "system" means.
     */
    private void applyTheme() {
        String choice = library.theme();
        if ("light".equals(choice)) {
            setTheme(android.R.style.Theme_DeviceDefault_Light_NoActionBar);
            return;
        }
        boolean night = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        if ("dark".equals(choice) || night) {
            setTheme(android.R.style.Theme_DeviceDefault_NoActionBar);
        }
    }

    /**
     * The launch extras the README uses: {@code selftest}, {@code seedLibrary}
     * and {@code show}, all of which exist so a headless device can be told
     * what to do without a finger on the glass.
     */
    private void runExtras() {
        Intent intent = getIntent();
        if (intent == null) {
            return;
        }
        if (intent.getBooleanExtra("selftest", false)) {
            librarySelftest();
        }
        if (intent.getBooleanExtra("seedLibrary", false)) {
            seedLibrary();
        }
        String show = intent.getStringExtra("show");
        if (show == null || show.isEmpty()) {
            return;
        }
        content.post(() -> {
            switch (show) {
                case "bookmarks":
                    showBookmarks();
                    break;
                case "history":
                    showHistory();
                    break;
                case "settings":
                    showSettings();
                    break;
                default:
                    log("[ui] no screen called " + show);
                    break;
            }
        });
    }

    /** The star keeps one page; pressing it again lets the page go. */
    private void toggleBookmark() {
        Tab tab = model.activeTab();
        if (tab == null || Library.key(tab.address).isEmpty()) {
            return;
        }
        library.toggleBookmark(tab.title, tab.address);
        updateStar(tab);
    }

    private void updateStar(Tab tab) {
        if (star == null) {
            return;
        }
        boolean kept = library.isBookmarked(tab.address);
        star.setText(kept ? "\u2605" : "\u2606");
        star.setContentDescription(kept ? "Remove the bookmark for this page" : "Bookmark this page");
        star.setEnabled(!Library.key(tab.address).isEmpty());
    }

    private void showMenu() {
        String[] items = {"Bookmarks", "History", "Settings"};
        new AlertDialog.Builder(this)
                .setItems(items, (dialog, which) -> {
                    if (which == 0) {
                        showBookmarks();
                    } else if (which == 1) {
                        showHistory();
                    } else {
                        showSettings();
                    }
                })
                .show();
    }

    private void showBookmarks() {
        List<Library.Row> rows = library.bookmarks();
        log("[ui] bookmarks " + rows.size() + " row(s): " + summary(rows));
        AlertDialog.Builder builder = new AlertDialog.Builder(this)
                .setTitle("Bookmarks")
                .setNegativeButton("Close", null);
        if (rows.isEmpty()) {
            builder.setMessage(emptyBookmarks());
        } else {
            builder.setView(rowList(rows, true));
        }
        builder.show();
    }

    private void showHistory() {
        List<Library.Row> rows = library.history();
        log("[ui] history " + rows.size() + " row(s): " + summary(rows));
        AlertDialog.Builder builder = new AlertDialog.Builder(this)
                .setTitle("History")
                .setNegativeButton("Close", null);
        if (rows.isEmpty()) {
            builder.setMessage(emptyHistory());
            builder.setPositiveButton("Clear", null);
        } else {
            builder.setView(rowList(rows, false));
            builder.setPositiveButton("Clear", (dialog, which) -> {
                library.clearHistory();
                showHistory();
            });
        }
        builder.show();
    }

    private static String emptyBookmarks() {
        return "No pages kept yet. The star in the bar keeps the page a tab is showing.";
    }

    private static String emptyHistory() {
        return "No pages visited yet. Only pages that really loaded are recorded.";
    }

    private static String summary(List<Library.Row> rows) {
        if (rows.isEmpty()) {
            return "none";
        }
        StringBuilder builder = new StringBuilder();
        for (int i = 0; i < rows.size() && i < 6; i++) {
            if (i > 0) {
                builder.append(" | ");
            }
            builder.append(rows.get(i).address);
        }
        return builder.toString();
    }

    /** The rows of a list screen: tap one to open it, its cross to let it go. */
    private View rowList(List<Library.Row> rows, boolean bookmarks) {
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        for (Library.Row row : rows) {
            LinearLayout line = new LinearLayout(this);
            line.setOrientation(LinearLayout.HORIZONTAL);
            line.setGravity(Gravity.CENTER_VERTICAL);
            line.setPadding(dp(12), dp(6), dp(6), dp(6));

            LinearLayout text = new LinearLayout(this);
            text.setOrientation(LinearLayout.VERTICAL);

            TextView name = new TextView(this);
            name.setText(row.name);
            name.setTextSize(16);
            name.setTypeface(null, Typeface.BOLD);
            text.addView(name);

            TextView where = new TextView(this);
            where.setText(row.address);
            where.setTextSize(12);
            where.setTextColor(COLOR_START);
            text.addView(where);

            text.setOnClickListener(v -> openRow(row));
            line.addView(text, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

            Button drop = navButton("\u00d7", "Remove " + row.address, v -> {
                if (bookmarks) {
                    library.removeBookmark(row.address);
                    showBookmarks();
                } else {
                    library.removeHistory(row.address);
                    showHistory();
                }
            });
            line.addView(drop);
            column.addView(line);
        }
        ScrollView scroller = new ScrollView(this);
        scroller.addView(column);
        return scroller;
    }

    private void openRow(Library.Row row) {
        if (Library.key(row.address).isEmpty()) {
            return;
        }
        model.navigate(row.address);
    }

    private void showSettings() {
        log("[ui] settings 2 rows: home \"" + library.home() + "\" | theme " + library.theme());

        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        int padding = dp(16);
        column.setPadding(padding, dp(8), padding, 0);

        TextView homeLabel = new TextView(this);
        homeLabel.setText("Start page");
        homeLabel.setTypeface(null, Typeface.BOLD);
        column.addView(homeLabel);

        EditText home = new EditText(this);
        home.setSingleLine(true);
        home.setInputType(InputType.TYPE_TEXT_VARIATION_URI);
        home.setText(library.home());
        home.setHint("empty means the start page");
        column.addView(home);

        TextView themeLabel = new TextView(this);
        themeLabel.setText("Theme");
        themeLabel.setTypeface(null, Typeface.BOLD);
        column.addView(themeLabel);

        RadioGroup themes = new RadioGroup(this);
        String[] names = {"system", "light", "dark"};
        String[] labels = {"Follow the system", "Light", "Dark"};
        for (int i = 0; i < names.length; i++) {
            RadioButton button = new RadioButton(this);
            button.setId(i + 1);
            button.setText(labels[i]);
            button.setTag(names[i]);
            themes.addView(button);
            if (names[i].equals(library.theme())) {
                themes.check(i + 1);
            }
        }
        column.addView(themes);

        TextView note = new TextView(this);
        note.setTextSize(12);
        note.setTextColor(COLOR_START);
        note.setText("These are the settings that mean something in this shell. Per-tab cookies, "
                + "density, custom CSS and Do Not Track are not: WebView shares one cookie jar for the "
                + "whole app, so a per-tab switch would be a lie.");
        note.setPadding(0, dp(12), 0, 0);
        column.addView(note);

        ScrollView scroller = new ScrollView(this);
        scroller.addView(column);

        new AlertDialog.Builder(this)
                .setTitle("Settings")
                .setView(scroller)
                .setPositiveButton("Save", (dialog, which) -> {
                    RadioButton chosen = themes.findViewById(themes.getCheckedRadioButtonId());
                    String theme = chosen == null ? "system" : String.valueOf(chosen.getTag());
                    String was = library.theme();
                    library.setHome(home.getText().toString());
                    library.setTheme(theme);
                    log("[ui] settings saved: home \"" + library.home() + "\" | theme " + library.theme());
                    if (!was.equals(library.theme())) {
                        recreate();
                    }
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    // MARK: - The headless runs the README uses

    /**
     * Runs the checks the build machine runs, plus a round trip through the
     * real {@code SharedPreferences} file, and logs the result. This is the
     * device-side half of {@code scripts/check-android-library.sh}.
     */
    private void librarySelftest() {
        new Thread(() -> {
            int failures = LibraryChecks.run(MainActivity.this::log);
            SharedPreferences scratch = getSharedPreferences("selftest", MODE_PRIVATE);
            scratch.edit().clear().commit();
            Library onDisk = new Library(new PrefsStore(scratch), MainActivity.this::log);
            onDisk.toggleBookmark("Example Domain", "https://example.com");
            onDisk.record("Example Domain", "https://example.com");
            Library reread = new Library(new PrefsStore(scratch), null);
            boolean kept = reread.bookmarks().size() == 1 && reread.history().size() == 1
                    && reread.bookmarks().get(0).name.equals("Example Domain");
            if (!kept) {
                failures++;
            }
            scratch.edit().clear().commit();
            log("[selftest] SharedPreferences kept " + reread.bookmarks().size() + " bookmark(s) and "
                    + reread.history().size() + " visit(s): " + (kept ? "passed" : "FAILED"));
            log("[selftest] " + (failures == 0 ? "passed" : failures + " failure(s)"));
        }, "fdn-selftest").start();
    }

    /** Two bookmarks and two visits, so a screenshot has something to show. */
    private void seedLibrary() {
        library.toggleBookmark("Example Domain", "https://example.com");
        library.toggleBookmark("Özkan Pakdil Software Engineer", "fdn://ozkanpakdil.fdn");
        library.record("Özkan Pakdil Software Engineer", "fdn://ozkanpakdil.fdn");
        library.record("Example Domain", "https://example.com");
    }

    /** SharedPreferences, seen through the one method pair the library needs. */
    static final class PrefsStore implements Library.Store {
        private final SharedPreferences prefs;

        PrefsStore(SharedPreferences prefs) {
            this.prefs = prefs;
        }

        @Override
        public String get(String key) {
            return prefs.getString(key, null);
        }

        @Override
        public void put(String key, String value) {
            prefs.edit().putString(key, value).apply();
        }
    }

    private int dp(int value) {
        return Math.round(getResources().getDisplayMetrics().density * value);
    }
}
