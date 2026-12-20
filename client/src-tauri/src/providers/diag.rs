pub fn log(_: &str, _: &str, _: &str) {}
pub fn fail(_: &str, _: &str, msg: String) -> String { msg }
pub fn empty_result(_: &str, _: &str) {}
pub fn ok(_: &str, _: u64, _: usize) {}
pub fn truncate(s:&str,n:usize)->String { s.chars().take(n).collect() }
