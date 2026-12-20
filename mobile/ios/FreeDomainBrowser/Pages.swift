// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation

/// The small HTML pages the browser shows without a network round trip.
enum Pages {
    static func start() -> String {
        document(
            title: "Free Domain Browser",
            body: """
            <header>
              <p class="kicker">Free Domain Name</p>
              <h1>Names the DNS does not own.</h1>
              <p class="lede">Type a address-bar name, or open one of these.</p>
            </header>
            <ul class="names">
              <li><a href="fdn://hello.fdn">hello.fdn</a><span>example target</span></li>
              <li><a href="fdn://ozkanpakdil.fdn">ozkanpakdil.fdn</a><span>a real record</span></li>
            </ul>
            <p class="note">A name that is not registered anywhere opens the claim page.
            Names under ordinary TLDs still go through the registry first when a record exists.</p>
            """
        )
    }

    static func claim(domain: String) -> String {
        let shard = RegistryClient.shardPath(for: domain)
        let template = """
        {
          "domain": "\(domain)",
          "target_url": "http://203.0.113.10",
          "owner_github": "your-github-handle",
          "ttl": 3600
        }
        """
        let github = githubNewFileURL(shard: shard, json: template)

        return document(
            title: domain,
            body: """
            <header>
              <p class="kicker">Available</p>
              <h1>\(escape(domain)) is not registered anywhere.</h1>
              <p class="lede">To claim it, add one JSON file to the registry. The path is
              derived from the name — no index, no settings.</p>
            </header>
            <h2>1. Create this file</h2>
            <pre class="path">\(escape(shard))</pre>
            <h2>2. With this content</h2>
            <pre>\(escape(template))</pre>
            <p class="note"><code>target_url</code> is an origin, not a page: scheme, host and
            optional port. An IP address needs <code>http://</code>, because certificates are
            issued to names.</p>
            <p><a class="button" href="\(escape(github))">Open the GitHub new-file page</a></p>
            <p class="note">After the pull request merges, come back and submit the name again.
            The negative answer is cached for five minutes.</p>
            """
        )
    }

    static func error(_ message: String, host: String? = nil) -> String {
        let heading = host.map { "Could not open \(escape($0))" } ?? "Could not open this name"
        return document(
            title: "Not available",
            body: """
            <header>
              <p class="kicker">Registry</p>
              <h1>\(heading)</h1>
              <p class="lede">\(escape(message))</p>
            </header>
            <p class="note">If the registry is reachable and the record exists, the target server
            itself may be down or refusing plain HTTP.</p>
            """
        )
    }

    // MARK: - Building blocks

    private static func githubNewFileURL(shard: String, json: String) -> String {
        var components = URLComponents(string: "https://github.com/free-domain-name/registry/new/main")!
        components.queryItems = [
            URLQueryItem(name: "filename", value: shard),
            URLQueryItem(name: "value", value: json),
        ]
        return components.url?.absoluteString ?? "https://github.com/free-domain-name/registry"
    }

    private static func document(title: String, body: String) -> String {
        """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
          <title>\(escape(title))</title>
          <style>
            :root {
              color-scheme: light dark;
              --bg: #ffffff; --fg: #111318; --muted: #5b6270;
              --card: #f2f4f7; --line: #dfe3e9; --accent: #0f766e;
            }
            @media (prefers-color-scheme: dark) {
              :root { --bg: #101215; --fg: #f2f4f7; --muted: #9aa3b2;
                      --card: #181b20; --line: #262b33; --accent: #5eead4; }
            }
            * { box-sizing: border-box; }
            body {
              margin: 0; padding: 28px 22px 44px; background: var(--bg); color: var(--fg);
              font: 16px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif;
              max-width: 720px; margin-inline: auto;
            }
            .kicker { margin: 0 0 6px; color: var(--accent); font-weight: 600;
                      letter-spacing: .08em; text-transform: uppercase; font-size: 12px; }
            h1 { font-size: 28px; line-height: 1.2; margin: 0 0 10px; letter-spacing: -.01em; }
            h2 { font-size: 15px; text-transform: uppercase; letter-spacing: .06em;
                 color: var(--muted); margin: 26px 0 8px; }
            .lede { margin: 0; color: var(--muted); }
            .names { list-style: none; padding: 0; margin: 22px 0 0;
                     border: 1px solid var(--line); border-radius: 14px; overflow: hidden; }
            .names li { display: flex; justify-content: space-between; align-items: baseline;
                        padding: 14px 16px; border-bottom: 1px solid var(--line); }
            .names li:last-child { border-bottom: 0; }
            .names a { color: var(--accent); text-decoration: none; font-weight: 600; }
            .names span { color: var(--muted); font-size: 13px; }
            pre { background: var(--card); border: 1px solid var(--line); border-radius: 12px;
                  padding: 14px; overflow-x: auto; font-size: 13px; line-height: 1.5; }
            pre.path { font-weight: 600; color: var(--accent); }
            .note { color: var(--muted); font-size: 14px; margin-top: 18px; }
            .button { display: inline-block; margin-top: 8px; padding: 12px 16px;
                      border-radius: 12px; background: var(--accent); color: #06201c;
                      text-decoration: none; font-weight: 600; }
            code { background: var(--card); padding: 1px 5px; border-radius: 5px; font-size: .92em; }
          </style>
        </head>
        <body>\(body)</body>
        </html>
        """
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
