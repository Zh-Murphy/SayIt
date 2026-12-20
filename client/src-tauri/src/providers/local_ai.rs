// Only local, explicitly configured inference. Never use remote base URLs, proxies,
// redirects, search tools or remote model tags. No prompts in errors or logs.
use super::{types::*,prompt::wrap_user_text};
use serde::{Deserialize,Serialize};
use serde_json::{Value,json};
use std::time::{Duration,Instant};

fn endpoint(c:&AiProviderConfig) -> Result<String,String> {
    let url=reqwest::Url::parse(&c.api_url).map_err(|_|"需要本机 HTTP 地址")?;
    if url.scheme()!="http" || !matches!(url.host_str(),Some("localhost"|"127.0.0.1"))
        || !url.username().is_empty() || url.password().is_some() || url.query().is_some() || url.fragment().is_some()
        || !matches!(url.path().trim_end_matches('/'),""|"/v1"|"/api")
        || !matches!(c.provider.as_str(),"ollama"|"openai_compat") {
        return Err("仅可连接本机 AI 服务".into());
    }
    if c.model.trim().is_empty() || c.model.to_lowercase().contains("cloud") {
        return Err("请选择已下载的本地模型".into())
    }
    let port=url.port_or_known_default().ok_or("缺少端口")?;
    if port==11434 && c.provider!="ollama" {return Err("请使用 Ollama 模式".into())}
    Ok(format!("http://127.0.0.1:{port}"))
}

async fn generate(c:&AiProviderConfig, system:&str, input:&str) -> Result<AiResult,String>{
    let base=endpoint(c)?;
    let client=reqwest::Client::builder().no_proxy().redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(90)).build().map_err(|_|"无法初始化本地连接")?;
    let start=Instant::now();
    let ollama=c.provider=="ollama";
    let messages=json!([{"role":"system","content":system},{"role":"user","content":input}]);
    let mut body=json!({"model":c.model,"messages":messages,"stream":false});
    let req=if ollama {
        // Require locally installed weights before submitting any text.
        let meta:Value=client.post(format!("{base}/api/show")).json(&json!({"model":c.model}))
            .send().await.map_err(|_|"无法连接本机 Ollama")?.error_for_status()
            .map_err(|_|"本机没有这个模型")?.json().await.map_err(|_|"模型信息无效")?;
        if meta.get("remote_host").is_some() || meta.get("remote_model").is_some() ||
            !meta["model_info"].as_object().is_some_and(|v|!v.is_empty()) ||
            meta["modelfile"].as_str().unwrap_or("").to_lowercase().contains("remote_host") {
            return Err("仅支持已安装的本地模型".into());
        }
        body["think"]=json!(false);
        client.post(format!("{base}/api/chat"))
    } else {
        let mut req=client.post(format!("{base}/v1/chat/completions"));
        if !c.api_key.is_empty(){req=req.bearer_auth(&c.api_key);}
        req
    };
    let response=req.json(&body).send().await.map_err(|_|"请检查本机模型服务")?;
    if !response.status().is_success(){return Err(format!("本机模型返回 {}",response.status()));}
    let data:Value=response.json().await.map_err(|_|"模型响应无效")?;
    let answer=if ollama {&data["message"]["content"]} else {&data["choices"][0]["message"]["content"]};
    let text=answer.as_str().unwrap_or("").trim();
    if text.is_empty(){return Err("本机模型未返回文字".into());}
    Ok(AiResult{text:text.to_string(),elapsed_ms:start.elapsed().as_millis() as u64})
}
#[tauri::command]
pub async fn local_polish(request:CloudPolishRequest)->Result<AiResult,String>{
    generate(&request.ai_config,request.system_prompt.as_deref().unwrap_or("整理口述，保持原意，只输出整理后的文字。"),
             &wrap_user_text(&request.text,request.text_context.as_ref())).await
}
#[derive(Deserialize)]
pub struct Question {
    ai_config:AiProviderConfig,question:String,
    #[serde(default)] system_prompt:String, #[serde(default)] selected_text:String
}
#[derive(Serialize)]
pub struct Answer {text:String,elapsed_ms:u64,sources:Vec<String>,search:String,search_issue:String}
#[tauri::command]
pub async fn ai_ask(request:Question)->Result<Answer,String>{
    let input=if request.selected_text.is_empty(){request.question}
        else {format!("{}\n\n{}",request.question,request.selected_text)};
    let a=generate(&request.ai_config,&request.system_prompt,&input).await?;
    Ok(Answer{text:a.text,elapsed_ms:a.elapsed_ms,sources:vec![],search:"none".into(),search_issue:String::new()})
}
#[tauri::command]
pub async fn test_ai_connection(config:AiProviderConfig)->Result<TestResult,String>{
    let a=generate(&config,"Reply with OK.","Test").await?;
    Ok(TestResult{ok:true,message:"OK".into(),elapsed_ms:a.elapsed_ms,detail:a.text})
}
#[tauri::command]
pub fn ai_builtin_search_support(config:AiProviderConfig)->String {let _=config;String::new()}

#[cfg(test)]
mod tests{
    use super::*;
    #[test] fn local_endpoint_only(){
        let mut cfg:AiProviderConfig=serde_json::from_value(json!({"provider":"ollama","model":"qwen3","api_url":"http://localhost:11434"})).unwrap();
        assert_eq!(endpoint(&cfg).unwrap(),"http://127.0.0.1:11434");
        for url in ["http://localhost.example:11434","https://example.org","http://127.0.0.1@elsewhere.local","http://localhost/redirect","http://127.0.0.1:11434/?x=1"]{
            cfg.api_url=url.into(); assert!(endpoint(&cfg).is_err());
        }
        cfg.api_url="http://127.0.0.1:11434".into();
        cfg.model="large:cloud".into();assert!(endpoint(&cfg).is_err());
    }
}
