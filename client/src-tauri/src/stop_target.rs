// Short-lived native destination, captured synchronously on stop, not after ASR.
// Access only through Tauri's synchronous main-webview commands on macOS.
use crate::platform::macos::{ax::AxElement,ffi::{Boolean,CFRange,CFTypeRef},permissions};
use std::{cell::RefCell,time::{Duration,Instant},sync::atomic::{AtomicU64,Ordering}};

extern "C" { fn CFEqual(a:CFTypeRef,b:CFTypeRef)->Boolean; }
static NEXT:AtomicU64=AtomicU64::new(1);
struct Pin {
    id:u64,
    born:Instant,
    pid:i32,
    field:AxElement,
    window:Option<AxElement>,
    selection:Option<CFRange>,
}
thread_local! { static LAST: RefCell<Option<Pin>> = const {RefCell::new(None)}; }

fn same(a:&AxElement,b:&AxElement)->bool {unsafe{ CFEqual(a.as_ptr(),b.as_ptr()) != 0 }}
pub fn secure(field:&AxElement)->bool {
    permissions::secure_input_enabled() || field.attr_bool("AXProtectedContent")==Some(true)
        || field.attr_string("AXSubrole").is_some_and(|v| {
            let role=v.to_ascii_lowercase();
            role.contains("password") || role.contains("secure")
        })
}

pub fn remember(pid:i32, field:AxElement, selection:Option<CFRange>)->Option<u64>{
    if secure(&field) || field.pid()!=Some(pid) {return None}
    let id=NEXT.fetch_add(1,Ordering::Relaxed);
    let window=field.attr_element("AXWindow");
    LAST.with(|cell|cell.replace(Some(Pin{id,born:Instant::now(),pid,field,window,selection})));
    Some(id)
}
pub fn valid(id:u64,pid:i32)->bool{
    LAST.with(|cell|{
        let saved=cell.borrow();
        let Some(pin)=saved.as_ref() else{return false};
        if pin.id!=id || pin.pid!=pid || pin.born.elapsed()>Duration::from_secs(180){return false}
        let Some(app)=AxElement::application(pid) else{return false};
        app.set_timeout(0.06);
        let Some(field)=app.attr_element("AXFocusedUIElement") else{return false};
        field.set_timeout(0.06);
        if !same(&field,&pin.field) || secure(&field) || field.attr_bool("AXEnabled")==Some(false){return false}
        if let Some(window)=&pin.window {
            if !field.attr_element("AXWindow").is_some_and(|w|same(window,&w)){return false}
        }
        pin.selection==field.attr_range("AXSelectedTextRange")
    })
}
// Reduce UI labels to a category here. Never pass the window title or an AX value.
fn classify(s:&str)->Option<&'static str>{
    let lower=s.to_lowercase();
    if ["画布","节点编辑","节点图","canvas","workflow editor","node editor","graph editor","infinite board","白板"].iter().any(|k|lower.contains(k)){
        Some("canvas")
    }else if ["chat input","聊天输入","message composer","chat composer","对话输入"].iter().any(|k|lower.contains(k)){
        Some("chat")
    }else if ["code editor","源代码编辑","monaco-editor","source editor"].iter().any(|k|lower.contains(k)){
        Some("code")
    }else{None}
}
pub fn hint(field:&AxElement)->Option<&'static str>{
    fn label(el:&AxElement)->Option<&'static str>{
        for name in ["AXIdentifier","AXRoleDescription","AXPlaceholderValue"]{
            if let Some(v)=el.attr_string(name).and_then(|s|classify(&s)){return Some(v)}
        }
        None
    }
    if let Some(v)=label(field){return Some(v)}
    let mut parent=field.attr_element("AXParent");
    for _ in 0..4 {
        let Some(node)=parent else{break};
        node.set_timeout(0.025);
        if let Some(v)=label(&node){return Some(v)}
        parent=node.attr_element("AXParent");
    }
    let window=field.attr_element("AXWindow")?;
    window.set_timeout(0.035);
    window.attr_string("AXTitle").and_then(|s| classify(&s))
}
#[cfg(test)] mod tests {
    use super::*;
    #[test] fn categories_only(){
        assert_eq!(classify("drawing Canvas 1"),Some("canvas"));
        assert_eq!(classify("节点编辑器"),Some("canvas"));
        assert_eq!(classify("Chat Composer"),Some("chat"));
        assert_eq!(classify("code editor"),Some("code"));
        assert_eq!(classify("unspecified"),None);
    }
}
