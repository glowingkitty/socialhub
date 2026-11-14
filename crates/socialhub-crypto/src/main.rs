use std::io::{self, Read};

fn main() {
    let mut input = String::new();
    let result = io::stdin()
        .take(8 * 1024 * 1024)
        .read_to_string(&mut input)
        .map_err(|_| "invalid_request".to_owned())
        .and_then(|_| socialhub_crypto::dispatch(&input));
    match result {
        Ok(output) => println!("{output}"),
        Err(error) => {
            eprintln!("{}", serde_json::json!({"error": error}));
            std::process::exit(1);
        }
    }
}
