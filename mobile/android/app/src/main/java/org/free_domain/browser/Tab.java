// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import android.annotation.SuppressLint;
import android.graphics.Bitmap;
import android.net.Uri;
import android.util.Log;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import java.util.Locale;

/** One tab: a WebView plus where the page in it came from. */
final class Tab {
    private static final String TAG = "FreeDomainBrowser";

    /** Where the page came from. Shown as the status line under the page. */
    enum Source {
        START("Start page"),
        REGISTRY("Registry"),
        PUBLIC("Public DNS"),
        CLAIM("Unregistered"),
        ERROR("Error");

        final String label;

        Source(String label) {
            this.label = label;
        }
    }

    final int id;
    final WebView webView;

    String address = "";
    String title = "New tab";
    Source source = Source.START;

    private final BrowserModel model;
    private boolean addressIsDisplayed;

    @SuppressLint("SetJavaScriptEnabled")
    Tab(BrowserModel model, int id) {
        this.model = model;
        this.id = id;
        webView = new WebView(model.activity());

        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setUserAgentString(settings.getUserAgentString() + " FreeDomainBrowser/0.1 Android");

        webView.setWebViewClient(new TabClient());
        webView.setWebChromeClient(new TabChrome());
    }

    /** Loads a page from the public web, or from a registry target. */
    void loadPublic(String url) {
        source = Source.PUBLIC;
        addressIsDisplayed = false;
        address = url;
        webView.loadUrl(url);
    }

    /**
     * Opens a registry target. The address bar keeps the name the reader asked
     * for, while the page itself is served from its own origin: that is what
     * gives the page working subresources and cookies, which an opaque
     * custom-scheme origin would not.
     */
    void loadRegistry(String displayedAddress, String targetUrl) {
        source = Source.REGISTRY;
        addressIsDisplayed = true;
        address = displayedAddress;
        webView.loadUrl(targetUrl);
    }

    void showHtml(String html, Source source, String displayedAddress) {
        this.source = source;
        addressIsDisplayed = true;
        address = displayedAddress;
        webView.loadDataWithBaseURL(null, html, "text/html", "utf-8", null);
    }

    void markError() {
        source = Source.ERROR;
    }

    private boolean handle(Uri uri) {
        String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
        switch (scheme) {
            case "http":
            case "https":
                // The reader followed a link inside the page: from here on the
                // address bar tells the truth about where they are.
                source = Source.PUBLIC;
                addressIsDisplayed = false;
                return false;
            case "fdn":
                model.openFdn(this, uri.toString());
                return true;
            case "about":
            case "data":
            case "javascript":
                return false;
            default:
                model.openExternal(uri);
                return true;
        }
    }

    private final class TabClient extends WebViewClient {
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            return handle(request.getUrl());
        }

        @Override
        public void onPageStarted(WebView view, String url, Bitmap favicon) {
            if (!addressIsDisplayed) {
                address = url;
            }
            model.onTabChanged(Tab.this);
        }

        @Override
        public void onPageFinished(WebView view, String url) {
            model.onTabChanged(Tab.this);
            model.recordVisit(Tab.this);
            view.evaluateJavascript(
                    "(document.title || '') + ' || ' + (((document.body || {}).innerText || '').slice(0, 160))",
                    value -> {
                        Log.i(TAG, "rendered " + value);
                        model.onRendered(Tab.this, value);
                    });
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (request.isForMainFrame()) {
                model.onLoadError(Tab.this, request.getUrl().toString(), String.valueOf(error.getDescription()));
            }
        }
    }

    private final class TabChrome extends WebChromeClient {
        @Override
        public void onProgressChanged(WebView view, int newProgress) {
            model.onProgress(Tab.this, newProgress);
        }

        @Override
        public void onReceivedTitle(WebView view, String received) {
            if (received != null && !received.isEmpty()) {
                title = received;
                model.onTabChanged(Tab.this);
                model.renameVisit(Tab.this);
            }
        }
    }
}
