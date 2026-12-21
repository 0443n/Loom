fn main() {
    for name in ["paths", "effects"] {
        println!("cargo:rustc-check-cfg=cfg(has_{name})");
        println!("cargo:rerun-if-changed=src/{name}.rs");
        if std::path::Path::new(&format!("src/{name}.rs")).exists() {
            println!("cargo:rustc-cfg=has_{name}");
        }
    }
}
