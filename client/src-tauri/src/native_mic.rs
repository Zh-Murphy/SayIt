// Rust owns the returned PCM, Objective-C owns the capture device and the bounded queue.
use std::ffi::{c_char, c_void, CString};
extern "C" {
    fn sayit_start(token: u64, preferred: *const c_char) -> i32;
    fn sayit_pull(token: u64, finish: i32, receiver: extern "C" fn(*mut c_void, *const u8, usize), out: *mut c_void) -> i32;
}
extern "C" fn receive(out: *mut c_void, data: *const u8, n: usize) {
    // sayit_pull invokes this synchronously with the Vec exclusively borrowed.
    unsafe { (*out.cast::<Vec<u8>>()).extend_from_slice(std::slice::from_raw_parts(data,n)); }
}

#[tauri::command]
pub async fn native_mic_start(window: tauri::WebviewWindow, token: u32, preferred: String) -> Result<(), String> {
    if window.label() != "main" || token == 0 { return Err("invalid session".into()); }
    let mic = CString::new(preferred).map_err(|_| "invalid device")?;
    tauri::async_runtime::spawn_blocking(move || {
        let code = unsafe { sayit_start(token.into(),mic.as_ptr()) };
        if code == 0 { Ok(()) } else { Err(format!("native mic unavailable ({code})")) }
    }).await.map_err(|e| e.to_string())?
}

#[tauri::command]
pub async fn native_mic_pull(window: tauri::WebviewWindow, token: u32, finish: bool) -> Result<tauri::ipc::Response, String> {
    if window.label() != "main" || token == 0 { return Err("invalid session".into()); }
    if !finish { tokio::time::sleep(std::time::Duration::from_millis(40)).await; }
    tauri::async_runtime::spawn_blocking(move || {
        let mut pcm = Vec::<u8>::new();
        let code = unsafe { sayit_pull(token.into(),finish.into(),receive,(&mut pcm as *mut Vec<u8>).cast()) };
        if code == 0 { Ok(tauri::ipc::Response::new(pcm)) } else { Err(format!("native mic stopped ({code})")) }
    }).await.map_err(|e| e.to_string())?
}
