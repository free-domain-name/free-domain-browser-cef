// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

package org.free_domain.browser;

import java.io.UnsupportedEncodingException;
import java.net.URLEncoder;

/** The small HTML pages the browser shows without a network round trip. */
final class Pages {
    private Pages() {
    }

    static String start() {
        return document(
                "Free Domain Browser",
                "<header>"
                        + "<p class=\"kicker\">Free Domain Name</p>"
                        + "<h1>Names the DNS does not own.</h1>"
                        + "<p class=\"lede\">Type a address-bar name, or open one of these.</p>"
                        + "</header>"
                        + "<ul class=\"names\">"
                        + "<li><a href=\"fdn://hello.fdn\">hello.fdn</a><span>example target</span></li>"
                        + "<li><a href=\"fdn://ozkanpakdil.fdn\">ozkanpakdil.fdn</a><span>a real record</span></li>"
                        + "</ul>"
                        + "<p class=\"note\">A name that is not registered anywhere opens the claim page. "
                        + "Names under ordinary TLDs still go through the registry first when a record exists.</p>");
    }

    static String claim(String domain) {
        String shard = RegistryClient.shardPath(domain);
        String template = "{\n"
                + "  \"domain\": \"" + domain + "\",\n"
                + "  \"target_url\": \"http://203.0.113.10\",\n"
                + "  \"owner_github\": \"your-github-handle\",\n"
                + "  \"ttl\": 3600\n"
                + "}";
        String github = githubNewFileUrl(shard, template);

        return document(
                domain,
                "<header>"
                        + "<p class=\"kicker\">Available</p>"
                        + "<h1>" + escape(domain) + " is not registered anywhere.</h1>"
                        + "<p class=\"lede\">To claim it, add one JSON file to the registry. The path is "
                        + "derived from the name - no index, no settings.</p>"
                        + "</header>"
                        + "<h2>1. Create this file</h2>"
                        + "<pre class=\"path\">" + escape(shard) + "</pre>"
                        + "<h2>2. With this content</h2>"
                        + "<pre>" + escape(template) + "</pre>"
                        + "<p class=\"note\"><code>target_url</code> is an origin, not a page: scheme, host and "
                        + "optional port. An IP address needs <code>http://</code>, because certificates are "
                        + "issued to names.</p>"
                        + "<p><a class=\"button\" href=\"" + escape(github) + "\">Open the GitHub new-file page</a></p>"
                        + "<p class=\"note\">After the pull request merges, come back and submit the name again. "
                        + "The negative answer is cached for five minutes.</p>");
    }

    static String error(String message, String host) {
        String heading = host == null || host.isEmpty()
                ? "Could not open this name"
                : "Could not open " + escape(host);
        return document(
                "Not available",
                "<header>"
                        + "<p class=\"kicker\">Registry</p>"
                        + "<h1>" + heading + "</h1>"
                        + "<p class=\"lede\">" + escape(message) + "</p>"
                        + "</header>"
                        + "<p class=\"note\">If the registry is reachable and the record exists, the target server "
                        + "itself may be down or refusing plain HTTP.</p>");
    }

    private static String githubNewFileUrl(String shard, String json) {
        return "https://github.com/free-domain-name/registry/new/main"
                + "?filename=" + encode(shard)
                + "&value=" + encode(json);
    }

    private static String encode(String value) {
        try {
            return URLEncoder.encode(value, "UTF-8");
        } catch (UnsupportedEncodingException e) {
            return value;
        }
    }

    private static String document(String title, String body) {
        String css = ":root {\n"
                + "  color-scheme: light dark;\n"
                + "  --bg: #ffffff; --fg: #111318; --muted: #5b6270;\n"
                + "  --card: #f2f4f7; --line: #dfe3e9; --accent: #0f766e;\n"
                + "}\n"
                + "@media (prefers-color-scheme: dark) {\n"
                + "  :root { --bg: #101215; --fg: #f2f4f7; --muted: #9aa3b2;\n"
                + "          --card: #181b20; --line: #262b33; --accent: #5eead4; }\n"
                + "}\n"
                + "* { box-sizing: border-box; }\n"
                + "body {\n"
                + "  margin: 0; padding: 28px 22px 44px; background: var(--bg); color: var(--fg);\n"
                + "  font: 16px/1.55 system-ui, -apple-system, \"Segoe UI\", Roboto, sans-serif;\n"
                + "  max-width: 720px; margin-inline: auto;\n"
                + "}\n"
                + ".kicker { margin: 0 0 6px; color: var(--accent); font-weight: 600;\n"
                + "          letter-spacing: .08em; text-transform: uppercase; font-size: 12px; }\n"
                + "h1 { font-size: 28px; line-height: 1.2; margin: 0 0 10px; letter-spacing: -.01em; }\n"
                + "h2 { font-size: 15px; text-transform: uppercase; letter-spacing: .06em;\n"
                + "     color: var(--muted); margin: 26px 0 8px; }\n"
                + ".lede { margin: 0; color: var(--muted); }\n"
                + ".names { list-style: none; padding: 0; margin: 22px 0 0;\n"
                + "         border: 1px solid var(--line); border-radius: 14px; overflow: hidden; }\n"
                + ".names li { display: flex; justify-content: space-between; align-items: baseline;\n"
                + "            padding: 14px 16px; border-bottom: 1px solid var(--line); }\n"
                + ".names li:last-child { border-bottom: 0; }\n"
                + ".names a { color: var(--accent); text-decoration: none; font-weight: 600; }\n"
                + ".names span { color: var(--muted); font-size: 13px; }\n"
                + "pre { background: var(--card); border: 1px solid var(--line); border-radius: 12px;\n"
                + "      padding: 14px; overflow-x: auto; font-size: 13px; line-height: 1.5; }\n"
                + "pre.path { font-weight: 600; color: var(--accent); }\n"
                + ".note { color: var(--muted); font-size: 14px; margin-top: 18px; }\n"
                + ".button { display: inline-block; margin-top: 8px; padding: 12px 16px;\n"
                + "          border-radius: 12px; background: var(--accent); color: #06201c;\n"
                + "          text-decoration: none; font-weight: 600; }\n"
                + "code { background: var(--card); padding: 1px 5px; border-radius: 5px; font-size: .92em; }";

        return "<!doctype html>\n"
                + "<html lang=\"en\">\n"
                + "<head>\n"
                + "  <meta charset=\"utf-8\">\n"
                + "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1, viewport-fit=cover\">\n"
                + "  <title>" + escape(title) + "</title>\n"
                + "  <style>\n" + css + "\n  </style>\n"
                + "</head>\n"
                + "<body>" + body + "</body>\n"
                + "</html>\n";
    }

    private static String escape(String text) {
        return text
                .replace("&", "&amp;")
                .replace("<", "&lt;")
                .replace(">", "&gt;")
                .replace("\"", "&quot;");
    }
}
