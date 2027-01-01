//! JSON that keeps its key order and, for every value nobody edited, its original text: `aeolia.json` saves with
//! diffs only where it changed. Also the editor's general JSON for CLI and MCP arguments.
use world::swift::describe;

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Null,
    Bool(bool),
    Number(f64),
    String(String),
    Array(Vec<Json>),
    Object(Vec<(String, Json)>),
}

/// A value with its source text, kept until it or anything inside it is edited.
#[derive(Clone, Debug)]
pub struct Json {
    pub value: Value,
    pub raw: Option<String>,
}

impl PartialEq for Json {
    fn eq(&self, other: &Self) -> bool {
        self.value == other.value
    }
}

pub const WIDTH: usize = 120;

#[derive(Clone, Debug, PartialEq)]
pub enum Step {
    Key(String),
    Index(usize),
}

impl Json {
    pub fn new(value: Value) -> Self {
        Self { value, raw: None }
    }
    pub fn null() -> Self {
        Self::new(Value::Null)
    }
    pub fn num(v: f64) -> Self {
        Self::new(Value::Number(v))
    }
    pub fn str(v: impl Into<String>) -> Self {
        Self::new(Value::String(v.into()))
    }
    pub fn bool(v: bool) -> Self {
        Self::new(Value::Bool(v))
    }
    pub fn array(v: Vec<Json>) -> Self {
        Self::new(Value::Array(v))
    }
    pub fn object(pairs: Vec<(&str, Json)>) -> Self {
        Self::new(Value::Object(pairs.into_iter().map(|(k, v)| (k.to_string(), v)).collect()))
    }
    pub fn numbers(v: &[f64]) -> Self {
        Self::array(v.iter().map(|n| Self::num(*n)).collect())
    }

    pub fn as_str(&self) -> Option<&str> {
        if let Value::String(s) = &self.value { Some(s) } else { None }
    }
    pub fn as_num(&self) -> Option<f64> {
        if let Value::Number(n) = self.value { Some(n) } else { None }
    }
    pub fn as_bool(&self) -> Option<bool> {
        if let Value::Bool(b) = self.value { Some(b) } else { None }
    }
    pub fn as_array(&self) -> Option<&Vec<Json>> {
        if let Value::Array(a) = &self.value { Some(a) } else { None }
    }
    pub fn members(&self) -> Option<&Vec<(String, Json)>> {
        if let Value::Object(m) = &self.value { Some(m) } else { None }
    }
    pub fn is_null(&self) -> bool {
        self.value == Value::Null
    }
    /// The numbers in an array, skipping anything else, as Swift's `compactMap(\.number)`.
    pub fn numbers_of(&self) -> Option<Vec<f64>> {
        self.as_array().map(|a| a.iter().filter_map(|v| v.as_num()).collect())
    }
    pub fn get(&self, key: &str) -> Option<&Json> {
        self.members()?.iter().find(|(k, _)| k == key).map(|(_, v)| v)
    }
    pub fn str_at(&self, key: &str) -> Option<&str> {
        self.get(key).and_then(|v| v.as_str())
    }

    /// Sets or, with `None`, removes a member, forgetting this object's source text.
    pub fn set(&mut self, key: &str, value: Option<Json>) {
        let Value::Object(members) = &mut self.value else { return };
        if let Some(i) = members.iter().position(|(k, _)| k == key) {
            match value {
                Some(v) => members[i].1 = v,
                None => {
                    members.remove(i);
                }
            }
        } else if let Some(v) = value {
            members.push((key.to_string(), v));
        }
        self.raw = None;
    }
    pub fn put(&mut self, key: &str, value: Json) {
        self.set(key, Some(value));
    }
    /// Sets a member, adding it first when it's new, so the file opens with it.
    pub fn put_first(&mut self, key: &str, value: Json) {
        if self.get(key).is_some() {
            return self.put(key, value);
        }
        let Value::Object(members) = &mut self.value else { return };
        members.insert(0, (key.to_string(), value));
        self.raw = None;
    }

    // Parsing

    pub fn parse(text: &str) -> Result<Json, String> {
        let mut p = Parser { bytes: text.as_bytes(), at: 0 };
        p.skip_space();
        let v = p.value()?;
        p.skip_space();
        if p.at != p.bytes.len() {
            return Err(p.fail("trailing text"));
        }
        Ok(v)
    }

    // Writing

    /// Unedited values as written; edited ones laid out like the rest of the file.
    pub fn format(&self, indent: usize, column: usize, keep_raw: bool) -> String {
        if keep_raw {
            if let Some(raw) = &self.raw {
                return raw.clone();
            }
        }
        match &self.value {
            Value::Null => "null".into(),
            Value::Bool(b) => if *b { "true" } else { "false" }.into(),
            Value::Number(n) => format_number(*n),
            Value::String(s) => quote(s),
            Value::Array(items) => {
                if items.is_empty() {
                    return "[]".into();
                }
                let inline: Vec<String> = items.iter().map(|i| i.format(indent, 0, keep_raw)).collect();
                let flat = format!("[{}]", inline.join(", "));
                if !flat.contains('\n') && column + count(&flat) <= WIDTH {
                    return flat;
                }
                let pad = " ".repeat(indent + 2);
                if items.iter().all(|i| i.is_scalar() || i.is_scalar_array()) && !inline.iter().any(|t| t.contains('\n')) {
                    // Point lists fill each line.
                    let mut lines: Vec<String> = vec![];
                    let mut line = String::new();
                    for (k, text) in inline.iter().enumerate() {
                        let piece = format!("{text}{}", if k < inline.len() - 1 { "," } else { "" });
                        if !line.is_empty() && pad.len() + count(&line) + 1 + count(&piece) > WIDTH {
                            lines.push(std::mem::replace(&mut line, piece));
                        } else {
                            if !line.is_empty() {
                                line.push(' ');
                            }
                            line.push_str(&piece);
                        }
                    }
                    lines.push(line);
                    let body: Vec<String> = lines.iter().map(|l| format!("{pad}{l}")).collect();
                    return format!("[\n{}\n{}]", body.join("\n"), " ".repeat(indent));
                }
                let body: Vec<String> =
                    items.iter().map(|i| format!("{pad}{}", i.format(indent + 2, pad.len(), keep_raw))).collect();
                format!("[\n{}\n{}]", body.join(",\n"), " ".repeat(indent))
            }
            Value::Object(members) => {
                if members.is_empty() {
                    return "{}".into();
                }
                let parts: Vec<String> =
                    members.iter().map(|(k, v)| format!("{}: {}", quote(k), v.format(indent, 0, keep_raw))).collect();
                let flat = format!("{{{}}}", parts.join(", "));
                if !flat.contains('\n')
                    && column + count(&flat) <= WIDTH
                    && members.iter().all(|(_, v)| v.is_scalar() || v.is_scalar_array())
                {
                    return flat;
                }
                let pad = " ".repeat(indent + 2);
                let body: Vec<String> = members
                    .iter()
                    .map(|(k, v)| {
                        let head = format!("{pad}{}: ", quote(k));
                        let col = count(&head);
                        format!("{head}{}", v.format(indent + 2, col, keep_raw))
                    })
                    .collect();
                format!("{{\n{}\n{}}}", body.join(",\n"), " ".repeat(indent))
            }
        }
    }

    /// The whole document as a file, with a trailing newline.
    pub fn file_text(&self) -> String {
        self.format(0, 0, true) + "\n"
    }

    /// Compact single-line JSON, for CLI and MCP output.
    pub fn compact(&self) -> String {
        match &self.value {
            Value::Array(items) => format!("[{}]", items.iter().map(|i| i.compact()).collect::<Vec<_>>().join(",")),
            Value::Object(m) => {
                format!("{{{}}}", m.iter().map(|(k, v)| format!("{}:{}", quote(k), v.compact())).collect::<Vec<_>>().join(","))
            }
            _ => self.format(0, 0, false),
        }
    }

    /// Readable JSON laid out afresh, for CLI output.
    pub fn pretty(&self) -> String {
        self.format(0, 0, false)
    }

    fn is_scalar(&self) -> bool {
        !matches!(self.value, Value::Array(_) | Value::Object(_))
    }
    fn is_scalar_array(&self) -> bool {
        self.as_array().is_some_and(|a| a.iter().all(|v| v.is_scalar()))
    }

    // Editing in place

    /// Changes the value at `path`, forgetting the source text of it and everything round it; what's inside keeps its own.
    pub fn modify<T>(&mut self, path: &[Step], body: impl FnOnce(&mut Json) -> Result<T, String>) -> Result<T, String> {
        let Some(step) = path.first() else {
            let out = body(self)?;
            self.raw = None;
            return Ok(out);
        };
        let out = match (step, &mut self.value) {
            (Step::Key(key), Value::Object(members)) => {
                let Some(i) = members.iter().position(|(k, _)| k == key) else { return Err(format!("nothing at {key}")) };
                members[i].1.modify(&path[1..], body)?
            }
            (Step::Index(i), Value::Array(items)) => {
                if *i >= items.len() {
                    return Err(format!("nothing at [{i}]"));
                }
                items[*i].modify(&path[1..], body)?
            }
            (Step::Key(k), _) => return Err(format!("nothing at key(\"{k}\")")),
            (Step::Index(i), _) => return Err(format!("nothing at index({i})")),
        };
        self.raw = None;
        Ok(out)
    }

    /// As serde_json, for decoding the design.
    pub fn to_serde(&self) -> serde_json::Value {
        serde_json::from_str(&self.format(0, 0, false)).unwrap_or(serde_json::Value::Null)
    }
}

/// Lines are measured in characters, as Swift counts a String.
fn count(s: &str) -> usize {
    s.chars().count()
}

/// Whole numbers without a decimal point; others to 0.1 mm in kilometres, as short as they go.
pub fn format_number(n: f64) -> String {
    if !n.is_finite() {
        return "null".into();
    }
    let rounded = (n * 10_000.0).round() / 10_000.0;
    if rounded == rounded.round() && rounded.abs() < 1e15 {
        return format!("{}", rounded as i64);
    }
    describe(rounded)
}

pub fn quote(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

struct Parser<'a> {
    bytes: &'a [u8],
    at: usize,
}

impl Parser<'_> {
    fn skip_space(&mut self) {
        while self.at < self.bytes.len() && matches!(self.bytes[self.at], b' ' | b'\n' | b'\r' | b'\t') {
            self.at += 1;
        }
    }
    fn fail(&self, reason: &str) -> String {
        format!("JSON error at byte {}: {reason}", self.at)
    }
    fn value(&mut self) -> Result<Json, String> {
        if self.at >= self.bytes.len() {
            return Err(self.fail("unexpected end"));
        }
        let start = self.at;
        let value = match self.bytes[self.at] {
            b'{' => Value::Object(self.members()?),
            b'[' => Value::Array(self.items()?),
            b'"' => Value::String(self.string()?),
            b't' => {
                self.literal("true")?;
                Value::Bool(true)
            }
            b'f' => {
                self.literal("false")?;
                Value::Bool(false)
            }
            b'n' => {
                self.literal("null")?;
                Value::Null
            }
            _ => Value::Number(self.number()?),
        };
        Ok(Json { value, raw: Some(String::from_utf8_lossy(&self.bytes[start..self.at]).into_owned()) })
    }
    fn literal(&mut self, word: &str) -> Result<(), String> {
        let w = word.as_bytes();
        if self.at + w.len() > self.bytes.len() || &self.bytes[self.at..self.at + w.len()] != w {
            return Err(self.fail(&format!("expected {word}")));
        }
        self.at += w.len();
        Ok(())
    }
    fn number(&mut self) -> Result<f64, String> {
        let start = self.at;
        while self.at < self.bytes.len() && b"+-0123456789.eE".contains(&self.bytes[self.at]) {
            self.at += 1;
        }
        let text = std::str::from_utf8(&self.bytes[start..self.at]).unwrap_or("");
        // Swift's Double(String) reads no bare "inf"/"nan" here: only these characters reach it.
        text.parse::<f64>().ok().filter(|_| !text.is_empty()).ok_or_else(|| self.fail("bad number"))
    }
    fn hex4(&self, at: usize) -> Option<u32> {
        let s = std::str::from_utf8(self.bytes.get(at..at + 4)?).ok()?;
        // Swift's UInt32(_:radix:) takes a leading sign; JSON escapes never carry one.
        u32::from_str_radix(s, 16).ok()
    }
    fn string(&mut self) -> Result<String, String> {
        self.at += 1;
        let mut out: Vec<u8> = vec![];
        while self.at < self.bytes.len() {
            let b = self.bytes[self.at];
            self.at += 1;
            if b == b'"' {
                return Ok(String::from_utf8_lossy(&out).into_owned());
            }
            if b != b'\\' {
                out.push(b);
                continue;
            }
            if self.at >= self.bytes.len() {
                break;
            }
            let e = self.bytes[self.at];
            self.at += 1;
            match e {
                b'n' => out.push(0x0A),
                b't' => out.push(0x09),
                b'r' => out.push(0x0D),
                b'b' => out.push(0x08),
                b'f' => out.push(0x0C),
                b'u' => {
                    let Some(mut code) = self.hex4(self.at) else { return Err(self.fail("bad escape")) };
                    self.at += 4;
                    // A surrogate pair spells one character in two escapes.
                    if (0xD800..0xDC00).contains(&code) && self.at + 6 <= self.bytes.len() && self.bytes[self.at] == b'\\' {
                        if let Some(low) = self.hex4(self.at + 2) {
                            code = (0x10000u32 + ((code - 0xD800) << 10)).wrapping_add(low.wrapping_sub(0xDC00));
                            self.at += 6;
                        }
                    }
                    let c = char::from_u32(code).unwrap_or('?');
                    out.extend_from_slice(c.to_string().as_bytes());
                }
                other => out.push(other),
            }
        }
        Err(self.fail("unterminated string"))
    }
    fn items(&mut self) -> Result<Vec<Json>, String> {
        self.at += 1;
        let mut out = vec![];
        self.skip_space();
        if self.at < self.bytes.len() && self.bytes[self.at] == b']' {
            self.at += 1;
            return Ok(out);
        }
        loop {
            self.skip_space();
            out.push(self.value()?);
            self.skip_space();
            if self.at >= self.bytes.len() {
                return Err(self.fail("unterminated array"));
            }
            match self.bytes[self.at] {
                b',' => self.at += 1,
                b']' => {
                    self.at += 1;
                    return Ok(out);
                }
                _ => return Err(self.fail("expected , or ]")),
            }
        }
    }
    fn members(&mut self) -> Result<Vec<(String, Json)>, String> {
        self.at += 1;
        let mut out = vec![];
        self.skip_space();
        if self.at < self.bytes.len() && self.bytes[self.at] == b'}' {
            self.at += 1;
            return Ok(out);
        }
        loop {
            self.skip_space();
            if self.at >= self.bytes.len() || self.bytes[self.at] != b'"' {
                return Err(self.fail("expected a key"));
            }
            let key = self.string()?;
            self.skip_space();
            if self.at >= self.bytes.len() || self.bytes[self.at] != b':' {
                return Err(self.fail("expected :"));
            }
            self.at += 1;
            self.skip_space();
            out.push((key, self.value()?));
            self.skip_space();
            if self.at >= self.bytes.len() {
                return Err(self.fail("unterminated object"));
            }
            match self.bytes[self.at] {
                b',' => self.at += 1,
                b'}' => {
                    self.at += 1;
                    return Ok(out);
                }
                _ => return Err(self.fail("expected , or }")),
            }
        }
    }
}
