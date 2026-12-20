use crate::context::{AppContext, ContextDetector};
use crate::inject;
use serde::Serialize;
use serde_json::Value;
use tauri::State;

#[derive(Serialize)]
pub struct PasteResult {
    pub ok: bool,
    #[serde(rename="insertedText",skip_serializing_if="Option::is_none")]
    pub inserted_text: Option<String>,
    pub strategy: Option<String>,
    pub reason: Option<String>,
    pub detail: Option<String>,
    /// True when paste used SendInput on a Chromium window — can't verify success.
    #[serde(default)]
    pub uncertain: bool,
}

/// paste_text accepts optional pre-probed hwnd/focusHwnd from the frontend.
/// When provided, it uses inject_text_to_hwnd which skips re-capturing context
/// (avoids the stale-foreground-window problem after PTT release).
#[tauri::command]
pub fn paste_text(
    app: tauri::AppHandle,
    dictation: Option<bool>,
    stop_token: Option<u64>,
    rich_html: Option<String>,
    text: String,
    hwnd: Option<String>,
    focus_hwnd: Option<String>,
    restore_clipboard: Option<bool>,
) -> Result<PasteResult, String> {
    let restore_clipboard = restore_clipboard.unwrap_or(false);
    #[cfg(target_os="macos")]
    if let Some(id) = stop_token {
        let pid = hwnd.as_deref().and_then(|h|h.parse().ok()).unwrap_or_default();
        if !crate::stop_target::valid(id,pid) {return Err("foreground_changed".into())}
    }
    #[cfg(target_os="macos")]
    let lease = if dictation==Some(true) {crate::edit_learning::begin(app, hwnd.as_deref().and_then(|h|h.parse().ok()).unwrap_or_default(), &text)}else{None};
    #[cfg(not(target_os="macos"))]
    let lease:Option<(String,std::sync::mpsc::Sender<bool>)>=None;
    let inserted_text=lease.as_ref().filter(|(value,_)| *value!=text).map(|(value,_)|value.clone());
    let text=inserted_text.as_ref().unwrap_or(&text);
    let result = match hwnd.as_deref() {
        Some(h) if !h.is_empty() && h != "0" => {
            let target_val = h.parse::<isize>().unwrap_or(0);
            let focus_val = focus_hwnd
                .as_deref()
                .and_then(|f| f.parse::<isize>().ok())
                .unwrap_or(0);
            crate::commands::system::write_log_line(&format!(
                "[RUST] [paste] pre-probed hwnd target={} focus={}",
                target_val, focus_val
            ));
            #[cfg(target_os="macos")]
            {inject::inject_checked(&text,target_val as i32,restore_clipboard,stop_token,rich_html.as_deref())}
            #[cfg(not(target_os="macos"))]
            inject::inject_text_to_hwnd(&text, target_val, focus_val, restore_clipboard)
        }
        _ => {
            crate::commands::system::write_log_line(
                "[RUST] [paste] no pre-probed hwnd, fallback to inject_text",
            );
            inject::inject_text(&text, restore_clipboard)
        }
    };

    if let Some((_,done))=lease {let _=done.send(result.ok);}
    Ok(PasteResult {
        inserted_text,
        ok: result.ok,
        strategy: result.strategy,
        reason: result.reason,
        detail: result.detail,
        uncertain: result.uncertain,
    })
}

#[tauri::command]
pub fn get_probe_result(detector: State<ContextDetector>) -> Result<Value, String> {
    let started_at = chrono::Utc::now().timestamp_millis();
    let ctx = detector.capture("probe");
    let completed_at = chrono::Utc::now().timestamp_millis();

    Ok(probe_result_for_context(&ctx, started_at, completed_at))
}

/// 录音启动只捕获一次前台窗口，同时返回提示词路由所需的完整上下文与插字探测结果。
/// 过去前端连续调用 get_active_app_context + get_probe_result，底层 UI Automation 会
/// 对同一个窗口完整扫描两遍，既增加热键延迟，也给两次捕获之间的焦点变化留下竞态。
#[tauri::command]
pub fn get_recording_context(
    final_target: Option<bool>,
    include_text_context: Option<bool>,
    detector: State<ContextDetector>,
) -> Result<Value, String> {
    let started_at = chrono::Utc::now().timestamp_millis();
    let ctx = detector.capture_recording(if final_target==Some(true) {"recording_stop"}else{"recording_start"}, include_text_context.unwrap_or(false));
    let completed_at = chrono::Utc::now().timestamp_millis();
    let app_context = serde_json::to_value(&ctx).map_err(|e| e.to_string())?;
    let mut probe = probe_result_for_context(&ctx, started_at, completed_at);
    #[cfg(target_os="macos")]
    if final_target==Some(true) {
        probe["stopToken"]=serde_json::json!(ctx.stop_token);
        // Native paste checks the saved destination before and after writing
        // the clipboard. AX editability is not a prerequisite for Cmd+V.
        let allowed=ctx.stop_token.is_some() && !ctx.is_password;
        probe["editable"]=allowed.into();
        probe["recheckFocus"]=false.into();
        if allowed {probe["verdict"]="window_paste".into();}
    }

    Ok(serde_json::json!({
        "appContext": app_context,
        "probe": probe,
    }))
}

fn probe_result_for_context(ctx: &AppContext, started_at: i64, completed_at: i64) -> Value {
    // 与 inject 共用同一个判据实现，顺带拿到「结论是哪一层给出的」
    let gate = crate::inject::editability_gate(ctx);
    let editable = gate.is_editable();

    // Check if the target is our own process
    let is_current_app_process = {
        let self_pid = std::process::id();
        ctx.pid == self_pid
    };

    // Build a verdict string
    let verdict = if is_current_app_process {
        "self_process"
    } else if editable {
        "editable"
    } else {
        "not_editable"
    };

    let probe_id = started_at; // use timestamp as probe ID

    serde_json::json!({
        "editable": editable,
        "recheckFocus":true,
        "secure":ctx.is_password,
        "hwnd": &ctx.hwnd,
        "focusHwnd": &ctx.focus_hwnd,
        "pid": ctx.pid,
        "tid": ctx.tid,
        "process": &ctx.process_name,
        // not_editable 时前端只把这个 detail 串记进日志（见 RecorderOrchestrator 的
        // "Target is not editable"），所以四层判据的输入和结论都得在里面 —— 缺了的话
        // 日志只能说明"被拦了"，说不出是哪一层落空。
        "detail": crate::inject::describe_editability(ctx, gate),
        // 结构化的同一件事，供诊断界面直接展示，不必让前端再解析 detail 串
        "gate": gate.as_str(),
        "hasCaret": ctx.has_caret,
        "windowClass": &ctx.window_class,
        "focusClass": &ctx.focus_class,
        "controlType": &ctx.control_type,
        "automationId": &ctx.automation_id,
        "isValuePatternAvailable": ctx.is_value_pattern_available,
        "isTextPatternAvailable": ctx.is_text_pattern_available,
        "isTextPattern2Available": ctx.is_text_pattern2_available,
        "isKeyboardFocusable": ctx.is_keyboard_focusable,
        "isEnabled": ctx.is_enabled,
        "isReadOnly": ctx.is_read_only,
        "verdict": verdict,
        "probeId": probe_id,
        "startedAt": started_at,
        "completedAt": completed_at,
        "isCurrentAppProcess": is_current_app_process,
    })
}

#[tauri::command]
pub fn get_active_app_context(detector: State<ContextDetector>) -> Result<Option<Value>, String> {
    let ctx = detector.capture("query");
    let val = serde_json::to_value(&ctx).map_err(|e| e.to_string())?;
    Ok(Some(val))
}

#[tauri::command]
pub fn copy_text(text: String) -> Result<(), String> {
    inject_to_clipboard(&text).map_err(|e| e.to_string())
}

fn inject_to_clipboard(text: &str) -> Result<(), String> {
    #[cfg(windows)]
    {
        unsafe {
            if crate::inject::set_clipboard_with_retry_pub(text, 5, 30) {
                Ok(())
            } else {
                Err("clipboard write failed".to_string())
            }
        }
    }
    #[cfg(target_os = "macos")]
    {
        crate::inject::copy_to_clipboard(text)
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    {
        let _ = text;
        Err("not implemented on this platform".to_string())
    }
}
