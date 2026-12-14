//! Every sample opens without a panic: valid ones give a PDF, invalid ones
//! give problems.

use std::fs;
use std::path::PathBuf;

fn samples() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../Samples")
}

#[test]
fn valid_samples_open_and_export() {
    // minimal.pmd embeds no font, so it parses but cannot be laid out.
    for name in ["article", "form", "invoice", "report"] {
        let source = fs::read(samples().join(format!("{name}.pmd"))).unwrap();
        let mut viewer = pmd_web::Viewer::default();
        let json = pmd_ffi::open(&mut viewer, &source);
        assert!(json.contains("\"valid\":true"), "{name}: {json}");
        let pdf = viewer.pdf().unwrap_or_else(|e| panic!("{name}: {e}"));
        assert!(pdf.starts_with(b"%PDF-"), "{name}");
        println!("{name}: {} bytes of PDF; {}", pdf.len(), &json[..json.len().min(160)]);
        if name == "article" {
            fs::write(std::env::temp_dir().join("article.pdf"), &pdf).unwrap();
        }
    }
}

#[test]
fn invalid_samples_report_problems() {
    let dir = samples().join("invalid");
    let mut count = 0;
    for entry in fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        let source = fs::read(&path).unwrap();
        let mut viewer = pmd_web::Viewer::default();
        let json = pmd_ffi::open(&mut viewer, &source);
        assert!(json.contains("\"valid\":false"), "{}: {json}", path.display());
        // Conformance: each file is named after the error a checker must report.
        let code = path.file_stem().unwrap().to_str().unwrap();
        assert!(
            json.contains(&format!("\"code\":\"{code}\"")),
            "{}: expected error code {code}, got {json}",
            path.display()
        );
        count += 1;
    }
    assert!(count > 20);
}

#[test]
fn not_utf8_is_a_problem() {
    let mut viewer = pmd_web::Viewer::default();
    let json = pmd_ffi::open(&mut viewer, &[0xff, 0xfe, 0x00]);
    assert!(json.contains("encoding"));
}

#[test]
fn page_lines_point_at_the_body() {
    let path = samples().join("article.pmd");
    let source = std::fs::read(&path).unwrap();
    let json = pmd_ffi::page_lines(&source);
    eprintln!("article page lines: {json}");
    assert!(json.starts_with("[["), "{json}");
    let text = String::from_utf8(source).unwrap();
    let lines: Vec<&str> = text.lines().collect();
    // Every first line is inside the body and is not blank.
    for pair in json.trim_matches(|c| c == '[' || c == ']').split("],[") {
        let first: usize = pair.split(',').next().unwrap().parse().unwrap();
        let line = lines[first - 1];
        assert!(!line.trim().is_empty() && !line.starts_with("%PMD"), "line {first}: {line:?}");
    }
}
