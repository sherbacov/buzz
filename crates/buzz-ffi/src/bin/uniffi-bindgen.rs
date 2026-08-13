//! Standalone `uniffi-bindgen` entrypoint.
//!
//! Used by `scripts/ios-build-core.sh` to generate the Swift bindings from the
//! compiled library metadata:
//!
//! ```sh
//! cargo run -p buzz-ffi --bin uniffi-bindgen -- \
//!     generate --library <path/to/libbuzz_ffi.a> --language swift --out-dir <dir>
//! ```
fn main() {
    uniffi::uniffi_bindgen_main()
}
