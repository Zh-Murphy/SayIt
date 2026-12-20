use tauri::AppHandle;
use base64::Engine;
pub fn suppress_exit_install() {}
// Private build: no file log or analytics sink.
pub fn write_log_line(_: &str) {}
#[tauri::command]
pub fn get_system_ui_language() -> String {
    crate::locale::system_ui_lang().tag().to_string()
}

extern "C" {
    pub fn sayit_watch_launch();
    pub fn sayit_at_login() -> i32;
    fn sayit_login_enabled() -> i32;
    fn sayit_login_set(enabled:i32) -> i32;
}

#[tauri::command]
pub fn get_auto_launch() -> Result<bool,String> {
    Ok(unsafe {sayit_login_enabled()!=0})
}

#[tauri::command]
pub fn set_auto_launch(enable:bool) -> Result<(),String> {
    if unsafe {sayit_login_set(enable as i32)}!=0 {Ok(())}
    else {Err("请在系统设置的登录项中检查 SayIt Local".into())}
}

#[tauri::command]
pub fn save_audio_to_downloads(base64_data: String, filename: String) -> Result<String, String> {
    let downloads = dirs::download_dir()
        .ok_or_else(|| "Could not locate the Downloads directory".to_string())?;

    // filename 会拼进下载目录，带 `..\` 就能写到别处（比如开机启动目录）。只收单段的 .wav 名字。
    if !crate::path_guard::is_plain_file_name(&filename, "wav") {
        return Err("Invalid audio file name".to_string());
    }

    let bytes = base64::engine::general_purpose::STANDARD
        .decode(&base64_data)
        .map_err(|e| format!("Failed to decode base64 audio: {}", e))?;

    let dest = downloads.join(&filename);
    std::fs::write(&dest, &bytes).map_err(|e| format!("Failed to write file: {}", e))?;

    let path_str = dest.to_string_lossy().to_string();
    write_log_line(&format!("[INFO] [audio] Audio saved to {}", path_str));
    Ok(path_str)
}

/// 打开文件所在的文件夹（并选中文件）
#[tauri::command]
pub fn reveal_file_in_folder(file_path: String) -> Result<(), String> {
    // 只对真实存在的本地文件/目录调 explorer。explorer 的参数里塞 URL 或 shell: 路径
    // 会被它当成要打开的东西，不再是"在文件夹里选中"。
    let path = std::path::Path::new(&file_path);
    if !path.is_absolute() || !path.exists() {
        return Err(format!("File does not exist: {}", file_path));
    }
    #[cfg(target_os = "windows")]
    {
        // explorer /select, 会打开文件夹并高亮选中文件
        std::process::Command::new("explorer")
            .arg("/select,")
            .arg(&file_path)
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }
    #[cfg(target_os = "macos")]
    {
        std::process::Command::new("open")
            .arg("-R")
            .arg(&file_path)
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }
    #[cfg(target_os = "linux")]
    {
        let path = std::path::PathBuf::from(&file_path);
        let dir = path.parent().unwrap_or(&path);
        std::process::Command::new("xdg-open")
            .arg(dir.to_string_lossy().to_string())
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }
    Ok(())
}

/// 直接打开指定文件夹。
#[tauri::command]
pub fn open_folder(folder_path: String) -> Result<(), String> {
    let path = std::path::PathBuf::from(&folder_path);
    if !path.is_dir() {
        return Err(format!("Folder does not exist: {}", folder_path));
    }

    #[cfg(target_os = "windows")]
    std::process::Command::new("explorer")
        .arg(&path)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    #[cfg(target_os = "macos")]
    std::process::Command::new("open")
        .arg(&path)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    #[cfg(target_os = "linux")]
    std::process::Command::new("xdg-open")
        .arg(&path)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    Ok(())
}
