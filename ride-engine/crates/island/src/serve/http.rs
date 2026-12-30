//! Just enough HTTP/1.1 for a page on the same Mac: one request per connection, bodies by Content-Length, answers
//! closed after sending, so a streamed body needs no chunking.
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Component, Path, PathBuf};

pub struct Request {
    pub method: String,
    pub path: String,
    pub query: Vec<(String, String)>,
    pub body: Vec<u8>,
}

impl Request {
    pub fn get(path: &str) -> Request {
        let (path, query) = split_query(path);
        Request { method: "GET".into(), path, query, body: vec![] }
    }
    pub fn post(path: &str, body: &str) -> Request {
        Request { method: "POST".into(), path: path.into(), query: vec![], body: body.as_bytes().to_vec() }
    }
    pub fn param(&self, key: &str) -> Option<&str> {
        self.query.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str())
    }
}

pub type Writer = Box<dyn FnOnce(&mut dyn Write) -> std::io::Result<()> + Send>;

pub enum Body {
    Bytes(Vec<u8>),
    /// Written as it's made: the world's tiles go out level by level.
    Stream(Writer),
}

pub struct Response {
    pub status: u16,
    pub content_type: &'static str,
    pub headers: Vec<(String, String)>,
    pub body: Body,
}

impl Response {
    pub fn bytes(content_type: &'static str, bytes: Vec<u8>) -> Response {
        Response { status: 200, content_type, headers: vec![], body: Body::Bytes(bytes) }
    }
    pub fn json(text: String) -> Response {
        Response::bytes("application/json", text.into_bytes())
    }
    pub fn error(status: u16, message: &str) -> Response {
        let text = serde_json::json!({ "ok": false, "error": message }).to_string();
        Response { status, ..Response::json(text) }
    }
    pub fn stream(content_type: &'static str, write: impl FnOnce(&mut dyn Write) -> std::io::Result<()> + Send + 'static) -> Response {
        Response { status: 200, content_type, headers: vec![], body: Body::Stream(Box::new(write)) }
    }
    pub fn header(mut self, key: &str, value: String) -> Response {
        self.headers.push((key.into(), value));
        self
    }

    /// The whole body, streamed ones included (for tests).
    pub fn into_bytes(self) -> Vec<u8> {
        match self.body {
            Body::Bytes(b) => b,
            Body::Stream(write) => {
                let mut out = Vec::new();
                let _ = write(&mut out);
                out
            }
        }
    }
}

fn split_query(target: &str) -> (String, Vec<(String, String)>) {
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    let pairs = query
        .split('&')
        .filter(|p| !p.is_empty())
        .map(|p| {
            let (k, v) = p.split_once('=').unwrap_or((p, ""));
            (decode(k), decode(v))
        })
        .collect();
    (decode(path), pairs)
}

/// Percent-decoding, with `+` as a space as forms send it.
pub fn decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => out.push(b' '),
            b'%' if i + 2 < bytes.len() => {
                match u8::from_str_radix(std::str::from_utf8(&bytes[i + 1..i + 3]).unwrap_or("zz"), 16) {
                    Ok(b) => {
                        out.push(b);
                        i += 2;
                    }
                    Err(_) => out.push(b'%'),
                }
            }
            b => out.push(b),
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub fn read_request(stream: &mut impl Read) -> Option<Request> {
    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    reader.read_line(&mut line).ok()?;
    let mut parts = line.split_whitespace();
    let (method, target) = (parts.next()?.to_string(), parts.next()?.to_string());
    let mut length = 0usize;
    loop {
        let mut header = String::new();
        if reader.read_line(&mut header).ok()? == 0 || header.trim().is_empty() {
            break;
        }
        if let Some((k, v)) = header.split_once(':')
            && k.trim().eq_ignore_ascii_case("content-length")
        {
            length = v.trim().parse().ok()?;
        }
    }
    let mut body = vec![0; length.min(64 << 20)];
    reader.read_exact(&mut body).ok()?;
    let (path, query) = split_query(&target);
    Some(Request { method, path, query, body })
}

pub fn write_response(stream: &mut impl Write, response: Response) -> std::io::Result<()> {
    let reason = match response.status {
        200 => "OK",
        400 => "Bad Request",
        403 => "Forbidden",
        404 => "Not Found",
        _ => "Error",
    };
    let mut head = format!("HTTP/1.1 {} {reason}\r\nContent-Type: {}\r\nCache-Control: no-store\r\nConnection: close\r\n", response.status, response.content_type);
    for (k, v) in &response.headers {
        head.push_str(&format!("{k}: {v}\r\n"));
    }
    match response.body {
        Body::Bytes(bytes) => {
            head.push_str(&format!("Content-Length: {}\r\n\r\n", bytes.len()));
            stream.write_all(head.as_bytes())?;
            stream.write_all(&bytes)
        }
        Body::Stream(write) => {
            head.push_str("\r\n");
            stream.write_all(head.as_bytes())?;
            write(stream)
        }
    }?;
    stream.flush()
}

/// `relative` under `root`, or None when it would leave it.
pub fn inside(root: &Path, relative: &str) -> Option<PathBuf> {
    let rel = Path::new(relative.trim_start_matches('/'));
    if rel.components().any(|c| !matches!(c, Component::Normal(_))) {
        return None;
    }
    let path = root.join(rel);
    path.is_file().then_some(path)
}

pub fn content_type(path: &Path) -> &'static str {
    match path.extension().and_then(|e| e.to_str()).unwrap_or("") {
        "html" => "text/html; charset=utf-8",
        "js" | "mjs" => "text/javascript",
        "css" => "text/css",
        "wasm" => "application/wasm",
        "json" => "application/json",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "webp" => "image/webp",
        "svg" => "image/svg+xml",
        _ => "application/octet-stream",
    }
}
