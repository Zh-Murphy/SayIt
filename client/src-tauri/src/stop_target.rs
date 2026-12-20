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
    field:Option<AxElement>,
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

// Ordinary Paste is a window command. A text range, when exposed, also
// protects the original selection. Opaque controls often rebuild AX nodes.
pub fn remember(pid:i32, app:&AxElement, field:Option<AxElement>, selection:Option<CFRange>)->Option<u64>{
    if pid<=0 || permissions::secure_input_enabled() || field.as_ref().is_some_and(secure){return None}
    let window=app.attr_element("AXFocusedWindow")
        .or_else(||field.as_ref()?.attr_element("AXWindow"));
    if window.is_none() && field.is_none(){return None}
    let id=NEXT.fetch_add(1,Ordering::Relaxed);
    LAST.with(|cell|cell.replace(Some(Pin{id,born:Instant::now(),pid,field,window,selection})));
    Some(id)
}
fn matches_target(window:Option<bool>,field:Option<bool>,range:Option<bool>,blocked:bool)->bool{
    if blocked || window==Some(false) {return false}
    if let Some(unchanged)=range {return unchanged && field==Some(true)}
    window==Some(true) || field==Some(true)
}
pub fn valid(id:u64,pid:i32)->bool{
    LAST.with(|cell|{
        let saved=cell.borrow();
        let Some(pin)=saved.as_ref() else{return false};
        if pin.id!=id || pin.pid!=pid || pin.born.elapsed()>Duration::from_secs(180){return false}
        let Some(app)=AxElement::application(pid) else{return false};
        app.set_timeout(0.06);
        let field=app.attr_element("AXFocusedUIElement");
        if let Some(f)=&field {f.set_timeout(0.06)}
        let window=pin.window.as_ref().map(|w|app.attr_element("AXFocusedWindow")
            .or_else(||field.as_ref()?.attr_element("AXWindow")).is_some_and(|now|same(w,&now)));
        let control=pin.field.as_ref().map(|old|field.as_ref().is_some_and(|now|same(old,now)));
        let range=pin.selection.map(|old|field.as_ref().and_then(|f|f.attr_range("AXSelectedTextRange"))==Some(old));
        matches_target(window,control,range,permissions::secure_input_enabled() || field.as_ref().is_some_and(secure))
    })
}
#[test]
fn paste_window_cases(){
    assert!(matches_target(Some(true),None,None,false)); // canvas
    assert!(matches_target(Some(true),Some(false),None,false)); // rebuilt web view
    assert!(matches_target(None,Some(true),Some(true),false)); // rename
    assert!(!matches_target(Some(false),Some(true),None,false));
    assert!(!matches_target(Some(true),Some(true),Some(false),false));
    assert!(!matches_target(Some(true),Some(false),Some(true),false));
    assert!(!matches_target(Some(true),None,None,true));
    assert!(!matches_target(None,None,None,false));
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
