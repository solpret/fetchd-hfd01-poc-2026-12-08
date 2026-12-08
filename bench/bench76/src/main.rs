use std::env;
use std::fs;
use std::time::Instant;
use wasmer::{Module, Store};
use wasmer_compiler_singlepass::Singlepass;

fn main() {
    let args: Vec<String> = env::args().collect();
    let files = &args[1..];
    assert!(!files.is_empty(), "usage: wasmer-bench <file.wasm> [...]");
    let compiler = Singlepass::default();
    let store = Store::new(compiler);
    for path in files {
        let bytes = fs::read(path).expect("read wasm");
        let t0 = Instant::now();
        let res = Module::new(&store, &bytes);
        let ms = t0.elapsed().as_secs_f64() * 1000.0;
        match res {
            Ok(_) => println!(
                "{{\"file\":\"{}\",\"bytes\":{},\"compile_ms\":{:.1},\"status\":\"OK\"}}",
                path,
                bytes.len(),
                ms
            ),
            Err(e) => println!(
                "{{\"file\":\"{}\",\"bytes\":{},\"compile_ms\":{:.1},\"status\":\"ERROR\",\"error\":\"{}\"}}",
                path,
                bytes.len(),
                ms,
                e.to_string().replace('"', "'").chars().take(300).collect::<String>()
            ),
        }
    }
}
