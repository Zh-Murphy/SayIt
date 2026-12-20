// One short-lived lease on a verified dictation range. No keyboard hook, AXValue,
// clipboard reads, window titles or text from the rest of the document.
use crate::platform::macos::{ax::{self,AxElement},ffi::{Boolean,CFRange,CFTypeRef}};
use crate::storage::Storage;
use tauri::{AppHandle,Manager,Emitter};
use std::{sync::{mpsc,OnceLock},time::{Duration,Instant}};
const TTL:Duration=Duration::from_secs(90);
const QUIET:Duration=Duration::from_millis(1200);
const LIMIT:usize=8192;
const POLL:Duration=Duration::from_millis(105);
extern "C" {fn CFEqual(a:CFTypeRef,b:CFTypeRef)->Boolean;}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
struct Pos{at:usize,len:usize,total:usize}
impl Pos{fn end(self)->usize{self.at+self.len}}
struct Field{el:AxElement,pid:i32}
impl Field{
 fn current()->Option<Self>{
    if crate::platform::macos::permissions::secure_input_enabled(){return None}
    let sys=AxElement::system_wide()?;
    sys.set_timeout(0.045);
    let el=sys.attr_element("AXFocusedUIElement").or_else(||{
      let app=sys.attr_element("AXFocusedApplication")?;
      app.set_timeout(0.045);
      app.attr_element("AXFocusedUIElement")
    })?;
    el.set_timeout(0.045);
    let pid=el.pid()?;
    if pid==std::process::id() as i32{return None}
    Some(Self{el,pid})
 }
 fn same(&self,other:&Self)->bool{
   self.pid==other.pid && unsafe{CFEqual(self.el.as_ptr(),other.el.as_ptr())!=0}
 }
 fn pos(&self)->Option<Pos>{
   let role=self.el.attr_string("AXRole")?;
   if !matches!(role.as_str(),"AXTextArea"|"AXTextField"|"AXComboBox"|"AXSearchField"){return None}
   let sub=self.el.attr_string("AXSubrole").unwrap_or_default().to_lowercase();
   if sub.contains("secure")||sub.contains("password")||self.el.attr_bool("AXProtectedContent")==Some(true)||self.el.attr_bool("AXEnabled")==Some(false){return None}
   let sel=self.el.attr_range("AXSelectedTextRange")?;
   let total=usize::try_from(self.el.attr_i64("AXNumberOfCharacters")?).ok()?;
   let at=usize::try_from(sel.location).ok()?;
   let len=usize::try_from(sel.length).ok()?;
   (total<=i32::MAX as usize && at.checked_add(len)?<=total).then_some(Pos{at,len,total})
 }
 fn range(&self,at:usize,n:usize)->Option<String>{
   if n==0{return Some(String::new())}
   if n>LIMIT{return None}
   let s=self.el.string_for_range(CFRange{location:at as isize,length:n as isize})?;
   (s.encode_utf16().count()==n).then_some(s)
 }
}
fn shape(input:&str,editing:bool)->String{
 if !editing||input.contains(['\r','\n'])||input.split_whitespace().count()>6||input.chars().count()>32{return input.into()}
 let punct=|c:char|"。！？；，、：,.!?;:…".contains(c);
 let core=input.trim_matches(punct);
 if core.is_empty()||core.chars().filter(|c|!c.is_ascii()).count()>14||input.starts_with("..."){return input.into()}
 // Keep filename extensions, fractional numbers, acronyms and URLs intact.
 if input.starts_with('.')||input.contains("://")||input.ends_with("...")||input.ends_with('.')&&input.matches('.').count()>1&&input.chars().filter(|x|x.is_ascii_alphabetic()).all(|x|x.is_uppercase()){return input.into()}
 if core.chars().count()<=8 && core.chars().all(|c|matches!(c,'\u{3400}'..='\u{9fff}'|'，'|'、'|'。'|'！'|'？'|','|'!')) {
    return core.chars().filter(|c| !punct(*c)).collect()
 }
 core.into()
}
#[derive(Clone,Debug)]
struct Span{start:usize,outside:usize,base:Vec<u16>,now:Vec<u16>,cursor:Pos,cut:Option<(usize,usize)>,last:Instant,method:&'static str}
impl Span{
 fn new(pos:Pos,text:&str)->Self{
  let now:Vec<_>=text.encode_utf16().collect();
  Self{start:pos.at,outside:pos.total-pos.len,cursor:Pos{at:pos.at+now.len(),len:0,total:pos.total-pos.len+now.len()},base:now.clone(),now,cut:None,last:Instant::now(),method:"keyboard"}
 }
 fn inside(&self,p:Pos)->bool{p.at>=self.start && p.end()<=self.start+self.now.len() && p.total==self.outside+self.now.len()}
 fn deleted(&self,p:Pos)->bool{self.cut.is_some_and(|(a,b)|p.len==0&&p.at==self.start+a && self.base.len()-(b-a)==self.now.len())}
 fn observe(&mut self,p:Pos,now:Vec<u16>,voice:bool)->bool{
  if now.len()+self.outside!=p.total||p.at<self.start||p.end()>self.start+now.len(){return false}
  if now==self.now{
   self.cursor=p;
   if self.cut.is_some() && now==self.base {self.cut=None}
   return true
  }
  if p.len!=0||now.len()>LIMIT{return false}
  let end=p.at-self.start;
  let prev=self.cursor;
  let (mut a,mut b)=if let Some(c)=self.cut{c}
    else if prev.len>0{(prev.at-self.start,prev.end()-self.start)}
    else{
     // A caret move alone or ordinary typing at the edge is never evidence.
     if now.len()>=self.base.len(){return false}
     let old=prev.at-self.start;
     let lost=self.base.len()-now.len();
     if end+lost==old{(end,old)}else if end==old{(old,old+lost)}else{return false}
    };
  // Continued backspacing through an originally unselected word.
  if end<a && now.len()<self.now.len() && self.now.len()-now.len()==a-end{a=end}
  if end==a && self.cut.is_some() && now.len()+b-a<self.base.len(){b=self.base.len()-now.len()+a}
  if b<=a||b>self.base.len()||b-a>32||end<a||end-a>32||self.base[..a]!=now[..a]||self.base[b..]!=now[end..]{return false}
  if self.cut.is_none(){self.method=if prev.len>0{"keyboard"}else{"retype"}}
  if voice{self.method="voice"}
  self.cut=(now!=self.base).then_some((a,b));
  self.now=now;self.cursor=p;self.last=Instant::now();
  true
 }
 fn pair(&self)->Option<(String,String)>{
  let (mut a,mut b)=self.cut?;
  let mut end=self.now.len().checked_sub(self.base.len()-b)?;
  if end<=a{return None}
  // A single changed Han character needs adjacent dictated context.
  if (b-a==1||end-a==1)&&a>0&&han(self.base[a-1]){a-=1}
  if (b-a==1||end-a==1)&&b<self.base.len()&&han(self.base[b]){b+=1;end+=1}
  let from=String::from_utf16(&self.base[a..b]).ok()?;
  let to=String::from_utf16(&self.now[a..end]).ok()?;
  if !word(&from)||!word(&to)||from==to{return None}
  Some((from,to))
 }
 fn accept(&mut self){self.base.clone_from(&self.now);self.cut=None;}
}
fn han(v:u16)->bool{(0x3400..=0x9fff).contains(&v)}
fn word(s:&str)->bool{
 let n=s.chars().count();
 (2..=20).contains(&n)&&s.trim()==s && s.chars().all(|c|c.is_alphabetic()||c==' ')&&s.split_whitespace().count()<=3
}
fn allowed(app:&AppHandle)->bool{
 let db=app.state::<Storage>();
 db.get("historyEnabled",None)==true && db.get("localAsr.editLearning",None)!=false
 && db.get("localAsr.learningPrefs",None)["enabled"]!=false
}
struct Watch{field:Field,span:Span,born:Instant,tag:u64,app:AppHandle}
impl Watch{
 fn emit(&mut self){
  if let Some((from,to))=self.span.pair(){
   if allowed(&self.app){
    let _=self.app.emit_to("main","sayit-local-correction",serde_json::json!({"from":from,"to":to,"method":self.span.method,"run":self.tag.to_string()}));
   }
  }
  self.span.accept();
 }
 fn poll(&mut self)->Option<()>{
  if self.born.elapsed()>TTL||!allowed(&self.app){return None}
  let field=Field::current()?;
  if !self.field.same(&field){return None}
  let p=field.pos()?;
  let s=&mut self.span;
  if p.at<s.start||p.end()>s.start+p.total.checked_sub(s.outside)?{return None}
  if p.len>32{return None}
  let dirty=s.cut.is_some();
  let stable=dirty&&s.last.elapsed()>=QUIET&&!s.deleted(s.cursor);
  let change=p.total!=s.cursor.total || (s.cursor.len!=0&&p.len==0);
  if change||stable{
    let size=p.total.checked_sub(s.outside)?;
    if size.abs_diff(s.base.len())>32{return None}
    if s.cut.is_none()&&s.cursor.len==0&&size>s.base.len(){return None}
    let text=field.range(s.start,size)?;
    if field.pos()?!=p{return None}
    let units:Vec<_>=text.encode_utf16().collect();
    if stable&&units==s.now{self.emit();self.span.cursor=p;return Some(())}
    if !s.observe(p,units,false){return None}
  }else{
   if dirty&&s.deleted(s.cursor)&&p!=s.cursor{return None}
   s.cursor=p;
  }
  Some(())
 }
}
struct Request{app:AppHandle,pid:i32,text:String,ready:mpsc::SyncSender<String>,done:mpsc::Receiver<bool>}
fn prepare(r:Request,mut prev:Option<Watch>)->Option<Watch>{
 let field=Field::current()?;
 if field.pid!=r.pid{return None}
 let p=field.pos()?;
 let learn=allowed(&r.app);
 if !learn||!prev.as_ref().is_some_and(|w|w.born.elapsed()<TTL&&w.field.same(&field)&&w.span.inside(p)){prev=None}
 let removed=prev.as_ref().is_some_and(|w|w.span.deleted(p));
 let mid=p.len==0 && p.at<p.total && !matches!(field.range(p.at,1).as_deref(),Some("\n"|"\r"));
 let input=shape(&r.text,p.len>0||mid||removed);
 let n=input.encode_utf16().count();
 let old=prev.filter(|w|(p.len>0||removed)&&w.span.now.len()<=LIMIT&&field.range(w.span.start,w.span.now.len()).is_some_and(|s|s.encode_utf16().eq(w.span.now.iter().copied())));
 r.ready.send(input.clone()).ok()?;
 if !r.done.recv_timeout(Duration::from_secs(3)).ok()?||!learn||n==0||n>LIMIT{return None}
 let mut span=Span::new(p,&input);
 // A successful Cmd-V event alone is insufficient. Verify the exact bytes and caret.
 for _ in 0..10{
  std::thread::sleep(Duration::from_millis(42));
  if !field.same(&Field::current()?){return None}
  let after=field.pos()?;
  if after==p && after!=span.cursor{continue}
  if after!=span.cursor||field.range(p.at,n)?!=input{return None}
  let tag=chrono::Utc::now().timestamp_micros() as u64;
  if let Some(mut w)=old{
    w.span.cursor=p;
    let size=after.total.checked_sub(w.span.outside)?;
    let now=field.range(w.span.start,size)?;
    if w.span.observe(after,now.encode_utf16().collect(),true){
     // Allow immediate undo before counting the replacement.
     span=w.span;
     return Some(Watch{field,span,born:w.born,tag:w.tag,app:r.app})
    }
  }
  return Some(Watch{field,span,born:Instant::now(),tag,app:r.app})
 }
 None
}
static REQUESTS:OnceLock<mpsc::Sender<Request>>=OnceLock::new();
pub fn begin(app:AppHandle,pid:i32,text:&str)->Option<(String,mpsc::Sender<bool>)>{
 if pid<=0||!ax::is_trusted(){return None}
 let requests=REQUESTS.get_or_init(||{
  let (tx,rx)=mpsc::channel();
  std::thread::spawn(move||{
   let mut watch:Option<Watch>=None;
   loop{
    let msg=if let Some(w)=watch.as_mut(){match rx.recv_timeout(POLL){
     Ok(msg)=>msg,Err(mpsc::RecvTimeoutError::Timeout)=>{if w.poll().is_none(){watch=None}continue},Err(_)=>break,
    }}else{match rx.recv(){Ok(msg)=>msg,Err(_)=>break}};
    watch=prepare(msg,watch.take());
   }
  });
  tx
 });
 let (ready,rx)=mpsc::sync_channel(1);
 let (done,end)=mpsc::channel();
 requests.send(Request{app,pid,text:text.to_owned(),ready,done:end}).ok()?;
 Some((rx.recv_timeout(Duration::from_millis(160)).ok()?,done))
}

#[cfg(test)]
mod tests {
 use super::*;
 fn pos(at:usize,len:usize,total:usize)->Pos{Pos{at,len,total}}
 fn units(s:&str)->Vec<u16>{s.encode_utf16().collect()}
 fn base()->Span{Span::new(pos(3,0,5),"打开序语项目")}
 fn replace(method:&str)->Span{
   let mut s=base();
   assert!(s.observe(pos(5,2,11),s.now.clone(),false));
   assert!(s.observe(pos(7,0,11),units("打开序屿项目"),method=="voice"));
   s
 }
 #[test] fn spoken_and_keyboard_selection(){
   for method in ["voice","keyboard"]{
     let s=replace(method);
     assert_eq!(s.method,method);
     assert_eq!(s.pair(),Some(("序语".into(),"序屿".into())));
   }
 }
 #[test] fn backspace_then_retype(){
   let mut s=base();
   assert!(s.observe(pos(7,0,11),s.now.clone(),false));
   assert!(s.observe(pos(6,0,10),units("打开序项目"),false));
   assert!(s.observe(pos(5,0,9),units("打开项目"),false));
   assert!(s.deleted(s.cursor));assert_eq!(s.pair(),None);
   assert!(s.observe(pos(6,0,10),units("打开序项目"),false));
   assert!(s.observe(pos(7,0,11),units("打开序屿项目"),false));
   assert_eq!(s.method,"retype");
   assert_eq!(s.pair().unwrap().0,"序语");
 }
 #[test] fn unicode_single_char_and_forward_delete(){
   let mut s=Span::new(pos(0,0,0),"📂打开序语");
   s.cursor=pos(5,0,6);
   assert!(s.observe(pos(5,0,5),units("📂打开序"),false));
   assert!(s.observe(pos(6,0,6),units("📂打开序屿"),true));
   assert_eq!(s.pair().unwrap().1,"序屿");
 }
 #[test] fn append_and_unrelated_changes_never_count(){
   let mut s=base();
   assert!(!s.observe(pos(10,0,12),units("打开序语项目啊"),false));
   assert!(!s.inside(pos(2,1,11)));
   assert!(!s.inside(pos(8,2,11)));
   s.cursor=pos(5,2,11);
   assert!(!s.observe(pos(7,0,11),units("关闭序屿项目"),false));
   assert!(!s.observe(pos(7,0,11),units("打开序屿工程"),false));
 }
 #[test] fn undo_and_sensitive_tokens(){
   let mut s=replace("keyboard");
   assert!(s.observe(pos(7,0,11),units("打开序语项目"),false));
   assert!(s.pair().is_none());
   for value in ["123456","alice@example.org","https://abc","token_123","🧪","x","一段 文字 里面 有 空格"]{assert!(!word(value))}
 }
 #[test] fn repeated_edits_do_not_reuse_old_source(){
   let mut s=replace("voice");s.accept();
   assert_eq!(s.pair(),None);
   s.cursor=pos(5,2,11);
   assert!(s.observe(pos(8,0,12),units("打开新项目项目"),false));
   assert_eq!(s.pair().unwrap().0,"序屿");
 }
 #[test] fn midline_only(){
   for (a,b) in [("，序屿。","序屿"),("编辑！","编辑"),("序，屿。","序屿"),("2.5。","2.5"),("USB-C，","USB-C"),("你好","你好"),("U.S.","U.S."),("，","，"),("文档.txt。","文档.txt"),("这是一段很长的描述，应该保留说话时自然产生的标点。","这是一段很长的描述，应该保留说话时自然产生的标点。")]{
     assert_eq!(shape(a,true),b);
     assert_eq!(shape(a,false),a);
   }
 }
}
