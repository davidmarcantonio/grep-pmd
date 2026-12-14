//! Records which pmd-rs commit the bridge was built from, so the app can say
//! which engine laid out the pages.
fn main() {
    let toml = std::fs::read_to_string("Cargo.toml").expect("Cargo.toml");
    let rev = toml
        .lines()
        .find(|l| l.starts_with("pmd-parser"))
        .and_then(|l| l.split("rev = \"").nth(1))
        .and_then(|s| s.split('"').next())
        .unwrap_or("unknown");
    println!("cargo:rustc-env=PMD_RS_REV={rev}");
    println!("cargo:rerun-if-changed=Cargo.toml");
}
