use super::Storage;
use rusqlite::{params, Connection};
use serde_json::{Value, json};

// Every ID has one current change number. Tombstones keep deleted entries
// from reappearing when the phone retries an unacknowledged upload.
fn prepare(db: &Connection) -> rusqlite::Result<()> {
    db.execute_batch("
    CREATE TABLE IF NOT EXISTS phone_changes(seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE);
    CREATE TRIGGER IF NOT EXISTS phone_insert AFTER INSERT ON history_records BEGIN
        DELETE FROM phone_changes WHERE id = NEW.id;
        INSERT INTO phone_changes(id) VALUES (NEW.id);
    END;
    CREATE TRIGGER IF NOT EXISTS phone_edit AFTER UPDATE OF raw_json ON history_records BEGIN
        DELETE FROM phone_changes WHERE id = NEW.id;
        INSERT INTO phone_changes(id) VALUES (NEW.id);
    END;
    CREATE TRIGGER IF NOT EXISTS phone_delete AFTER DELETE ON history_records BEGIN
        DELETE FROM phone_changes WHERE id = OLD.id;
        INSERT INTO phone_changes(id) VALUES (OLD.id);
    END;")?;
    if !db.query_row("SELECT EXISTS(SELECT 1 FROM phone_changes)",[],|r|r.get::<_,bool>(0))? {
        db.execute("INSERT INTO phone_changes(id) SELECT id FROM history_records ORDER BY list_order",[])?;
    }
    Ok(())
}
impl Storage {
    pub(crate) fn phone_exchange(&self, cursor: i64, incoming: &[Value]) -> rusqlite::Result<(Vec<Value>,usize)> {
        let mut db = self.conn();
        let tx = db.transaction()?;
        prepare(&tx)?;
        let mut added = 0;
        for item in incoming {
            let id = item["id"].as_str().unwrap_or_default();
            if !id.strip_prefix("ios-").is_some_and(|s| uuid::Uuid::parse_str(s).is_ok()) {
                return Err(rusqlite::Error::InvalidQuery);
            }
            let raw = item["raw"].as_str().ok_or(rusqlite::Error::InvalidQuery)?;
            let text = item["text"].as_str().ok_or(rusqlite::Error::InvalidQuery)?;
            let stamp = item["time"].as_i64().ok_or(rusqlite::Error::InvalidQuery)?;
            let secs = item["seconds"].as_f64().unwrap_or_default().clamp(0.,86400.);
            if tx.query_row("SELECT EXISTS(SELECT 1 FROM phone_changes WHERE id=?1)",[id],|r|r.get::<_,bool>(0))? {continue;}
            let count=text.chars().count() as i64;
            let value=json!({"id":id,"asrText":raw,"llmText":text,"timestamp":stamp,
                "asrMs":0,"llmMs":0,"charCount":count,"durationSec":secs,"appName":"SayIt · iPhone",
                "appId":"local.sayit.iphone","isEmpty":text.is_empty(),"favorite":false});
            tx.execute("INSERT INTO history_records(id,list_order,timestamp,char_count,duration_sec,is_empty,app_id,app_name,raw_json)
              VALUES (?1,(SELECT COALESCE(MIN(list_order),0)-1 FROM history_records),?2,?3,?4,?5,'local.sayit.iphone','SayIt · iPhone',?6)",
                params![id,stamp,count,secs,text.is_empty(),value.to_string()])?;
            self.update_stats_delta(&tx,count,secs,1);
            added+=1;
        }
        let mut entries=Vec::new();
        {
            let mut stmt=tx.prepare("SELECT p.seq,p.id,h.timestamp,h.duration_sec,h.raw_json FROM phone_changes p
                LEFT JOIN history_records h ON h.id=p.id WHERE p.seq>?1 ORDER BY p.seq LIMIT 100")?;
            let mut query=stmt.query([cursor])?;
            while let Some(row)=query.next()? {
                let seq:i64=row.get(0)?;
                let id:String=row.get(1)?;
                if let Some(raw)=row.get::<_,Option<String>>(4)? {
                    let v:Value=serde_json::from_str(&raw).unwrap_or_default();
                    let original=v["asrText"].as_str().unwrap_or_default();
                    let text=v["llmText"].as_str().filter(|s|!s.is_empty()).or(v["asrCorrectedText"].as_str().filter(|s|!s.is_empty())).unwrap_or(original);
                    entries.push(json!({"seq":seq,"id":id,"time":row.get::<_,i64>(2)?,
                      "seconds":row.get::<_,f64>(3)?,"raw":original,"text":text}));
                } else {entries.push(json!({"seq":seq,"id":id,"deleted":true}));}
            }
        }
        tx.commit()?;
        Ok((entries,added))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn phone_history_retry_edit_delete_and_private_fields(){
        let db=Storage::new(":memory:".into()).unwrap();
        db.history_add(&json!({"id":"mac","timestamp":1,"asrText":"原文","audioFilePath":"secret","context":"private"})).unwrap();
        let items=[json!({"id":format!("ios-{}",uuid::Uuid::new_v4()),"raw":"语音","text":"语音。","time":100})];
        let (first,n)=db.phone_exchange(0,&items).unwrap();
        assert_eq!((first.len(),n),(2,1));
        assert!(!format!("{first:?}").contains("secret"));
        assert!(!format!("{first:?}").contains("private"));
        let cursor=first[1]["seq"].as_i64().unwrap();
        assert_eq!(db.phone_exchange(cursor,&items).unwrap(),(vec![],0));
        db.history_update("mac",&json!({"llmText":"改过"})).unwrap();
        db.history_delete(items[0]["id"].as_str().unwrap()).unwrap();
        let (changes,added)=db.phone_exchange(cursor,&items).unwrap();
        assert_eq!(added,0);
        assert_eq!(changes[0]["text"],"改过");
        assert_eq!(changes[1]["deleted"],true);
        assert_eq!(db.history_count(None,false),1);
    }
    #[test] fn phone_bad_batch_rolls_back(){
        let db=Storage::new(":memory:".into()).unwrap();
        let items=[json!({"id":format!("ios-{}",uuid::Uuid::new_v4()),"raw":"原","text":"文","time":1}),json!({"id":"bad"})];
        assert!(db.phone_exchange(0,&items).is_err());
        assert_eq!(db.history_count(None,false),0);
    }
}
