// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.InputType;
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
import android.widget.TextView;
import android.webkit.WebView;

/** The shell: a tab strip, one address bar, and one WebView per tab. */
public final class MainActivity extends Activity {
    private static final int COLOR_REGISTRY = Color.parseColor("#0F766E");
    private static final int COLOR_PUBLIC = Color.parseColor("#1D4ED8");
    private static final int COLOR_WARNING = Color.parseColor("#B45309");
    private static final int COLOR_START = Color.parseColor("#6B7280");

    private BrowserModel model;
    private LinearLayout tabStrip;
    private EditText address;
    private ProgressBar progress;
    private FrameLayout content;
    private TextView status;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        model = new BrowserModel(this);
        setContentView(buildUi());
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

    private int dp(int value) {
        return Math.round(getResources().getDisplayMetrics().density * value);
    }
}
