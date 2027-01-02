//! `zephyr-island <command> [key=value …] [--args '<json>'] [--design <file>] [--dry-run] [--quick] [--compact]`, or
//! `zephyr-island mcp [--design <file>] [--no-autosave]` to serve the same commands as MCP tools over stdio, or
//! `zephyr-island serve` for the editor app in a browser.
use crate::assets::{AssetTool, repository};
use crate::commands::{self, Kind};
use crate::json::Json;
use crate::tool::Tool;
use std::io::Read;
use std::path::{Path, PathBuf};

pub const USAGE: &str = "zephyr-island: edit Aeolia's design (aeolia.json) from the command line or as an MCP server.

  zephyr-island <command> [key=value …] [--args '<json>' | --args -] [--design <file>] [--dry-run] [--quick] [--compact]
  zephyr-island mcp [--design <file>] [--no-autosave] [--quick]
  zephyr-island serve [--design <file>] [--port <n>] [--open] [--no-autosave]   the editor app in a browser
  zephyr-island bake [--out <dir>] [tiles=[[x,y],…]]   the design baked into the island level (world/level/aeolia)
  zephyr-island world-routes [--out <file>] [--check]   the level's routes as the backend serves them (engine/catalog/world.json)
  zephyr-island assets list|show <id>|check [<id>]|snapshot <id> [--angle a] [--variant v] [--compare <id>] [--out png]
  zephyr-island help [<command>]      a command's arguments as a JSON schema
  zephyr-island tools                 every command as MCP would list it

Values in key=value are JSON where they parse (x=-3.1, path=[[1,2]], patched=true) and strings otherwise.
Edits save the file straight away (not with --dry-run) and print what they changed; undo and redo work between
runs. The design is --design, $ZEPHYR_ISLAND_DESIGN, or the repository's own found from the current folder.
Exit codes: 0 done, 1 the command failed, 2 bad usage, 3 validate or lint found errors.
";

const ASSET_OPTIONS: [&str; 11] =
    ["--angle", "--variant", "--out", "--compare", "--time", "--weather", "--levels", "--size", "--backdrop", "--category", "--search"];

fn value(raw: &str) -> Json {
    Json::parse(raw).unwrap_or_else(|_| Json::str(raw))
}

pub fn main(arguments: &[String]) -> i32 {
    let args: Vec<&str> = arguments.iter().skip(1).map(String::as_str).collect();
    if args.is_empty() || args.contains(&"-h") || args.contains(&"--help") {
        println!("{USAGE}{}", command_list());
        return if args.is_empty() { 2 } else { 0 };
    }
    let (mut command, mut extra): (Option<&str>, Vec<&str>) = (None, vec![]);
    let (mut design, mut json, mut dry_run, mut compact, mut autosave) = (None::<&str>, None::<&str>, false, false, true);
    let (mut port, mut open) = (crate::serve::DEFAULT_PORT, false);
    let mut quick = std::env::var("ZEPHYR_ISLAND_QUICK").is_ok_and(|v| v == "1");
    let mut pairs: Vec<(String, Json)> = vec![];
    let mut i = 0;
    while i < args.len() {
        let a = args[i];
        match a {
            "--design" | "--args" => {
                let Some(v) = args.get(i + 1) else { return fail(&format!("{a} needs a value"), 2) };
                if a == "--design" { design = Some(v) } else { json = Some(v) }
                i += 1;
            }
            _ if ASSET_OPTIONS.contains(&a) => {
                let Some(v) = args.get(i + 1) else { return fail(&format!("{a} needs a value"), 2) };
                pairs.push((a[2..].to_string(), value(v)));
                i += 1;
            }
            "--port" => {
                let Some(v) = args.get(i + 1).and_then(|v| v.parse().ok()) else { return fail("--port needs a number", 2) };
                port = v;
                i += 1;
            }
            "--open" => open = true,
            "--wireframe" => pairs.push(("wireframe".into(), Json::bool(true))),
            "--check" => pairs.push(("check".into(), Json::bool(true))),
            "--dry-run" => dry_run = true,
            "--compact" => compact = true,
            "--no-autosave" => autosave = false,
            "--quick" => quick = true,
            _ => {
                if a.starts_with('-') {
                    return fail(&format!("unknown option {a}"), 2);
                }
                match a.find('=') {
                    None => {
                        if command.is_none() { command = Some(a) } else { extra.push(a) }
                    }
                    Some(eq) => pairs.push((a[..eq].to_string(), value(&a[eq + 1..]))),
                }
            }
        }
        i += 1;
    }

    let Some(command) = command else { return fail(&format!("no command\n\n{}", command_list()), 2) };
    match command {
        "help" => {
            let Some(spec) = extra.first().and_then(|n| commands::named(n)) else {
                println!("{USAGE}{}", command_list());
                return 0;
            };
            let out = Json::object(vec![("command", Json::str(&spec.name)), ("summary", Json::str(&spec.summary)), ("args", spec.schema())]);
            println!("{}", out.pretty());
            return 0;
        }
        "tools" => {
            println!("{}", Json::array(crate::mcp::tools()).pretty());
            return 0;
        }
        "assets" => return assets(&extra, json, &pairs, design, compact),
        _ => {}
    }

    let Some(url) = design.map(PathBuf::from).or_else(default_design) else {
        return fail("no design: pass --design <file> or run inside the Zephyr repository", 2);
    };
    cache_ground();
    if command == "serve" {
        return crate::serve::main(&url, port, autosave, open);
    }
    if command == "bake" {
        let out = pairs.iter().find(|(k, _)| k == "out").and_then(|(_, v)| v.as_str().map(String::from));
        let tiles = pairs.iter().find(|(k, _)| k == "tiles").and_then(|(_, v)| {
            v.as_array()?.iter().map(|t| Some((t.as_array()?.first()?.as_num()? as i64, t.as_array()?.get(1)?.as_num()? as i64))).collect()
        });
        return crate::bake::main(&url, out.as_deref(), tiles);
    }
    if command == "world-routes" {
        let out = pairs.iter().find(|(k, _)| k == "out").and_then(|(_, v)| v.as_str().map(String::from));
        let check = pairs.iter().any(|(k, _)| k == "check");
        return crate::world_routes::main(&url, out.as_deref(), check);
    }
    let mut tool = match Tool::new(&url, command != "mcp", autosave) {
        Ok(t) => t,
        Err(e) => return fail(&format!("couldn't open {}: {e}", crate::tool::standardized(&url).display()), 1),
    };
    tool.quick = quick;
    if command == "mcp" {
        crate::mcp::Server { tool }.serve();
        return 0;
    }
    if commands::named(command).is_none() {
        return fail(&format!("no command {command}\n\n{}", command_list()), 2);
    }
    if let Some(first) = extra.first() {
        return fail(&format!("unexpected argument {first}; arguments are key=value"), 2);
    }
    let mut argument = Json::object(vec![]);
    if let Some(json) = json {
        let text = if json == "-" {
            let mut s = String::new();
            let _ = std::io::stdin().read_to_string(&mut s);
            s
        } else {
            json.to_string()
        };
        match Json::parse(&text) {
            Ok(v) => argument = v,
            Err(e) => return fail(&format!("--args isn't JSON: {e}"), 2),
        }
    }
    for (k, v) in pairs {
        argument.put(&k, v);
    }
    let output = tool.run(command, &argument, dry_run);
    println!("{}", if compact { output.json.compact() } else { output.json.pretty() });
    if output.is_error {
        return 1;
    }
    if (command == "validate" || command == "lint") && output.json.get("ok").and_then(|o| o.as_bool()) == Some(false) {
        return 3;
    }
    0
}

/// `assets <list|show|check|snapshot> [<id>]`: the asset viewer's commands, which need no design file.
fn assets(extra: &[&str], json: Option<&str>, pairs: &[(String, Json)], design: Option<&str>, compact: bool) -> i32 {
    let Some(sub) = extra.first().filter(|s| commands::named(&format!("assets-{s}")).is_some()) else {
        return fail("assets list|show <id>|check [<id>]|snapshot <id>", 2);
    };
    let mut argument = Json::object(vec![]);
    if let Some(json) = json {
        match Json::parse(json) {
            Ok(v) => argument = v,
            Err(e) => return fail(&format!("--args isn't JSON: {e}"), 2),
        }
    }
    if let Some(id) = extra.get(1) {
        argument.put("id", Json::str(*id));
    }
    if let Some(third) = extra.get(2) {
        return fail(&format!("unexpected argument {third}"), 2);
    }
    for (k, v) in pairs {
        argument.put(k, v.clone());
    }
    let start = design
        .map(|d| crate::tool::standardized(Path::new(d)).parent().map(Path::to_path_buf).unwrap_or_default())
        .unwrap_or_else(|| std::env::current_dir().unwrap_or_default());
    let mut tool = AssetTool::new(repository(&start));
    match tool.run(&format!("assets-{sub}"), &argument) {
        Ok(output) => {
            println!("{}", if compact { output.json.compact() } else { output.json.pretty() });
            if *sub == "check" && output.json.get("ok").and_then(|o| o.as_bool()) == Some(false) { 3 } else { 0 }
        }
        Err(e) => {
            println!("{}", Json::object(vec![("ok", Json::bool(false)), ("error", Json::str(e))]).pretty());
            1
        }
    }
}

/// The design file to edit: `ZEPHYR_ISLAND_DESIGN`, or the repository's own, found from the current folder up.
fn default_design() -> Option<PathBuf> {
    if let Ok(path) = std::env::var("ZEPHYR_ISLAND_DESIGN") {
        return Some(PathBuf::from(path));
    }
    let mut folder = crate::tool::standardized(&std::env::current_dir().ok()?);
    loop {
        let candidate = folder.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
        if candidate.exists() {
            return Some(candidate);
        }
        if !folder.pop() {
            return None;
        }
    }
}

/// Grids of the island's ground are kept between runs, keyed to this build of the tool.
fn cache_ground() {
    let binary = std::env::current_exe().ok();
    let date = binary
        .and_then(|b| std::fs::metadata(b).ok())
        .and_then(|m| m.modified().ok())
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0);
    let caches = std::env::var("HOME").map(|h| PathBuf::from(h).join("Library/Caches")).unwrap_or_else(|_| std::env::temp_dir());
    // Its own folder: Swift's build keys grids to its binary too, and the two needn't share.
    crate::ground::cache_in(caches.join("zephyr-island/ground"), format!("rust-{}", world::swift::describe(date)));
}

fn command_list() -> String {
    let lines = |kind: Kind| -> String {
        commands::all()
            .iter()
            .filter(|c| c.kind == kind)
            .map(|c| format!("  {:<24}{}", truncate(&c.name, 24), c.summary))
            .collect::<Vec<_>>()
            .join("\n")
    };
    format!(
        "Edits:\n{}\n\nPlaced models:\n{}\n\nQueries:\n{}\n\nSession:\n{}\n\nAssets:\n{}\n",
        lines(Kind::Edit),
        lines(Kind::Instance),
        lines(Kind::Query),
        lines(Kind::Session),
        lines(Kind::Asset)
    )
}

/// `padding(toLength:)` cuts longer names to the column.
fn truncate(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

fn fail(message: &str, code: i32) -> i32 {
    eprintln!("{message}");
    code
}
