//! The island editor as an MCP server over stdio: newline-delimited JSON-RPC 2.0, one tool per command.
use crate::commands::{self, Kind};
use crate::json::Json;
use crate::tool::Tool;
use base64::Engine;
use std::io::{BufRead, Write};

pub const PROTOCOL_VERSION: &str = "2025-06-18";
const INSTRUCTIONS: &str = "Edits Aeolia, Zephyr Ride's island, through its design file (aeolia.json). Positions are km (x east, y north from the island's centre); heights, widths and radii metres. Start with summary, list and render (it returns an image) to see the island; every edit is saved straight away and answers with the errors it left, new issues and the routes it changed. Keep validate clean: roads joined and on land, grades within limits (walls 22% at most, past 16% only on lanes), all routes resolving, climbs climbing. Undo and redo step back and forth; batch makes several edits all or none. The assets_ tools list, vet (budgets, levels of detail, scale, pivot) and render the world's smaller models, code-built or modelled files.";

/// Every command as an MCP tool.
pub fn tools() -> Vec<Json> {
    commands::all()
        .iter()
        .map(|c| {
            let mut tool = Json::object(vec![
                ("name", Json::str(c.tool_name())),
                ("description", Json::str(&c.summary)),
                ("inputSchema", c.schema()),
            ]);
            let read_only = c.kind == Kind::Query || c.kind == Kind::Asset || c.name == "history";
            tool.put(
                "annotations",
                Json::object(vec![
                    ("readOnlyHint", Json::bool(read_only)),
                    ("destructiveHint", Json::bool(c.name.starts_with("remove"))),
                ]),
            );
            tool
        })
        .collect()
}

pub struct Server {
    pub tool: Tool,
}

impl Server {
    /// Serves until stdin closes.
    pub fn serve(&mut self) {
        let stdin = std::io::stdin();
        let mut out = std::io::stdout();
        let mut reader = stdin.lock();
        let mut buffer = Vec::new();
        loop {
            buffer.clear();
            match reader.read_until(b'\n', &mut buffer) {
                Ok(0) | Err(_) => break,
                Ok(_) => {}
            }
            // A last line without its newline waits for one, as Swift's server does.
            if buffer.last() != Some(&b'\n') {
                break;
            }
            buffer.pop();
            if let Some(reply) = self.handle(&String::from_utf8_lossy(&buffer)) {
                let _ = out.write_all(format!("{reply}\n").as_bytes());
                let _ = out.flush();
            }
        }
    }

    /// The reply to one message, or None for a notification.
    pub fn handle(&mut self, line: &str) -> Option<String> {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            return None;
        }
        let Ok(message) = Json::parse(trimmed) else { return Some(error(&Json::null(), -32700, "parse error")) };
        let Some(method) = message.str_at("method") else {
            return Some(error(message.get("id").unwrap_or(&Json::null()), -32600, "invalid request"));
        };
        let id = message.get("id").filter(|i| !i.is_null())?.clone();
        let empty = Json::object(vec![]);
        let params = message.get("params").unwrap_or(&empty);
        Some(match method {
            "initialize" => {
                let version = params.str_at("protocolVersion").unwrap_or(PROTOCOL_VERSION);
                result(
                    &id,
                    Json::object(vec![
                        ("protocolVersion", Json::str(version)),
                        ("capabilities", Json::object(vec![("tools", Json::object(vec![("listChanged", Json::bool(false))]))])),
                        ("serverInfo", Json::object(vec![("name", Json::str("zephyr-island")), ("version", Json::str("1.0"))])),
                        ("instructions", Json::str(INSTRUCTIONS)),
                    ]),
                )
            }
            "ping" => result(&id, Json::object(vec![])),
            "tools/list" => result(&id, Json::object(vec![("tools", Json::array(tools()))])),
            "tools/call" => {
                let Some(name) = params.str_at("name").filter(|n| commands::named(n).is_some()) else {
                    return Some(error(&id, -32602, &format!("unknown tool {}", params.str_at("name").unwrap_or(""))));
                };
                let output = self.tool.run(name, params.get("arguments").unwrap_or(&empty), false);
                let mut content = vec![Json::object(vec![("type", Json::str("text")), ("text", Json::str(output.json.compact()))])];
                if let Some(png) = &output.png {
                    content.push(Json::object(vec![
                        ("type", Json::str("image")),
                        ("data", Json::str(base64::engine::general_purpose::STANDARD.encode(png))),
                        ("mimeType", Json::str("image/png")),
                    ]));
                }
                result(&id, Json::object(vec![("content", Json::array(content)), ("isError", Json::bool(output.is_error))]))
            }
            _ => error(&id, -32601, &format!("no method {method}")),
        })
    }
}

fn result(id: &Json, value: Json) -> String {
    Json::object(vec![("jsonrpc", Json::str("2.0")), ("id", id.clone()), ("result", value)]).compact()
}

fn error(id: &Json, code: i64, message: &str) -> String {
    Json::object(vec![
        ("jsonrpc", Json::str("2.0")),
        ("id", id.clone()),
        ("error", Json::object(vec![("code", Json::num(code as f64)), ("message", Json::str(message))])),
    ])
    .compact()
}
