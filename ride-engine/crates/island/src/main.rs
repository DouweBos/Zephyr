fn main() {
    let args: Vec<String> = std::env::args().collect();
    std::process::exit(island::cli::main(&args));
}
