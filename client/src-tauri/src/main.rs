// Prevents additional console window on Windows in release
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod commands;
mod phone;
mod native_mic;
mod error_protocol;
mod locale;
mod storage;
mod window;
mod keyboard;
mod context;
mod inject;
#[cfg(target_os="macos")] mod edit_learning;
#[cfg(target_os="macos")] mod stop_target;
mod path_guard;
mod providers { pub mod diag; pub mod types; pub mod prompt; pub mod capabilities; pub mod local_ai; }
mod models;
mod defaults;


mod ipc_body;
mod platform;

use storage::Storage;
use window::WindowState;
use keyboard::KeyboardHookManager;
use context::ContextDetector;
use tauri::{Manager, Emitter};
use std::thread;

fn notify_storage_recovery(recovery: storage::StorageRecovery) {
    match &recovery {
        storage::StorageRecovery::MovedAside { backup, error } => {
            commands::system::write_log_line(&format!("[storage] recovered: moved the unreadable database to {} error={}", backup.display(), error));
        }
        storage::StorageRecovery::InMemory { error } => {
            commands::system::write_log_line(&format!("[storage] recovered: running on an in-memory database error={}", error));
        }
    }
    let zh = matches!(locale::system_ui_lang(), locale::Lang::ZhCn);
    let text = match &recovery {
        storage::StorageRecovery::MovedAside { backup, .. } => if zh {
            format!("SayIt 的本地数据文件损坏，无法读取。\n\n已用全新的数据启动，设置和历史记录暂时为空。\n原文件已保留在：\n{}\n\n请妥善保管原文件。", backup.display())
        } else {
            format!("SayIt could not read its local data file because it is damaged.\n\nIt has started with fresh data, so settings and history are empty for now.\nThe original file was kept at:\n{}\n\nKeep this file private.", backup.display())
        },
        storage::StorageRecovery::InMemory { .. } => if zh {
            "SayIt 无法创建本地数据文件（磁盘已满或没有写入权限）。\n\n本次可以正常使用，但设置和历史记录在退出后不会保存。".to_string()
        } else {
            "SayIt could not create its local data file (the disk may be full or not writable).\n\nYou can use it now, but settings and history will not be saved after you quit.".to_string()
        },
    };
    #[cfg(target_os = "windows")]
    thread::spawn(move || {
        use windows::core::HSTRING;
        use windows::Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONWARNING, MB_OK, MB_SETFOREGROUND};
        unsafe {
            MessageBoxW(None, &HSTRING::from(text), &HSTRING::from("SayIt"), MB_OK | MB_ICONWARNING | MB_SETFOREGROUND);
        }
    });
    #[cfg(target_os = "macos")]
    crate::platform::macos::appkit::show_alert_async("SayIt", &text);
    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    let _ = text;
}

/// 主窗的图标和 WebView2 事件处理器（麦克风权限、证书、渲染进程崩溃）。
/// 启动时和主窗被重建时都要走一遍。
fn prepare_main_window(app: &tauri::AppHandle, main_window: &tauri::WebviewWindow) {
    // macOS：没有 WebView2 那几个处理器；麦克风授权由 wry 的 WKUIDelegate 默认放行，
    // 后台节流在 tauri.macos.conf.json 里用 backgroundThrottling 关掉。
    #[cfg(not(target_os = "windows"))]
    let _ = app;
    let ico_bytes = include_bytes!("../icons/icon.ico");
    if let Ok(icon) = tauri::image::Image::from_bytes(ico_bytes) {
        let _ = main_window.set_icon(icon);
    }

}

fn second_launch_should_stay_hidden(args: &[String]) -> bool {
    args.iter().any(|a| a == "--minimized") && !args.iter().any(|a| a == "--open-about")
}

/// 主窗 webview 建不起来时（`failed to create webview ... 0x80070057`），窗口对象没了，
/// 托盘和悬浮窗还在，但录音、连接全在主窗网页里 —— 用户看到的是「热键没反应」，没有任何提示。
/// 2026-10-12 开发期间撞到 7 次（多在 tauri dev 连续重启时），正式版少见但一旦发生就是整个软件失灵。
///
/// 启动 5 秒后查一次，坏了就按配置重建一次；重建后还坏就弹窗请用户重启。
fn spawn_main_window_watchdog(app: tauri::AppHandle, launched_minimized: bool) {
    thread::spawn(move || {
        // 只在开发版：设了这个环境变量就在启动后故意毁掉主窗，用来验证下面的重建（真故障没法稳定复现）。
        if cfg!(debug_assertions) && std::env::var_os("SAYIT_DEBUG_BREAK_MAIN_WINDOW").is_some() {
            thread::sleep(std::time::Duration::from_secs(2));
            let break_app = app.clone();
            let _ = app.run_on_main_thread(move || {
                if let Some(window) = break_app.get_webview_window("main") {
                    commands::system::write_log_line("[main-webview] debug: destroying the main window to test recovery");
                    let _ = window.destroy();
                }
            });
        }
        for attempt in 1..=2u32 {
            thread::sleep(std::time::Duration::from_secs(5));
            let (tx, rx) = std::sync::mpsc::channel();
            let check_app = app.clone();
            let _ = app.run_on_main_thread(move || {
                let _ = tx.send(main_window_is_broken(&check_app));
            });
            if !rx.recv_timeout(std::time::Duration::from_secs(5)).unwrap_or(false) {
                return;
            }
            if attempt == 2 {
                commands::system::write_log_line("[main-webview] main window is still unavailable after recreating; asking the user to restart");
                notify_main_window_unavailable();
                return;
            }
            commands::system::write_log_line("[main-webview] main window webview is unavailable; recreating it");
            let destroy_app = app.clone();
            let _ = app.run_on_main_thread(move || {
                if let Some(window) = destroy_app.get_webview_window("main") {
                    let _ = window.destroy();
                }
            });
            // 等旧窗口的标签真正释放，否则同名重建会报「label already exists」
            thread::sleep(std::time::Duration::from_millis(800));
            let build_app = app.clone();
            let _ = app.run_on_main_thread(move || recreate_main_window(&build_app, launched_minimized));
        }
    });
}

fn main_window_is_broken(app: &tauri::AppHandle) -> bool {
    match app.get_webview_window("main") {
        None => true,
        // 正常窗口这里一定拿得到；建失败的那种是 Err（日志里的 visible=None）
        Some(window) => window.is_visible().is_err(),
    }
}

fn recreate_main_window(app: &tauri::AppHandle, launched_minimized: bool) {
    let Some(config) = app.config().app.windows.iter().find(|w| w.label == "main").cloned() else {
        commands::system::write_log_line("[main-webview] no main window in the app config; cannot recreate");
        return;
    };
    match tauri::WebviewWindowBuilder::from_config(app, &config).and_then(|builder| builder.build()) {
        Ok(window) => {
            prepare_main_window(app, &window);
            if launched_minimized {
                window::set_main_window_memory_low(&window, true);
            } else {
                window::show_main_window(&window);
            }
            commands::system::write_log_line("[main-webview] main window recreated");
        }
        Err(e) => commands::system::write_log_line(&format!("[main-webview] failed to recreate the main window: {e}")),
    }
}

fn notify_main_window_unavailable() {
    let zh = matches!(locale::system_ui_lang(), locale::Lang::ZhCn);
    // mac 上没有托盘、也不用右键：退出入口是屏幕顶部菜单栏里的 SayIt 图标
    let text = match (zh, cfg!(target_os = "macos")) {
        (true, false) => "SayIt 的主界面没能启动，语音输入暂时不可用。\n\n请从托盘图标右键退出 SayIt，再重新打开。如果反复出现，请在设置里提交诊断。",
        (false, false) => "SayIt's main window failed to start, so voice input is unavailable for now.\n\nPlease quit SayIt from the tray icon and open it again. If this keeps happening, send a diagnostics report from Settings.",
        (true, true) => "SayIt 的主界面没能启动，语音输入暂时不可用。\n\n请点屏幕顶部菜单栏里的 SayIt 图标，选「退出 SayIt」，再重新打开。如果反复出现，请在设置里提交诊断。",
        (false, true) => "SayIt's main window failed to start, so voice input is unavailable for now.\n\nPlease quit SayIt from its icon in the menu bar at the top of the screen, then open it again. If this keeps happening, send a diagnostics report from Settings.",
    };
    #[cfg(target_os = "windows")]
    thread::spawn(move || {
        use windows::core::HSTRING;
        use windows::Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONWARNING, MB_OK, MB_SETFOREGROUND};
        unsafe {
            MessageBoxW(None, &HSTRING::from(text), &HSTRING::from("SayIt"), MB_OK | MB_ICONWARNING | MB_SETFOREGROUND);
        }
    });
    #[cfg(target_os = "macos")]
    crate::platform::macos::appkit::show_alert_async("SayIt", &text);
    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    let _ = text;
}

#[tauri::command]
fn offline_check_requested() -> bool { std::env::args().any(|a| a == "--check-bundled-sample") }

#[tauri::command]
fn offline_check_passed(window: tauri::WebviewWindow) {
    if offline_check_requested() { println!("OFFLINE_SAMPLE_OK visible={:?} size={:?}", window.is_visible(),window.inner_size()); }
}

fn main() {
    unsafe {commands::system::sayit_watch_launch()};
    // macOS：同样要赶在第一个 WebView 创建之前——关掉 WKWebView 输入框里的智能引号和破折号，
    // 否则 Prompt、热词里打的 " 和 -- 会被换成弯引号和长破折号（见 appkit.rs）。
    #[cfg(target_os = "macos")]
    platform::macos::appkit::disable_webkit_smart_substitutions();

    let db_path = dirs::data_local_dir()
        .unwrap_or_else(|| std::path::PathBuf::from("."))
        .join("local.sayit.intel.offline")
        .join("sayit.db");

    let (storage, storage_recovery) = Storage::open_or_recover(db_path);
    if let Some(recovery) = storage_recovery {
        notify_storage_recovery(recovery);
    }

    // Preserve v02 preferences. Do not interrupt existing users with the initial setup wizard.
    if storage.get("localV02User",None).is_null() {
        let had_model = storage.get("localAsr.modelId",None).is_string();
        let _ = storage.set("localV02User",&serde_json::json!(had_model));
    }
    for (key, value) in [
        ("workMode", serde_json::json!("local")),
        ("aiEnabled", serde_json::json!(false)),
        ("historyEnabled", serde_json::json!(false)),
        ("localAsr.modelId", serde_json::json!("sensevoice-small-gguf")),
        ("localAsr.accelerator", serde_json::json!("cpu")),
        ("audioRetentionEnabled", serde_json::json!(false)),
        ("contextAwareWritingEnabled", serde_json::json!(false)),
        ("ask.useSelection",serde_json::json!(false)),
        ("ask.searchMode",serde_json::json!("off")),
        ("autoCheckUpdate",serde_json::json!(false)),
        ("localStatsEnabled",serde_json::json!(false)),
    ] {
        if matches!(key,"workMode"|"autoCheckUpdate"|"ask.searchMode") || storage.get(key,None).is_null(){
            storage.set(key,&value).expect("local settings");
        }
    }
    if let Some(dir) = storage.get("localAsr.modelsDir",None).as_str().filter(|v| !v.trim().is_empty()){
        models::downloader::set_custom_models_dir(Some(dir.into()));
    }

    // 「按住说话」0.2.6 下线时启动会把存量值清成空串，现在恢复为独立快捷键：照常读用户的设置，
    // 空串 = 不监听（默认值也是空串，见 defaults::SHORTCUT_PTT）。
    let ptt_setting_val = storage.get("shortcutPTT", None);
    let ptt_str = ptt_setting_val.as_str().unwrap_or(defaults::SHORTCUT_PTT).to_string();
    let hf_setting_val = storage.get("shortcutHandsFree", None);
    let hf_str = hf_setting_val.as_str().unwrap_or(defaults::SHORTCUT_HANDS_FREE).to_string();
    let ai_toggle_setting_val = storage.get("shortcutToggleAi", None);
    let ai_toggle_str = ai_toggle_setting_val.as_str().unwrap_or(defaults::SHORTCUT_TOGGLE_AI).to_string();
    log::info!("PTT setting from DB: raw={:?} parsed={:?}", ptt_setting_val, ptt_str);
    log::info!("HF setting from DB: raw={:?} parsed={:?}", hf_setting_val, hf_str);

    // 空闲超时卸载：默认让本地模型常驻，用户可在设置里选择 10 / 30 / 60 分钟。
    // 守护线程始终只启动一个，0 表示仅监听动态配置、不执行卸载。
    let idle_minutes = storage
        .get("localAsr.unloadIdleMinutes", None)
        .as_u64()
        .unwrap_or(0);
    models::gguf_asr::spawn_idle_unloader(idle_minutes);

    let window_state = WindowState::new();
    let keyboard_hook = KeyboardHookManager::new();
    let context_detector = ContextDetector::new();

    tauri::Builder::default()
        // 单实例锁：必须作为第一个插件注册。第二次启动时不新开进程，
        // 而是唤起已有窗口，避免两个客户端同时收全局热键、各插一份文本。
        .plugin(tauri_plugin_single_instance::init(|app, args, _cwd| {
            // macOS：登录项带 --minimized 启动时 SayIt 可能已经在跑（用户先手动打开了），
            // 这时把启动请求交给已有实例就够了，不能把主窗口调出来。
            #[cfg(target_os = "macos")]
            if second_launch_should_stay_hidden(&args) {
                log::info!("Second launch with --minimized while already running; staying hidden");
                return;
            }
            if let Some(w) = app.get_webview_window("main") {
                window::show_main_window(&w);
                if args.iter().any(|a| a == "--open-about") {
                    let _ = w.emit("open-about", ());
                }
            }
        }))
        .manage(storage)
        .manage(window_state)
        .manage(keyboard_hook)
        .manage(context_detector)

        .setup(move |app| {
            phone::setup(app.handle());
            // macOS：登录时要不要启动只由「登录时自动启动」决定，不让系统的「重新登录时重新打开窗口」
            // 把 SayIt 当普通应用不带参数地拉起来（那样主窗口会在登录后弹出来，见 appkit.rs）。
            #[cfg(target_os = "macos")]
            platform::macos::appkit::disable_relaunch_on_login();
            // SayIt's main window and lazy overlay share one WebView2 user-data directory.
            // Per-window browser arguments violate WebView2's environment compatibility
            // contract. Fail loudly during startup instead of leaving a half-working app
            // whose main window works but whose overlay can never be created.
            let unsafe_windows = app
                .config()
                .app
                .windows
                .iter()
                .filter_map(|window| {
                    window.additional_browser_args.as_ref().map(|args| {
                        format!("{}(argsLen={})", window.label, args.len())
                    })
                })
                .collect::<Vec<_>>();
            if !unsafe_windows.is_empty() {
                let message = format!(
                    "per-window additionalBrowserArgs is forbidden for shared WebView2 data: {}",
                    unsafe_windows.join(", ")
                );
                log::error!("WebView2 configuration invariant failed: {message}");
                return Err(std::io::Error::new(std::io::ErrorKind::InvalidInput, message).into());
            }

            let hook: tauri::State<KeyboardHookManager> = app.state();
            hook.start(app.handle(), &ptt_str, &hf_str, &ai_toggle_str);

            // 设置窗口图标（用 ICO 文件，包含多尺寸帧，Windows 自动选最合适的）
            // 并根据启动方式决定是否显示主窗口：
            // 开机自启会带 --minimized 参数 → 保持隐藏，静默停留在托盘
            // 用户手动打开则正常显示（窗口配置为 visible:false，需显式 show）
            #[cfg(target_os="macos")]
            if std::env::args().any(|arg|arg=="--check-permissions") {
                // Read-only status for silent upgrade validation. Never request access here.
                println!("SayIt permissions: accessibility={} microphone={}",platform::macos::ax::is_trusted(),platform::macos::permissions::microphone_status());
                println!("SayIt login enabled={}",commands::system::get_auto_launch().unwrap_or(false));
            }
            let launched_minimized = std::env::args().any(|arg| arg == "--minimized")
                || unsafe {commands::system::sayit_at_login()!=0};
            // 自动更新安装完成后，看门人进程会带 --open-about 重新拉起本程序，
            // 用于自动打开并跳转到关于页，让用户能确认更新已生效。
            let launched_open_about = std::env::args().any(|arg| arg == "--open-about");
            if let Some(main_window) = app.get_webview_window("main") {
                prepare_main_window(app.handle(), &main_window);

                if !launched_minimized {
                    // show() 只清 SW_HIDE，不解除最小化（iconic）状态：窗口若以
                    // 最小化状态诞生，只 show 会停在 -32000 的停车位上，看起来"没启动"。
                    // 托盘/单实例路径都是 show + unminimize，这里保持一致。
                    window::show_main_window(&main_window);
                    log::info!(
                        "Main window shown (minimized={:?} visible={:?})",
                        main_window.is_minimized().ok(),
                        main_window.is_visible().ok()
                    );
                } else {
                    log::info!("Launched with --minimized, staying hidden in tray");
                    window::set_main_window_memory_low(&main_window, true);
                    // macOS：开机自启时只出现在菜单栏，不在 Dock 里占位
                    window::set_dock_icon_visible(app.handle(), false);
                }
                if launched_open_about {
                    let _ = main_window.emit("open-about", ());
                }
            }
            spawn_main_window_watchdog(app.handle().clone(), launched_minimized);

            // 托盘图标 + 原生菜单（macOS：菜单栏图标）
            commands::tray::build_tray(app.handle())?;
            // macOS 顶部菜单栏里的应用菜单（中文 / 英文跟随界面语言，带 ⌘, 打开设置）
            #[cfg(target_os = "macos")]
            commands::tray::install_macos_app_menu(app.handle())?;

            // Register all global shortcuts (hands-free combo + preset-switch shortcuts).
            // Single keys are handled by the keyboard hook, not here.
            {
                let storage: tauri::State<Storage> = app.state();
                commands::shortcuts::register_all_global_shortcuts(app.handle(), storage.inner());
            }

            // 把首次 overlay WebView 的创建成本挪到启动后的空闲时段。延迟执行避免与主窗
            // 首屏、托盘和键盘钩子争抢启动资源；用户若在此之前已开始口述，预热会看到
            // overlay 已存在或正在显示并安全跳过。
            {
                let overlay_app = app.handle().clone();
                let _ = thread::Builder::new()
                    .name("overlay-prewarm".to_string())
                    .spawn(move || {
                        thread::sleep(std::time::Duration::from_millis(1_500));
                        let window_state = overlay_app.state::<WindowState>();
                        window_state.prewarm_overlay(&overlay_app);
                    });
            }

            Ok(())
        })
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_global_shortcut::Builder::new().build())
        .plugin(tauri::plugin::Builder::<tauri::Wry, ()>::new("local-only")
            .on_navigation(|_, url| url.scheme() == "tauri" && url.host_str() == Some("localhost"))
            .build())

        .invoke_handler(tauri::generate_handler![
            providers::local_ai::local_polish,
            providers::local_ai::ai_ask,
            providers::local_ai::test_ai_connection,
            providers::local_ai::ai_builtin_search_support,
            commands::storage::learning_import,
            commands::storage::learning_clear_imports,
            commands::storage::learning_page,
            commands::storage::history_list,
            commands::storage::history_count,
            commands::storage::history_add,
            commands::storage::history_update,
            commands::storage::history_delete,
            commands::storage::history_set_favorite,
            commands::paste::get_active_app_context,
            commands::system::get_auto_launch,
            commands::system::set_auto_launch,
            commands::system::save_audio_to_downloads,
            commands::system::reveal_file_in_folder,
            commands::system::open_folder,
            commands::tray::set_tray_ai_enabled,
            commands::audio::save_audio_file,
            commands::audio::save_pcm_as_wav,
            commands::audio::save_pcm_as_wav_raw,
            commands::audio::read_audio_file_bytes,
            commands::audio::save_recording_to_downloads,
            commands::audio::read_audio_file,
            commands::audio::audio_file_exists,
            commands::audio::delete_audio_file,
            commands::export::save_text_export,
            commands::export::save_export_bundle,
            commands::export::save_full_export,
            commands::backup::get_backup_directory,
            commands::backup::export_config,
            commands::backup::export_full,
            commands::backup::inspect_config_import,
            commands::backup::import_config,
            commands::backup::import_full,
            commands::backup::restart_app,
            providers::capabilities::asr_hotword_capability,
            providers::capabilities::asr_hotword_capability_matrix,
            models::registry::list_available_models,
            models::registry::download_model,
            models::registry::delete_model,
            models::registry::open_models_folder,
            models::registry::open_model_folder,
            models::registry::get_models_dir,
            models::registry::set_models_dir,
            phone::phone_status,
            phone::phone_rules,
            phone::phone_formatted,
            phone::apple_replacements,
            models::local_asr::local_transcribe,
            models::local_asr::legacy_models_reclaimed_bytes,
            models::gguf_asr::gguf_asr_diagnostics,
            models::test_audio::run_asr_benchmark,
            native_mic::native_mic_start, native_mic::native_mic_pull,
            offline_check_requested, offline_check_passed,
            commands::storage::store_get,
            commands::storage::store_set,
            commands::storage::store_delete,
            commands::window::present_overlay,
            commands::window::show_overlay,
            commands::window::hide_overlay,
            commands::window::update_overlay_state,
            commands::window::overlay_ready,
            commands::window::overlay_render_ack,
            commands::window::get_overlay_health,
            commands::window::overlay_pong,
            commands::paste::paste_text,
            commands::paste::get_recording_context,
            commands::paste::get_probe_result,
            commands::paste::copy_text,
            commands::system::get_system_ui_language,
            commands::tray::refresh_native_menus,
            commands::audio_mute::mute_system_output,
            commands::audio_mute::restore_system_output,
            commands::audio_mute::get_mic_mute_state,
            commands::audio_mute::list_capture_endpoints,
            commands::permissions::get_platform_permissions,
            commands::permissions::request_accessibility_permission,
            commands::permissions::open_privacy_settings,
            commands::shortcuts::shortcuts_changed,
            commands::shortcuts::test_shortcut,
            commands::shortcuts::get_ptt_physical_key_states,
            commands::shortcuts::set_escape_action_mode,
            commands::shortcuts::set_card_hotkeys,
            commands::shortcuts::begin_shortcut_capture,
            commands::shortcuts::end_shortcut_capture,
            models::registry::list_downloaded_models,
            models::local_asr::local_transcribe_raw,
            models::local_asr::preload_local_model,
            models::local_asr::unload_local_model,
            models::local_asr::set_local_model_idle_unload,
            models::test_audio::get_test_audio_b64,
        ])
        .on_window_event(|window, event| {
            // 点击关闭按钮时隐藏到托盘，而不是退出
            if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                if window.label() == "main" {
                    api.prevent_close();
                    window::hide_main_window(window);
                }
            }
        })
        .build(tauri::generate_context!())
        .expect("error while building tauri application")
        .run(|app_handle, event| {
            // macOS：主窗藏起来后点 Dock 图标，系统发 Reopen，此时把主窗显示出来。
            #[cfg(target_os = "macos")]
            if let tauri::RunEvent::Reopen { .. } = event {
                if let Some(w) = app_handle.get_webview_window("main") {
                    window::show_main_window(&w);
                }
            }
        });
}

#[cfg(test)]
mod second_launch_tests {
    use super::second_launch_should_stay_hidden;

    fn args(list: &[&str]) -> Vec<String> {
        list.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn login_item_launch_while_running_stays_hidden() {
        assert!(second_launch_should_stay_hidden(&args(&["/Applications/SayIt.app/Contents/MacOS/sayit", "--minimized"])));
    }

    #[test]
    fn manual_launch_and_post_update_relaunch_show_the_window() {
        assert!(!second_launch_should_stay_hidden(&args(&["/Applications/SayIt.app/Contents/MacOS/sayit"])));
        assert!(!second_launch_should_stay_hidden(&args(&["sayit", "--minimized", "--open-about"])));
        assert!(!second_launch_should_stay_hidden(&args(&["sayit", "--open-about"])));
    }
}

#[cfg(test)]
mod config_tests {
    use serde_json::Value;

    #[test]
    fn configured_windows_do_not_override_webview2_browser_args() {
        let config: Value = serde_json::from_str(include_str!("../tauri.conf.json"))
            .expect("tauri.conf.json must be valid JSON");
        let windows = config
            .pointer("/app/windows")
            .and_then(Value::as_array)
            .expect("tauri.conf.json must define app.windows");

        let offenders = windows
            .iter()
            .filter_map(|window| {
                window
                    .get("additionalBrowserArgs")
                    .filter(|value| !value.is_null())
                    .map(|_| {
                        window
                            .get("label")
                            .and_then(Value::as_str)
                            .unwrap_or("<unknown>")
                    })
            })
            .collect::<Vec<_>>();

        assert!(
            offenders.is_empty(),
            "WebView2 args must be global; per-window overrides found on: {offenders:?}"
        );
    }

}
