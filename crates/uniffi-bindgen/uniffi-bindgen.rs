//! Generates Swift / Kotlin bindings from the compiled `arr_core` library:
//! `cargo run -p uniffi-bindgen -- generate --library <libarr_core.dylib|.so> --language swift --out-dir <dir>`
fn main() {
    uniffi::uniffi_bindgen_main()
}
