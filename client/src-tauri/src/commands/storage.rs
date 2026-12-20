use serde_json::Value;
use tauri::State;
use crate::storage::Storage;

#[tauri::command]
pub fn store_get(key: String, storage: State<Storage>) -> Result<Value, String> {
    Ok(storage.get(&key, None))
}

#[tauri::command]
pub fn store_set(key: String, value: Value, storage: State<Storage>) -> Result<(), String> {
    if matches!(key.as_str(), "feedbackQueue"|"deviceId"|"clientDeviceId"|"workMode"|"autoCheckUpdate"|"pendingUpdate"|"backendBaseUrl"|"ask.searchMode"|"ask.searchApiKey") ||
        ["webdav.", "cloudAsr.", "server."].iter().any(|p| key.starts_with(p)) { return Ok(()); }
    storage.set(&key, &value).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn store_delete(key: String, storage: State<Storage>) -> Result<(), String> {
    storage.delete(&key).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn history_list(query: Option<Value>, storage: State<Storage>) -> Result<Vec<Value>, String> {
    let (keyword, favorite_only, limit, offset) = parse_history_query(&query);
    Ok(storage.history_list(keyword.as_deref(), favorite_only, limit, offset))
}

#[tauri::command]
pub fn history_count(query: Option<Value>, storage: State<Storage>) -> Result<i64, String> {
    let (keyword, favorite_only, _, _) = parse_history_query(&query);
    Ok(storage.history_count(keyword.as_deref(), favorite_only))
}

#[tauri::command]
pub fn history_add(record: Value, storage: State<Storage>) -> Result<(), String> {
    storage.history_add(&record).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn history_update(id: String, patch: Value, storage: State<Storage>) -> Result<(), String> {
    storage.history_update(&id, &patch).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn history_delete(id: String, storage: State<Storage>) -> Result<(), String> {
    storage.history_delete(&id).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn history_set_favorite(id: String, favorite: bool, storage: State<Storage>) -> Result<(), String> {
    storage.history_set_favorite(&id, favorite).map_err(|e| e.to_string())
}

fn parse_history_query(query: &Option<Value>) -> (Option<String>, bool, Option<i64>, Option<i64>) {
    match query {
        Some(v) => {
            let keyword = v.get("keyword").and_then(|k| k.as_str()).map(|s| s.to_string());
            let favorite_only = v.get("favoriteOnly").and_then(|f| f.as_bool()).unwrap_or(false);
            let limit = v.get("limit").and_then(|l| l.as_i64());
            let offset = v.get("offset").and_then(|o| o.as_i64());
            (keyword, favorite_only, limit, offset)
        }
        None => (None, false, None, None),
    }
}

// Imported text is kept separate from dictation history. No paths or audio blobs.
fn corpus(db:&rusqlite::Connection)->rusqlite::Result<()> {
    db.execute_batch("CREATE TABLE IF NOT EXISTS local_corpus (
      id INTEGER PRIMARY KEY, original TEXT NOT NULL, corrected TEXT NOT NULL,
      occurrence INTEGER NOT NULL, UNIQUE(original,corrected,occurrence))")
}

#[derive(serde::Deserialize)]
pub struct Example {pub original:String, pub corrected:String,pub occurrence:i64}
fn insert_examples(db:&mut rusqlite::Connection, rows:Vec<Example>)->rusqlite::Result<usize>{
    corpus(db)?;
    let tx=db.transaction()?;
    let mut added=0;
    {
        let mut stmt=tx.prepare("INSERT OR IGNORE INTO local_corpus(original,corrected,occurrence) VALUES(?1,?2,?3)")?;
        for row in rows {
            if !row.original.trim().is_empty() && row.occurrence>0 {
                added+=stmt.execute(rusqlite::params![row.original.trim(),row.corrected.trim(),row.occurrence])?;
            }
        }
    }
    tx.commit()?;
    Ok(added)
}
#[tauri::command]
pub fn learning_import(rows: Vec<Example>, storage: State<Storage>) -> Result<usize,String>{
    let mut db=storage.db.lock().map_err(|_|"busy")?;
    insert_examples(&mut db,rows).map_err(|e|e.to_string())
}
#[tauri::command]
pub fn learning_clear_imports(storage: State<Storage>) -> Result<usize,String>{
    let db=storage.db.lock().map_err(|_|"busy")?;
    corpus(&db).and_then(|_|db.execute("DELETE FROM local_corpus",[])).map_err(|e|e.to_string())
}
fn page(db:&rusqlite::Connection, imported:bool, cursor:Option<i64>)->rusqlite::Result<Vec<Value>>{
    // Stable keyset pagination. Never send app metadata, audio or other keys to the analyser.
    let sql=if imported {
        corpus(db)?;
        "SELECT id,original,corrected FROM local_corpus WHERE id < ?1 ORDER BY id DESC LIMIT 100"
    } else {
        "SELECT list_order,coalesce(json_extract(raw_json,'$.asrText'),''),
           coalesce(nullif(json_extract(raw_json,'$.asrCorrectedText'),''),
             case when json_extract(raw_json,'$.manualEditedAt')>0 then json_extract(raw_json,'$.llmText') end,'')
         FROM history_records WHERE list_order > ?1 AND is_empty=0 ORDER BY list_order ASC LIMIT 100"
    };
    let mut stmt=db.prepare(sql)?;
    let rows=stmt.query_map([cursor.unwrap_or(if imported{i64::MAX}else{i64::MIN})],|r|{
        Ok(serde_json::json!({"cursor":r.get::<_,i64>(0)?,"asrText":r.get::<_,String>(1)?,"asrCorrectedText":r.get::<_,String>(2)?}))
    })?;
    rows.collect()
}
#[tauri::command]
pub fn learning_page(imported:bool,cursor:Option<i64>,storage:State<Storage>)->Result<Vec<Value>,String>{
    let db=storage.db.lock().map_err(|_|"busy")?;
    page(&db,imported,cursor).map_err(|e|e.to_string())
}
#[test]
fn learning_full_pages(){
    let mut db=rusqlite::Connection::open_in_memory().unwrap();
    db.execute_batch("CREATE TABLE history_records(list_order INTEGER PRIMARY KEY,raw_json TEXT,is_empty INTEGER);
        WITH RECURSIVE seq(x) AS (VALUES(1) UNION ALL SELECT x+1 FROM seq WHERE x<1123)
        INSERT INTO history_records SELECT -x,'{\"asrText\":\"测试\",\"audioFilePath\":\"private\",\"manualEditedAt\":1,\"llmText\":\"改词\"}',0 FROM seq;").unwrap();
    let make=|| (1..=607).map(|occurrence| Example{original:"示例".into(),corrected:"测试".into(),occurrence}).collect();
    assert_eq!(insert_examples(&mut db,make()).unwrap(),607);
    assert_eq!(insert_examples(&mut db,make()).unwrap(),0);
    for (imp,want) in [(false,1123),(true,607)] {
        let (mut cursor,mut got)=(None,0);
        loop{
            let batch=page(&db,imp,cursor).unwrap();
            if batch.is_empty(){break}
            assert!(!batch[0].to_string().contains("private"));
            if !imp {assert_eq!(batch[0]["asrCorrectedText"],"改词");}
            got+=batch.len();
            cursor=batch.last().unwrap()["cursor"].as_i64();
        }
        assert_eq!(got,want);
    }
    db.execute("DELETE FROM local_corpus",[]).unwrap();
    assert!(page(&db,true,None).unwrap().is_empty());
    assert!(!page(&db,false,None).unwrap().is_empty());
}
