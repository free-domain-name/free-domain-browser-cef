// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors
//
// The harness: it starts a real browser build, attaches to it and exposes a
// handful of actions to the journey runner.
//
// Nothing here is mocked. The CEF adapter starts the actual application
// binary, which contains the actual Chromium and the actual Rust code, and
// then drives that running window through the DevTools protocol.

import { spawn } from "node:child_process";
import { createServer as createSocketServer } from "node:net";
import { createServer as createHttpServer } from "node:http";
import { appendFileSync, existsSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { CdpClient, fetchJsonWhenReady, waitFor } from "./cdp.mjs";

/** Asks the system for a port nobody is using. */
export function freePort() {
  return new Promise((resolve, reject) => {
    const server = createSocketServer();
    server.on("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

/** The path of the browser build this machine can start. */
export function cefBinary() {
  if (process.env.FDB_CEF_BINARY) return process.env.FDB_CEF_BINARY;
  const root = "target";
  // On macOS the app must run from its bundle: the raw binary cannot find the
  // Chromium Embedded Framework and the ICU data.
  if (process.platform === "darwin") {
    return `${root}/bundle/free-domain-browser-cef.app/Contents/MacOS/free-domain-browser-cef`;
  }
  return `${root}/debug/free-domain-browser-cef`;
}

/** Starts the CEF build and attaches to its browser window. */
export async function launchCef(options = {}) {
  // The path is made absolute, because the browser is started in the folder
  // it lives in.
  const binary = path.resolve(options.binary ?? cefBinary());
  // The DevTools endpoint listens on IPv6 on some systems, so it is reached
  // by name and not by address.
  const port = options.port ?? (await freePort());
  const host = "localhost";

  if (!existsSync(binary)) {
    throw new Error(
      `the CEF build is missing at ${binary}\n` +
        "Build it first:\n" +
        "  scripts/build.sh\n" +
        "or point FDB_CEF_BINARY at an existing build.",
    );
  }

  const args = [`--remote-debugging-port=${port}`, "--no-sandbox"];
  // A build server has no screen. The pages still exist and can be read, so
  // the journeys run against a hidden window there.
  if (process.env.FDB_VERIFY_HIDDEN === "1") {
    args.push("--initial-show-state=hidden");
  }
  // A journey may want the app to start on a specific page. Without this
  // the app starts the way a user starts it, which is what the first-launch
  // journey checks.
  if (options.url) args.push(`--url=${options.url}`);

  // Its own profile, so the run never touches the profile of the browser
  // the developer is using and can start next to it.
  const profile = mkdtempSync(path.join(tmpdir(), "fdb-verify-"));
  // A run may want the browser to start with a given theme or home page, so
  // the settings are written before it starts.
  if (options.settings) {
    writeFileSync(
      path.join(profile, "settings.json"),
      JSON.stringify(options.settings, null, 2),
    );
  }
  const child = spawn(binary, args, {
    stdio: ["ignore", "pipe", "pipe"],
    // The app is started the way a user starts it: from the folder it
    // lives in. On Windows that is where the CEF runtime is found.
    cwd: path.dirname(path.resolve(binary)),
    env: {
      ...process.env,
      FDB_SETTINGS_PATH: path.join(profile, "settings.json"),
      FDB_CACHE_DIR: path.join(profile, "cache"),
      // A journey may point the app at another registry, to reach the paths
      // that cannot be reached otherwise.
      ...(options.env ?? {}),
    },
  });
  const log = [];
  child.stdout.on("data", (chunk) => log.push(String(chunk)));
  child.stderr.on("data", (chunk) => log.push(String(chunk)));

  let exited = false;
  const stopped = new Promise((resolve) => {
    child.on("exit", (code) => {
      exited = true;
      log.push(`\n[the browser exited with code ${code}]`);
      resolve();
    });
  });

  const version = await fetchJsonWhenReady(`http://${host}:${port}/json/version`, {
    timeout: 30000,
    what: "the DevTools endpoint",
  }).catch((error) => {
    child.kill("SIGKILL");
    throw new Error(
      `${error.message}\nThe browser said:\n${log.join("").slice(-2000) || "(nothing)"}`,
    );
  });

  const client = await attachToChrome(port);
  // The chrome is a page of its own, and every journey clicks its buttons and
  // reads its state. A busy build server can hand the first click to a page
  // that has not built them yet, so the run waits here rather than failing the
  // first step of a journey with "there is no element".
  await waitForExpression(
    client,
    "!!(document.getElementById('url') && document.querySelector('.toolbar'))",
    30000,
  );
  return {
    name: "cef",
    version: version.Browser ?? version["User-Agent"] ?? "unknown",
    port,
    client,
    log,
    async close() {
      client.close();
      if (!exited) child.kill("SIGTERM");
      // Wait for the process to be gone before the profile is removed: on
      // Windows the browser still holds cef.log open for a moment after the
      // signal, and the run must not fail over a temporary folder.
      await Promise.race([
        stopped,
        new Promise((resolve) => setTimeout(resolve, 5000)),
      ]);
      if (!exited) child.kill("SIGKILL");
      try {
        rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
      } catch {
        // A profile left in the temporary folder is not a failed journey; the
        // system clears it up.
      }
    },
  };
}

/**
 * Lists the open pages of the browser.
 *
 * Every view of the application is a real page, so the list shows what the
 * user can see: the chrome, the start page, the settings and the chat.
 */
export async function listTargets(port) {
  const response = await fetch(`http://localhost:${port}/json`);
  if (!response.ok) return "[]";
  const targets = await response.json();
  return JSON.stringify(
    targets.map((target) => ({
      type: target.type,
      title: target.title,
      url: target.url,
    })),
  );
}

/**
 * Attaches to one of the open pages, found by its title.
 *
 * The settings, the menu and the conflict page are separate pages of the
 * same window, so a journey that needs them has to talk to them directly.
 */
export async function attachToPage(port, title) {
  const targets = await waitFor(
    async () => {
      const response = await fetch(`http://localhost:${port}/json`);
      if (!response.ok) return null;
      const list = await response.json();
      return list.length ? list : null;
    },
    { timeout: 20000, what: "the browser windows" },
  );
  const target = targets.find((entry) => entry.title === title);
  if (!target) {
    const open = targets.map((entry) => entry.title).filter(Boolean);
    throw new Error(`there is no page called "${title}" (open: ${open.join(", ") || "none"})`);
  }
  const client = await CdpClient.connect(target.webSocketDebuggerUrl);
  await client.send("Runtime.enable");
  return client;
}

/** Attaches to the chrome window of a running browser. */
export async function attachToChrome(port) {
  const targets = await waitFor(
    async () => {
      const response = await fetch(`http://localhost:${port}/json`);
      if (!response.ok) return null;
      const list = await response.json();
      return list.length ? list : null;
    },
    { timeout: 20000, what: "the browser windows" },
  );

  const target =
    targets.find((entry) => entry.type === "page" && entry.url.startsWith("data:text/html")) ??
    targets.find((entry) => entry.type === "page");
  if (!target) throw new Error("the browser did not open a window");

  const client = await CdpClient.connect(target.webSocketDebuggerUrl);
  await client.send("Runtime.enable");
  await client.send("Page.enable");
  return client;
}

/** Evaluates an expression in the attached window and returns its value. */
export async function evaluate(client, expression) {
  const result = await client.send("Runtime.evaluate", {
    expression: `(() => { ${expression} })()`,
    returnByValue: true,
    awaitPromise: true,
  });
  if (result.exceptionDetails) {
    const detail =
      result.exceptionDetails.exception?.description ??
      result.exceptionDetails.text ??
      "the evaluation failed";
    throw new Error(detail);
  }
  return result.result.value;
}

/** Clicks an element in the attached window. */
export async function click(client, selector) {
  const clicked = await evaluate(
    client,
    `const element = document.querySelector(${JSON.stringify(selector)});
     if (!element) return false;
     element.click();
     return true;`,
  );
  if (!clicked) throw new Error(`there is no element for ${selector}`);
}

/** Waits until an expression returns something truthy. */
export async function waitForExpression(client, expression, timeout = 10000) {
  const deadline = Date.now() + timeout;
  let last = null;
  while (Date.now() < deadline) {
    try {
      last = await evaluate(client, `return ${expression};`);
      if (last) return last;
    } catch (error) {
      last = error.message;
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(`"${expression}" was still false after ${timeout} ms (last: ${last})`);
}

/**
 * Starts a small site the journeys can use.
 *
 * The browser needs real pages to load: a page with a title, a favicon, a
 * link that opens a popup and a file that downloads. Everything the journeys
 * need lives here, so no journey depends on the public web.
 */
export async function startSite() {
  const port = await freePort();
  // A small teal square: a real PNG, so the browser really decodes it.
  const favicon = Buffer.from(
    "iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mPQvbKfJMQwqmFUw/DVAACZM8AQ9/spKwAAAABJRU5ErkJggg==",
    "base64",
  );
  const pages = {
    "/": `<!doctype html><html><head><meta charset="utf-8"><title>Test page</title>
<link rel="icon" href="/favicon.ico"></head><body>
<h1>Test page</h1>
<p id="hello">The site of the verification journeys.</p>
<input id="field" type="text" aria-label="a field">
<a id="popup" href="/popup" target="_blank" rel="noopener">Open a popup</a>
<a id="download" href="/download.txt" download>Download a file</a>
</body></html>`,
    "/popup": `<!doctype html><html><head><meta charset="utf-8"><title>Popup page</title>
</head><body><h1 id="popup-here">The popup</h1></body></html>`,
  };
  const server = createHttpServer((request, response) => {
    const url = new URL(request.url ?? "/", "http://127.0.0.1");
    try {
      appendFileSync("/tmp/fdb-site-requests.log", `${request.method} ${url.pathname}\n`);
    } catch {
      /* The log is a help for the debug, not a must. */
    }
    if (url.pathname === "/favicon.ico") {
      response.writeHead(200, { "Content-Type": "image/png", "Content-Length": favicon.length });
      response.end(favicon);
      return;
    }
    if (url.pathname === "/download.txt") {
      const body = "a downloaded file\n";
      response.writeHead(200, {
        "Content-Type": "text/plain",
        "Content-Disposition": 'attachment; filename="fdb-download.txt"',
        "Content-Length": Buffer.byteLength(body),
      });
      response.end(body);
      return;
    }
    const page = pages[url.pathname];
    if (!page) {
      response.writeHead(404, { "Content-Type": "text/plain" });
      response.end("not found");
      return;
    }
    response.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    response.end(page);
  });
  await new Promise((resolve) => server.listen(port, "127.0.0.1", resolve));
  return {
    origin: `http://127.0.0.1:${port}`,
    async close() {
      await new Promise((resolve) => server.close(resolve));
    },
  };
}

/** Takes a screenshot of the window and returns the PNG bytes. */
export async function screenshot(client) {
  const shot = await client.send("Page.captureScreenshot", { format: "png" });
  return Buffer.from(shot.data, "base64");
}
