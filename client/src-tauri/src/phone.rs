use crate::{storage::Storage,models::local_asr};
use std::{ffi::{CStr,CString,c_char},sync::{Mutex,OnceLock},path::PathBuf,fs,io::{Read,Write},os::unix::fs::OpenOptionsExt};
use base64::{Engine,engine::general_purpose::STANDARD};
use serde_json::{Value,json};
use tauri::{Manager,Emitter,AppHandle};

static APP:OnceLock<AppHandle>=OnceLock::new();
static RULES:Mutex<Option<Value>>=Mutex::new(None);
type Pending = (String,std::sync::mpsc::Sender<String>);
static FORMAT: Mutex<Option<Pending>>=Mutex::new(None);
#[tauri::command]
pub fn phone_formatted(id:String,text:String) {
    if let Ok(mut slot)=FORMAT.lock(){
        if slot.as_ref().is_some_and(|(key,_)| *key==id) {
            if let Some((_,reply))=slot.take(){let _=reply.send(text);}
        }
    }
}
fn format_text(raw:&str)->Option<String>{
    let app=APP.get()?;
    let id=uuid::Uuid::new_v4().to_string();
    let (send,recv)=std::sync::mpsc::channel();
    *FORMAT.lock().ok()?=Some((id.clone(),send));
    let _=app.emit_to("main","phone-format",json!({"id":id,"raw":raw}));
    let answer=recv.recv_timeout(std::time::Duration::from_millis(1500)).ok();
    *FORMAT.lock().ok()?=None;
    answer.filter(|s|!s.is_empty())
}
static PAIR_LOCK:Mutex<()>=Mutex::new(());
static LAST:std::sync::atomic::AtomicU64=std::sync::atomic::AtomicU64::new(0);
type Receiver = extern "C" fn(*const u8,usize)->*mut c_char;
type Release = extern "C" fn(*mut c_char);
extern "C" {
    fn sayit_listen(code:*const c_char,receive:Receiver,release:Release)->bool;
    fn sayit_link_ready()->bool;
    fn sayit_pair_image(code:*const c_char)->*mut c_char;
    fn sayit_free_image(p:*mut c_char);
}

fn directory()->Result<PathBuf,String>{
    dirs::data_local_dir().map(|p|p.join("local.sayit.intel.offline")).ok_or("未找到数据目录".into())
}
fn listen(code:Option<&str>)->Result<(),String>{
    let value=code.map(CString::new).transpose().map_err(|_|"配对格式错误")?;
    let ok=unsafe{sayit_listen(value.as_ref().map_or(std::ptr::null(),|s|s.as_ptr()),receive,release)};
    if ok {Ok(())} else {Err("无法启动局域网连接".into())}
}
pub fn setup(app: &AppHandle){
    let _=APP.set(app.clone());
    if let Ok(path)=directory(){
        if let Ok(code)=fs::read_to_string(path.join("iphone.pair")){let _=listen(Some(&code));}
    }
}
#[tauri::command]
pub fn phone_status(action:String)->Result<Value,String>{
    use std::sync::atomic::Ordering::Relaxed;
    let _guard=PAIR_LOCK.lock().map_err(|_|"联动忙")?;
    let path=directory()?.join("iphone.pair");
    if action=="disable" {
        if path.exists(){fs::remove_file(&path).map_err(|_|"无法移除配对")?;}
        listen(None)?;
        LAST.store(0,Relaxed);
    }
    if action=="enable" && !path.exists() {
        let mut key=[0u8;32];
        fs::File::open("/dev/urandom").and_then(|mut r|r.read_exact(&mut key)).map_err(|_|"无法建立配对")?;
        let code=format!("sayit:1:{}:{}",uuid::Uuid::new_v4(),STANDARD.encode(key));
        let tmp=path.with_extension(format!("tmp-{}",uuid::Uuid::new_v4()));
        let result=fs::OpenOptions::new().create_new(true).write(true).mode(0o600).open(&tmp)
            .and_then(|mut f|{f.write_all(code.as_bytes())?;f.sync_all()?;fs::rename(&tmp,&path)});
        if result.is_err(){let _=fs::remove_file(&tmp);return Err("无法保存配对".into())}
        listen(Some(&code))?;
    }
    let mut qr=None;
    if matches!(action.as_str(),"enable"|"show") {
        let code=fs::read_to_string(&path).map_err(|_|"请先启用联动")?;
        if !unsafe{sayit_link_ready()} && action=="show"{listen(Some(&code))?;}
        let text=CString::new(code).map_err(|_|"配对格式错误")?;
        unsafe{
            let p=sayit_pair_image(text.as_ptr());
            if !p.is_null(){ qr=Some(CStr::from_ptr(p).to_string_lossy().into_owned());sayit_free_image(p);}
        }
    }
    Ok(json!({"enabled":path.exists(),"ready":unsafe{sayit_link_ready()},"qr":qr,"last":LAST.load(Relaxed)}))
}

#[tauri::command]
pub fn phone_rules(snapshot:Value)->Result<(),String>{
    if !snapshot["words"].is_array()||!snapshot["rules"].is_array()||!snapshot["phrases"].is_array(){return Err("词库格式错误".into())}
    *RULES.lock().map_err(|_|"更新失败")?=Some(snapshot);
    Ok(())
}
extern "C" fn receive(ptr:*const u8,len:usize)->*mut c_char{
    let result=std::panic::catch_unwind(||{
        let data=unsafe{std::slice::from_raw_parts(ptr,len)};
        let request:Value=serde_json::from_slice(data).ok()?;
        let app=APP.get()?;
        let storage=app.state::<Storage>();
        let response=exchange(&storage,&request,||{let _=app.emit_to("main","phone-refresh",());}).ok()?;
        if let Ok(now)=std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH){
            LAST.store(now.as_secs(),std::sync::atomic::Ordering::Relaxed);
        }
        CString::new(response.to_string()).ok()
    });
    result.ok().flatten().map(CString::into_raw).unwrap_or_default()
}
extern "C" fn release(p:*mut c_char){unsafe{drop(CString::from_raw(p));}}

fn exchange(db:&Storage,req:&Value,changed:impl Fn())->Result<Value,String>{
    if req["version"]!=1{return Err("version".into())}
    let snapshot=RULES.lock().map_err(|_|"busy")?.clone();
    match req["op"].as_str(){
        Some("sync")=>{
            let cursor=req["cursor"].as_i64().filter(|n|*n>=0).ok_or("cursor")?;
            let batch=req["items"].as_array().filter(|b|b.len()<=100).ok_or("batch")?;
            let words=req["personal"].as_array().ok_or("personal")?;
            if words.iter().any(|word| !word.as_str().is_some_and(|s|s.len()<=256 && !s.trim().is_empty())){return Err("word".into())}
            let (items,added)=db.phone_exchange(cursor,batch).map_err(|_|"storage")?;
            let updated=db.get("iphone.personal",None)!=req["personal"];
            if updated {db.set("iphone.personal",&req["personal"]).map_err(|_|"words")?;}
            if updated || added>0 {changed();}
            Ok(json!({"version":1,"items":items,"more":items.len()==100,"rules":snapshot}))
        }
        Some("voice")=>{
            let model=db.get("localAsr.modelId",None).as_str().unwrap_or("sensevoice-small-gguf").to_owned();
            let raw=req["audio"].as_str().ok_or("audio")?;
            let pcm=STANDARD.decode(raw).map_err(|_|"pcm")?;
            if pcm.len()%2!=0 || pcm.len()<1600{return Err("length".into())}
            let samples=pcm.chunks_exact(2).map(|s| i16::from_le_bytes([s[0],s[1]]) as f32/32768.).collect();
            let mut terms:Vec<String>=serde_json::from_value(db.get("iphone.personal",None)).unwrap_or_default();
            if let Some(rules)=snapshot{
                if let Some(words)=rules["prompt"].as_array(){terms.extend(words.iter().filter_map(|v|v.as_str().map(String::from)));}
            }
            let result=tauri::async_runtime::block_on(local_asr::transcribe_samples(samples,model,None,Some("cpu".into()),None,terms))?;
            Ok(json!({"version":1,"text":result.text,"formatted":format_text(&result.text)}))
        }
        _=>Err("operation".into())
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    #[test] fn sync_and_replay(){
        let db=Storage::new(":memory:".into()).unwrap();
        let request=json!({"version":1,"op":"sync","items":[{"id":format!("ios-{}",uuid::Uuid::new_v4()),"time":10,"raw":"测试","text":"测试。"}],"personal":["SayIt"],"cursor":0});
        assert_eq!(exchange(&db,&request,||{}).unwrap()["items"][0]["text"],"测试。");
        assert_eq!(db.get("iphone.personal",None),json!(["SayIt"]));
        assert!(exchange(&db,&request,||panic!("duplicated")).is_ok());
        assert!(exchange(&db,&json!({"version":2,"op":"sync"}),||{}).is_err());
        assert_eq!(db.history_count(None,false),1);
    }
}

/// Only parses a file explicitly selected by the user. Never opens system or contact databases.
#[tauri::command]
pub fn apple_replacements(bytes: Vec<u8>) -> Result<Vec<Value>,String> {
    if bytes.len()>8*1024*1024 {return Err("文本替换文件过大".into());}
    let plist=plist::Value::from_reader(std::io::Cursor::new(bytes)).map_err(|_|"请选择苹果导出的文本替换 plist")?;
    let rows=plist.as_array().ok_or("文件中没有文本替换列表")?;
    let mut output=vec![];
    for row in rows {
        if let Some(dict)=row.as_dictionary(){
            let original=dict.get("replace").and_then(plist::Value::as_string).map(str::trim);
            let expansion=dict.get("with").and_then(plist::Value::as_string);
            if let (Some(from),Some(to))=(original,expansion){
                if !from.is_empty() && !to.is_empty() && from!=to {
                    output.push(json!({"from":from,"to":to,"enabled":true,"id":uuid::Uuid::new_v4().to_string()}));
                }
            }
        }
    }
    if output.is_empty(){return Err("没有找到可导入的替换规则".into());}
    Ok(output)
}

#[test]
fn phone_import_apple_plist(){
    let data=br#"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><array><dict><key>replace</key><string>omw</string><key>with</key><string>On my way!</string></dict></array></plist>"#;
    let list=apple_replacements(data.to_vec()).unwrap();
    assert_eq!(list[0]["to"],"On my way!");
    assert!(apple_replacements(b"not plist".to_vec()).is_err());
}

#[test]
#[ignore = "requires installed FunASR Nano model"]
fn phone_voice_fixture() {
    crate::models::gguf_asr::init_backends();
    let db = Storage::new(":memory:".into()).unwrap();
    db.set("localAsr.modelId",&json!("funasr-nano-2512-gguf")).unwrap();
    let wav=include_bytes!("../resources/test_zh.wav");
    let start=wav.windows(4).position(|w|w==b"data").unwrap()+8;
    let request=json!({"version":1,"op":"voice","audio":STANDARD.encode(&wav[start..])});
    let result=exchange(&db,&request,||{}).unwrap();
    println!("synthetic fixture: {}", result["text"]);
    assert!(result["text"].as_str().unwrap().contains("语音输入"));
    assert_eq!(db.history_count(None,false),0);
    crate::models::gguf_asr::unload();
}

#[test]
fn phone_history_many_pages(){
    let db=Storage::new(":memory:".into()).unwrap();
    for i in 0..215 {db.history_add(&json!({"id":format!("mac-{}",i),"timestamp":i,"asrText":"测试"})).unwrap();}
    let mut cursor=0;
    let mut seen=std::collections::HashSet::new();
    loop {
        let result=exchange(&db,&json!({"version":1,"op":"sync","cursor":cursor,"items":[],"personal":[]}),||{}).unwrap();
        for item in result["items"].as_array().unwrap(){
            assert!(seen.insert(item["id"].to_string()));
            cursor=item["seq"].as_i64().unwrap();
        }
        if result["more"]!=true {break;}
    }
    assert_eq!(seen.len(),215);
}
