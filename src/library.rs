// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

//! Bookmarks and the history list, kept in one JSON file beside the settings.
//!
//! Two lists, one store: a `library.json` next to `settings.json` holds both,
//! so a profile is still a directory. An address is stored in its canonical
//! form (lowercase scheme and host, no fragment) and used as the identity of
//! the entry -- the same page typed as `FDN://Hello.fdn` and opened again as
//! `fdn://hello.fdn` is one bookmark and one history row, not two.
//!
//! There is no in-memory copy: a list is rendered on demand, and every write
//! goes straight to the file, so the file is always the truth.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

/// How many visits the history keeps. The oldest fall off the end.
pub const HISTORY_LIMIT: usize = 500;

/// The longest title kept for an entry. A site may send a title of any
/// length; the list is a list, not a page.
const NAME_LIMIT: usize = 160;

/// One saved page: a bookmark or a visit.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Entry {
    /// The canonical address the entry is about.
    pub address: String,
    /// The title the page had, or the address when it had none.
    pub name: String,
    /// Seconds since the Unix epoch: when it was kept or visited.
    pub at: u64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct Library {
    /// Newest first.
    pub bookmarks: Vec<Entry>,
    /// Newest first, capped at [`HISTORY_LIMIT`].
    pub history: Vec<Entry>,
}

fn now() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|since| since.as_secs())
        .unwrap_or_default()
}

/// Cut a string to `limit` characters at a character boundary.
fn clamp(mut value: String, limit: usize) -> String {
    if value.len() > limit {
        let mut end = limit;
        while !value.is_char_boundary(end) {
            end -= 1;
        }
        value.truncate(end);
    }
    value
}

impl Entry {
    fn new(address: String, name: &str, at: u64) -> Self {
        let name = name.trim();
        let name = if name.is_empty() {
            address.clone()
        } else {
            name.to_string()
        };
        Self {
            address,
            name: clamp(name, NAME_LIMIT),
            at,
        }
    }
}

impl Library {
    /// The identity of an address: lowercase scheme and host, no fragment, no
    /// trailing slash on a bare host. Anything that is not a page -- the
    /// internal `file://` pages, `data:` URLs, the start page -- has no
    /// identity and is never stored.
    pub fn key(address: &str) -> Option<String> {
        let url = url::Url::parse(address.trim()).ok()?;
        if !matches!(url.scheme(), "http" | "https" | "fdn") {
            return None;
        }
        // A special scheme is lowercased by the parser; a free-domain name
        // is not, so the host is folded here for both.
        let host = url.host_str()?.to_ascii_lowercase();
        let mut key = format!("{}://{host}", url.scheme());
        if let Some(port) = url.port() {
            key.push(':');
            key.push_str(&port.to_string());
        }
        // A path of "/" is the root of the host and adds nothing to the
        // identity; every other path is part of it.
        let path = url.path();
        if !path.is_empty() && path != "/" {
            key.push_str(path);
        }
        if let Some(query) = url.query() {
            key.push('?');
            key.push_str(query);
        }
        Some(key)
    }

    /// Drop what a hand-edited file may contain: entries that are not pages,
    /// duplicates that would show twice, and a history longer than the cap.
    fn sanitize(&mut self) {
        fn clean(list: &mut Vec<Entry>) {
            let mut seen = std::collections::HashSet::new();
            list.retain(|entry| match Library::key(&entry.address) {
                Some(key) => seen.insert(key),
                None => false,
            });
            for entry in list.iter_mut() {
                entry.address = Library::key(&entry.address).unwrap_or_default();
                entry.name = clamp(entry.name.trim().to_string(), NAME_LIMIT);
                if entry.name.is_empty() {
                    entry.name = entry.address.clone();
                }
            }
        }
        clean(&mut self.bookmarks);
        clean(&mut self.history);
        // The file may have been written by hand or by an older run: the
        // order of the lists is the order of the timestamps, newest first,
        // not the order of the lines in the file. A stable sort keeps the
        // file order for entries stamped in the same second.
        self.bookmarks
            .sort_by_key(|entry| std::cmp::Reverse(entry.at));
        self.history
            .sort_by_key(|entry| std::cmp::Reverse(entry.at));
        self.history.truncate(HISTORY_LIMIT);
    }

    pub fn is_bookmarked(&self, address: &str) -> bool {
        let Some(key) = Self::key(address) else {
            return false;
        };
        self.bookmarks.iter().any(|entry| entry.address == key)
    }

    /// Keep the page, or drop it when it is already kept. Returns true when
    /// the page is bookmarked afterwards.
    pub fn toggle(&mut self, address: &str, name: &str) -> bool {
        let Some(key) = Self::key(address) else {
            return false;
        };
        if let Some(index) = self.bookmarks.iter().position(|entry| entry.address == key) {
            self.bookmarks.remove(index);
            return false;
        }
        self.bookmarks.insert(0, Entry::new(key, name, now()));
        true
    }

    pub fn remove_bookmark(&mut self, address: &str) -> bool {
        let Some(key) = Self::key(address) else {
            return false;
        };
        let before = self.bookmarks.len();
        self.bookmarks.retain(|entry| entry.address != key);
        self.bookmarks.len() != before
    }

    /// A page was visited: it moves to the front of the history, with the
    /// title it had at that moment. Returns true when the page was kept.
    pub fn record(&mut self, address: &str, name: &str) -> bool {
        let Some(key) = Self::key(address) else {
            return false;
        };
        self.history.retain(|entry| entry.address != key);
        self.history.insert(0, Entry::new(key, name, now()));
        self.history.truncate(HISTORY_LIMIT);
        true
    }

    /// The title of the page arrived after the navigation, or changed on a
    /// page that was already counted: rename the newest visit of the address.
    pub fn rename(&mut self, address: &str, name: &str) -> bool {
        let Some(key) = Self::key(address) else {
            return false;
        };
        let Some(entry) = self.history.iter_mut().find(|entry| entry.address == key) else {
            return false;
        };
        let name = name.trim();
        if name.is_empty() {
            return false;
        }
        let renamed = clamp(name.to_string(), NAME_LIMIT);
        if entry.name == renamed {
            return false;
        }
        entry.name = renamed;
        true
    }

    pub fn remove_visit(&mut self, address: &str) -> bool {
        let Some(key) = Self::key(address) else {
            return false;
        };
        let before = self.history.len();
        self.history.retain(|entry| entry.address != key);
        self.history.len() != before
    }

    pub fn clear_history(&mut self) {
        self.history.clear();
    }
}

/// The identity of an address, for the callers that do not hold a library;
/// see [`Library::key`].
pub fn key(address: &str) -> Option<String> {
    Library::key(address)
}

/// The folder the bookmarks and the history live in, per platform. It is the
/// settings folder: a profile is a directory, and the two files belong to
/// each other.
pub fn config_dir() -> PathBuf {
    crate::settings::config_dir()
}

pub fn default_path() -> PathBuf {
    path_beside(
        std::env::var_os("FDB_LIBRARY_PATH").as_deref(),
        std::env::var_os("FDB_SETTINGS_PATH").as_deref(),
    )
}

/// The path of the lists: the one a run was given, else beside the settings
/// file of the run -- the settings path names the profile it belongs to, so a
/// verification run never touches the bookmarks of the person running it --
/// else in the config folder of the platform. Written without reading the
/// environment so the choice can be checked on its own.
fn path_beside(library: Option<&std::ffi::OsStr>, settings: Option<&std::ffi::OsStr>) -> PathBuf {
    if let Some(path) = library {
        return PathBuf::from(path);
    }
    if let Some(settings) = settings {
        let mut path = PathBuf::from(settings);
        path.set_file_name("library.json");
        return path;
    }
    config_dir().join("library.json")
}

fn fallback_path() -> PathBuf {
    std::env::temp_dir().join("free-domain-browser-cef-library.json")
}

pub fn load_from(path: &Path) -> Library {
    let mut library: Library = std::fs::read_to_string(path)
        .ok()
        .and_then(|json| serde_json::from_str(&json).ok())
        .unwrap_or_default();
    library.sanitize();
    library
}

pub fn save_to(path: &Path, library: &Library) -> std::io::Result<()> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let json = serde_json::to_string_pretty(library)?;
    std::fs::write(path, json)
}

pub fn load() -> Library {
    load_from(&default_path())
}

pub fn save(library: &Library) -> std::io::Result<()> {
    // The app may be sandboxed without Application Support access; keep a
    // temp fallback so the lists still persist for the run.
    let primary = default_path();
    match save_to(&primary, library) {
        Ok(()) => Ok(()),
        Err(error) => save_to(&fallback_path(), library).map_err(|_| error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn library() -> Library {
        Library::default()
    }

    #[test]
    fn an_address_is_its_key() {
        assert_eq!(
            Library::key("FDN://OzkanPakdil.fdn").as_deref(),
            Some("fdn://ozkanpakdil.fdn")
        );
        assert_eq!(
            Library::key("HTTPS://Example.COM/").as_deref(),
            Some("https://example.com")
        );
        assert_eq!(
            Library::key("https://example.com/Path?Q=1#frag").as_deref(),
            Some("https://example.com/Path?Q=1")
        );
        assert_eq!(
            Library::key("http://localhost:8080/x").as_deref(),
            Some("http://localhost:8080/x")
        );
        // The internal pages are not pages of the web.
        assert_eq!(
            Library::key("file:///tmp/free-domain-browser-cef-ui/a.html"),
            None
        );
        assert_eq!(Library::key("data:text/html,hi"), None);
        assert_eq!(Library::key("about:blank"), None);
        assert_eq!(Library::key("   "), None);
    }

    #[test]
    fn a_bookmark_is_kept_and_dropped_by_the_same_call() {
        let mut library = library();
        assert!(!library.is_bookmarked("fdn://hello.fdn"));
        assert!(library.toggle("fdn://hello.fdn", "Example Domain"));
        assert!(library.is_bookmarked("FDN://HELLO.fdn"));
        assert_eq!(library.bookmarks.len(), 1);
        assert_eq!(library.bookmarks[0].name, "Example Domain");
        // Toggling again drops it, whatever the spelling.
        assert!(!library.toggle("fdn://Hello.fdn", "Example Domain"));
        assert!(!library.is_bookmarked("fdn://hello.fdn"));
        assert!(library.bookmarks.is_empty());
    }

    #[test]
    fn a_page_that_is_not_a_page_is_never_kept() {
        let mut library = library();
        assert!(!library.toggle("about:blank", "Start"));
        assert!(!library.record("file:///tmp/x.html", "Local"));
        assert!(library.bookmarks.is_empty());
        assert!(library.history.is_empty());
    }

    #[test]
    fn the_newest_bookmark_is_first_and_the_name_falls_back_to_the_address() {
        let mut library = library();
        library.toggle("https://one.example/", "");
        library.toggle("https://two.example/", "Two");
        assert_eq!(
            library
                .bookmarks
                .iter()
                .map(|entry| entry.address.as_str())
                .collect::<Vec<_>>(),
            vec!["https://two.example", "https://one.example"]
        );
        // A page without a title is its own name.
        assert_eq!(library.bookmarks[1].name, "https://one.example");
        assert!(library.remove_bookmark("https://one.example/"));
        assert!(!library.remove_bookmark("https://one.example/"));
        assert_eq!(library.bookmarks.len(), 1);
    }

    #[test]
    fn the_history_moves_a_page_to_the_front_instead_of_copying_it() {
        let mut library = library();
        library.record("https://one.example/", "One");
        library.record("https://two.example/", "Two");
        library.record("https://one.example/", "One again");
        assert_eq!(
            library
                .history
                .iter()
                .map(|entry| entry.name.as_str())
                .collect::<Vec<_>>(),
            vec!["One again", "Two"]
        );
        assert_eq!(library.history.len(), 2);
    }

    #[test]
    fn a_title_that_arrives_late_renames_the_visit() {
        let mut library = library();
        library.record("https://one.example/", "");
        assert_eq!(library.history[0].name, "https://one.example");
        assert!(library.rename("https://one.example/", "One"));
        assert_eq!(library.history[0].name, "One");
        // The same title again is not a change.
        assert!(!library.rename("https://one.example/", "One"));
        // A visit that is not in the list cannot be renamed.
        assert!(!library.rename("https://never.example/", "Never"));
    }

    #[test]
    fn the_history_keeps_the_last_hundred_entries_of_the_cap() {
        let mut library = library();
        for index in 0..HISTORY_LIMIT + 100 {
            library.record(&format!("https://page{index}.example/"), "");
        }
        assert_eq!(library.history.len(), HISTORY_LIMIT);
        assert_eq!(
            library.history[0].address,
            format!("https://page{}.example", HISTORY_LIMIT + 99)
        );
        assert_eq!(
            library.history[HISTORY_LIMIT - 1].address,
            "https://page100.example"
        );
    }

    #[test]
    fn one_visit_can_be_dropped_and_the_rest_can_be_cleared() {
        let mut library = library();
        library.record("https://one.example/", "One");
        library.record("https://two.example/", "Two");
        assert!(library.remove_visit("HTTPS://TWO.example"));
        assert_eq!(library.history.len(), 1);
        assert!(!library.remove_visit("https://two.example/"));
        library.clear_history();
        assert!(library.history.is_empty());
    }

    #[test]
    fn a_long_name_is_cut_and_a_hand_edited_file_is_cleaned() {
        let mut library = library();
        library.record("https://one.example/", &"t".repeat(400));
        assert_eq!(library.history[0].name.len(), NAME_LIMIT);

        let hand_edited = Library {
            bookmarks: vec![
                Entry {
                    address: "HTTPS://ONE.example/".into(),
                    name: "  One  ".into(),
                    at: 1,
                },
                // The same page again: the second copy is dropped.
                Entry {
                    address: "https://one.example".into(),
                    name: "One again".into(),
                    at: 2,
                },
                Entry {
                    address: "about:blank".into(),
                    name: "Start".into(),
                    at: 3,
                },
            ],
            history: (0..HISTORY_LIMIT + 5)
                .map(|index| Entry {
                    address: format!("https://page{index}.example/"),
                    name: String::new(),
                    at: index as u64,
                })
                .collect(),
        };
        let dir = std::env::temp_dir().join(format!("fdb-library-clean-{}", std::process::id()));
        let path = dir.join("library.json");
        save_to(&path, &hand_edited).unwrap();
        let loaded = load_from(&path);
        let _ = std::fs::remove_dir_all(dir);
        assert_eq!(loaded.bookmarks.len(), 1);
        assert_eq!(loaded.bookmarks[0].address, "https://one.example");
        assert_eq!(loaded.bookmarks[0].name, "One");
        assert_eq!(loaded.history.len(), HISTORY_LIMIT);
        // A visit without a name is named by its address.
        assert_eq!(
            loaded.history[0].name,
            format!("https://page{}.example", HISTORY_LIMIT + 4)
        );
    }

    #[test]
    fn both_lists_survive_a_restart() {
        let dir = std::env::temp_dir().join(format!("fdb-library-round-{}", std::process::id()));
        let path = dir.join("library.json");
        let mut library = library();
        library.toggle("fdn://hello.fdn", "Example Domain");
        library.record("fdn://hello.fdn", "Example Domain");
        save_to(&path, &library).unwrap();
        let loaded = load_from(&path);
        let _ = std::fs::remove_dir_all(dir);
        assert_eq!(loaded, library);
    }

    #[test]
    fn the_lists_live_beside_the_settings_of_the_run() {
        use std::ffi::OsStr;
        // A run that was given a settings file keeps its lists in the same
        // folder: its profile, not the one of the person running it.
        assert_eq!(
            path_beside(None, Some(OsStr::new("/tmp/fdb-run/settings.json"))),
            PathBuf::from("/tmp/fdb-run/library.json")
        );
        // The path a run was given outright wins over the profile.
        assert_eq!(
            path_beside(
                Some(OsStr::new("/tmp/lists/library.json")),
                Some(OsStr::new("/tmp/fdb-run/settings.json")),
            ),
            PathBuf::from("/tmp/lists/library.json")
        );
        // Without either, the lists belong to the platform config folder.
        assert_eq!(path_beside(None, None), config_dir().join("library.json"));
    }

    #[test]
    fn a_missing_or_broken_file_is_an_empty_library() {
        let dir = std::env::temp_dir().join(format!("fdb-library-broken-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        assert_eq!(load_from(&dir.join("absent.json")), Library::default());
        let broken = dir.join("broken.json");
        std::fs::write(&broken, "{\"bookmarks\": 3}").unwrap();
        assert_eq!(load_from(&broken), Library::default());
        let _ = std::fs::remove_dir_all(dir);
    }
}
