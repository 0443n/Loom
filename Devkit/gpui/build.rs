fn main() {
    println!("cargo:rerun-if-changed=src");
    for name in ["paths", "effects"] {
        println!("cargo:rustc-check-cfg=cfg(has_{name})");
        if std::path::Path::new(&format!("src/{name}.rs")).exists() {
            println!("cargo:rustc-cfg=has_{name}");
        }
    }
}
