//! Rust port of the [`cefsimple`](https://github.com/chromiumembedded/cef/tree/master/tests/cefsimple) example.

use cef::*;

pub mod resources;
pub mod simple_app;
pub mod simple_handler;

#[cfg(target_os = "macos")]
pub type Library = library_loader::LibraryLoader;

#[cfg(not(target_os = "macos"))]
pub struct Library;

/// The CEF build this binary links against, as the generated bindings record
/// it: `158.0.6`. The numbers are compile-time constants of the `cef` crate,
/// taken from the CEF distribution's own headers, so a bump of the engine moves
/// this string instead of leaving a copy behind.
pub fn cef_version() -> String {
    format!(
        "{}.{}.{}",
        sys::CEF_VERSION_MAJOR,
        sys::CEF_VERSION_MINOR,
        sys::CEF_VERSION_PATCH
    )
}

#[allow(dead_code)]
pub fn load_cef() -> Library {
    #[cfg(target_os = "macos")]
    let library = {
        let loader = library_loader::LibraryLoader::new(&std::env::current_exe().unwrap(), false);
        assert!(loader.load());
        loader
    };
    #[cfg(not(target_os = "macos"))]
    let library = Library;

    // Initialize the CEF API version.
    let _ = api_hash(sys::CEF_API_VERSION_LAST, 0);

    #[cfg(target_os = "macos")]
    crate::mac::setup_simple_application();

    library
}

#[cfg(target_os = "linux")]
fn linux_cef_runtime_dir() -> Option<std::path::PathBuf> {
    let root = std::path::PathBuf::from(std::env::var_os("CEF_PATH")?);
    let looks_like_cef = |dir: &std::path::Path| dir.join("libcef.so").is_file();
    if looks_like_cef(&root) {
        return Some(root);
    }
    for entry in std::fs::read_dir(&root).ok()?.flatten() {
        let path = entry.path();
        if looks_like_cef(&path) {
            return Some(path);
        }
        if let Ok(children) = std::fs::read_dir(&path) {
            for child in children.flatten() {
                if looks_like_cef(&child.path()) {
                    return Some(child.path());
                }
            }
        }
    }
    None
}

#[allow(dead_code)]
pub fn run_main(main_args: &MainArgs, cmd_line: &CommandLine, sandbox_info: *mut u8) {
    let switch = CefString::from("type");
    let is_browser_process = cmd_line.has_switch(Some(&switch)) != 1;

    let ret = execute_process(Some(main_args), None, sandbox_info);

    if is_browser_process {
        println!("launch browser process");
        assert_eq!(ret, -1, "cannot execute browser process");
    } else {
        let process_type = CefString::from(&cmd_line.switch_value(Some(&switch)));
        println!("launch process {process_type}");
        assert!(ret >= 0, "cannot execute non-browser process");
        // non-browser process does not initialize cef
        return;
    }

    crate::proxy::start();

    let mut app = simple_app::SimpleApp::new();

    let cache_root = std::env::var_os("FDB_CACHE_DIR")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::env::temp_dir().join("free-domain-browser-cef"));
    let cache_root = cache_root.to_string_lossy().into_owned();
    let cache_path = format!("{cache_root}/cache");
    let mut settings = Settings {
        // Debug bundles run without the macOS sandbox so they can be launched
        // from a terminal/agent.
        //
        // Release bundles need it too on macOS. Chromium's renderer sandbox
        // there is the seatbelt sandbox, which only works inside the App
        // Sandbox, and an App Sandboxed app cannot register the Mach port
        // that Chromium's helper processes rendezvous through. Without this
        // the helper processes trap with SIGTRAP on launch and the browser
        // quits with "GPU process isn't usable".
        no_sandbox: i32::from(cfg!(debug_assertions) || cfg!(target_os = "macos")),
        cache_path: CefString::from(cache_path.as_str()),
        root_cache_path: CefString::from(cache_root.as_str()),
        remote_debugging_port: {
            let switch = CefString::from("remote-debugging-port");
            if cmd_line.has_switch(Some(&switch)) != 0 {
                CefString::from(&cmd_line.switch_value(Some(&switch)))
                    .to_string()
                    .parse()
                    .unwrap_or(9222)
            } else if cfg!(debug_assertions) {
                9222
            } else {
                0
            }
        },
        ..Default::default()
    };
    if cfg!(debug_assertions) {
        let log_path = std::path::Path::new(&cache_root).join("cef.log");
        settings.log_file = CefString::from(log_path.to_string_lossy().as_ref());
        settings.log_severity = LogSeverity::INFO;
    }

    // On Linux the CEF binary distribution is not discovered relative to the
    // Rust binary; point Chromium at the resources shipped with CEF_PATH.
    #[cfg(target_os = "linux")]
    if let Some(root) = linux_cef_runtime_dir() {
        // cef-dll-sys flattens CEF's `Resources/` directory into the CEF root.
        // Some distributions keep a `resources/` subdirectory instead.
        let resources = if root.join("resources").is_dir() {
            root.join("resources")
        } else {
            root.clone()
        };
        settings.resources_dir_path = CefString::from(resources.to_string_lossy().as_ref());
        settings.locales_dir_path =
            CefString::from(root.join("locales").to_string_lossy().as_ref());
        eprintln!(
            "[cef] runtime={} resources={} locales={}",
            root.display(),
            resources.display(),
            root.join("locales").display()
        );
    }

    assert_eq!(
        initialize(
            Some(main_args),
            Some(&settings),
            Some(&mut app),
            sandbox_info,
        ),
        1
    );

    #[cfg(target_os = "macos")]
    let _delegate = crate::mac::setup_simple_app_delegate();

    run_message_loop();

    shutdown();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_engine_version_matches_the_distribution() {
        // `CEF_VERSION` is the distribution's own
        // `158.0.6+g23f1736+chromium-158.0.8127.89`; the numbers the About
        // toast shows have to be its leading part.
        let full = String::from_utf8_lossy(sys::CEF_VERSION);
        let full = full.trim_end_matches('\0');
        let build = full.split('+').next().expect("a CEF version");
        assert_eq!(build, cef_version());
    }
}
