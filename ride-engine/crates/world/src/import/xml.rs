//! Just enough XML to read GPX files without a platform parser: elements, attributes, text, CDATA, comments and
//! the predefined and numeric entities. Events go to a handler; malformed input stops with an error, as
//! Foundation's `XMLParser` does, after the events it already sent.

pub trait Handler {
    fn start(&mut self, name: &str, attributes: &[(String, String)]);
    fn text(&mut self, text: &str);
    fn end(&mut self, name: &str);
}

/// Parses `data`, returning whether the document was well formed.
pub fn parse(data: &[u8], handler: &mut dyn Handler) -> bool {
    let Ok(s) = std::str::from_utf8(data) else { return false };
    let s = s.strip_prefix('\u{feff}').unwrap_or(s);
    let mut stack: Vec<String> = vec![];
    let mut seen_root = false;
    let mut i = 0;
    let b = s.as_bytes();
    while i < b.len() {
        if b[i] != b'<' {
            let end = s[i..].find('<').map_or(b.len(), |k| i + k);
            let raw = &s[i..end];
            if stack.is_empty() {
                if !raw.trim().is_empty() {
                    return false;
                }
            } else {
                let Some(text) = unescape(raw) else { return false };
                handler.text(&text);
            }
            i = end;
            continue;
        }
        let rest = &s[i..];
        if let Some(r) = rest.strip_prefix("<?") {
            let Some(k) = r.find("?>") else { return false };
            i += 2 + k + 2;
        } else if let Some(r) = rest.strip_prefix("<!--") {
            let Some(k) = r.find("-->") else { return false };
            i += 4 + k + 3;
        } else if let Some(r) = rest.strip_prefix("<![CDATA[") {
            let Some(k) = r.find("]]>") else { return false };
            if stack.is_empty() {
                return false;
            }
            handler.text(&r[..k]);
            i += 9 + k + 3;
        } else if rest.starts_with("<!") {
            let Some(k) = rest.find('>') else { return false };
            i += k + 1;
        } else if let Some(r) = rest.strip_prefix("</") {
            let Some(k) = r.find('>') else { return false };
            let name = r[..k].trim();
            if stack.pop().as_deref() != Some(name) {
                return false;
            }
            handler.end(name);
            i += 2 + k + 1;
        } else {
            let Some((name, attributes, closed, used)) = tag(&rest[1..]) else { return false };
            if stack.is_empty() && seen_root {
                return false;
            }
            seen_root = true;
            handler.start(&name, &attributes);
            if closed {
                handler.end(&name);
            } else {
                stack.push(name);
            }
            i += 1 + used;
        }
    }
    seen_root && stack.is_empty()
}

/// An opening tag after its `<`: the name, attributes, whether it closes itself, and the bytes it took.
fn tag(s: &str) -> Option<(String, Vec<(String, String)>, bool, usize)> {
    let b = s.as_bytes();
    let name_end = s.find(|c: char| c.is_whitespace() || c == '/' || c == '>')?;
    if name_end == 0 {
        return None;
    }
    let name = s[..name_end].to_string();
    let mut attributes = vec![];
    let mut i = name_end;
    loop {
        while i < b.len() && (b[i] as char).is_ascii_whitespace() {
            i += 1;
        }
        match b.get(i)? {
            b'>' => return Some((name, attributes, false, i + 1)),
            b'/' => return (b.get(i + 1) == Some(&b'>')).then(|| (name, attributes, true, i + 2)),
            _ => {}
        }
        let eq = i + s[i..].find('=')?;
        let key = s[i..eq].trim().to_string();
        if key.is_empty() || key.contains(|c: char| c.is_whitespace()) {
            return None;
        }
        let mut q = eq + 1;
        while q < b.len() && (b[q] as char).is_ascii_whitespace() {
            q += 1;
        }
        let quote = *b.get(q)?;
        if quote != b'"' && quote != b'\'' {
            return None;
        }
        let close = q + 1 + s[q + 1..].find(quote as char)?;
        let value = unescape(&s[q + 1..close])?;
        attributes.push((key, value));
        i = close + 1;
    }
}

fn unescape(s: &str) -> Option<String> {
    if !s.contains('&') {
        return Some(s.to_string());
    }
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(k) = rest.find('&') {
        out.push_str(&rest[..k]);
        let end = rest[k..].find(';')? + k;
        let entity = &rest[k + 1..end];
        let c = match entity {
            "amp" => '&',
            "lt" => '<',
            "gt" => '>',
            "quot" => '"',
            "apos" => '\'',
            _ => {
                let code = if let Some(h) = entity.strip_prefix("#x").or_else(|| entity.strip_prefix("#X")) {
                    u32::from_str_radix(h, 16).ok()?
                } else {
                    entity.strip_prefix('#')?.parse().ok()?
                };
                char::from_u32(code)?
            }
        };
        out.push(c);
        rest = &rest[end + 1..];
    }
    out.push_str(rest);
    Some(out)
}
