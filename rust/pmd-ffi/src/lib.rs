//! A small C interface over `pmd_web::Viewer`, the facade the reference
//! implementation gives viewers. The Swift side calls these functions
//! through `include/pmd_ffi.h`.
//!
//! Every function catches panics, so a malformed file reaches the app as an
//! error. Buffers the library hands out are freed with `pmd_bytes_free`.

use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;
use std::slice;

use pmd_web::Viewer;

/// Bytes owned by this library. `ptr` is null when there are none.
#[repr(C)]
pub struct PmdBytes {
    pub ptr: *mut u8,
    pub len: usize,
}

impl PmdBytes {
    fn empty() -> Self {
        PmdBytes {
            ptr: ptr::null_mut(),
            len: 0,
        }
    }

    fn from_vec(bytes: Vec<u8>) -> Self {
        let mut boxed = bytes.into_boxed_slice();
        let len = boxed.len();
        let ptr = boxed.as_mut_ptr();
        std::mem::forget(boxed);
        PmdBytes { ptr, len }
    }

    fn from_string(text: String) -> Self {
        Self::from_vec(text.into_bytes())
    }
}

/// An open document. Opaque to C.
pub struct PmdViewer(Viewer);

fn json_string(text: &str) -> String {
    let mut out = String::from("\"");
    for ch in text.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            ch if u32::from(ch) < 0x20 => out.push_str(&format!("\\u{:04x}", u32::from(ch))),
            ch => out.push(ch),
        }
    }
    out.push('"');
    out
}

/// What `open` answers when the file cannot be read at all.
fn failure(code: &str, message: &str) -> String {
    format!(
        "{{\"valid\":false,\"problems\":[{{\"line\":0,\"code\":{},\"message\":{},\"warning\":false}}]}}",
        json_string(code),
        json_string(message)
    )
}

fn panic_message(payload: Box<dyn std::any::Any + Send>) -> String {
    if let Some(text) = payload.downcast_ref::<&str>() {
        (*text).to_string()
    } else if let Some(text) = payload.downcast_ref::<String>() {
        text.clone()
    } else {
        "the reader stopped unexpectedly".to_string()
    }
}

/// Opens a file and describes it, in Rust, for tests and other Rust callers.
pub fn open(viewer: &mut Viewer, source: &[u8]) -> String {
    let Ok(text) = std::str::from_utf8(source) else {
        return failure("encoding", "The file is not UTF-8 text.");
    };
    let text = text.to_string();
    match catch_unwind(AssertUnwindSafe(|| viewer.open(text))) {
        Ok(json) => json,
        Err(payload) => {
            *viewer = Viewer::default();
            failure("internal", &panic_message(payload))
        }
    }
}

/// The lines of the file that each page was laid out from, as JSON: one
/// `[first, last]` pair per page, counted from 1 as an editor counts the
/// lines of the whole file, or `null` for a page with nothing from the body.
/// A page's range runs to the line before the next page's first block, so a
/// block that breaks across pages belongs to both. `null` for the whole
/// answer when the file can't be laid out.
pub fn page_lines(source: &[u8]) -> String {
    let Ok(text) = std::str::from_utf8(source) else {
        return "null".into();
    };
    catch_unwind(AssertUnwindSafe(|| page_lines_of(text))).unwrap_or_else(|_| "null".into())
}

fn page_lines_of(text: &str) -> String {
    use pmd_layout::{Item, Part};
    let Ok(doc) = pmd_parser::parse(text) else {
        return "null".into();
    };
    let layout = match doc.layout {
        Some(_) => pmd_layout::paint(&doc),
        None => pmd_layout::layout(&doc),
    };
    let Ok(layout) = layout else {
        return "null".into();
    };
    // The body runs from the line after its marker to the line before the
    // next section marker.
    let body_marker = doc.body_line(0);
    let body_last = text
        .lines()
        .enumerate()
        .skip(body_marker)
        .find(|(_, line)| line.starts_with("%PMD:"))
        .map(|(index, _)| index)
        .unwrap_or_else(|| text.lines().count());
    let starts: Vec<Option<(usize, usize)>> = layout
        .pages
        .iter()
        .map(|items| {
            let lines = items.iter().filter_map(|item| match item {
                Item::Part(Part::Text(line) | Part::Cell(line, _) | Part::Marker(line)) if *line > 0 => {
                    Some(doc.body_line(*line))
                }
                _ => None,
            });
            lines.fold(None, |range: Option<(usize, usize)>, line| match range {
                None => Some((line, line)),
                Some((low, high)) => Some((low.min(line), high.max(line))),
            })
        })
        .collect();
    let mut out = String::from("[");
    for (index, range) in starts.iter().enumerate() {
        if index > 0 {
            out.push(',');
        }
        match range {
            None => out.push_str("null"),
            Some((first, high)) => {
                let next = starts[index + 1..].iter().flatten().map(|r| r.0).next();
                let last = match next {
                    Some(next) if next > *first => (next - 1).max(*high),
                    _ => body_last.max(*high),
                };
                out.push_str(&format!("[{first},{last}]"));
            }
        }
    }
    out.push(']');
    out
}

/// Makes a viewer with no document open. Free it with `pmd_viewer_free`.
#[unsafe(no_mangle)]
pub extern "C" fn pmd_viewer_new() -> *mut PmdViewer {
    Box::into_raw(Box::new(PmdViewer(Viewer::default())))
}

/// Frees a viewer. Null is allowed.
///
/// # Safety
/// `viewer` is null or came from `pmd_viewer_new` and is not used after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_viewer_free(viewer: *mut PmdViewer) {
    if !viewer.is_null() {
        drop(unsafe { Box::from_raw(viewer) });
    }
}

/// Opens the file `source` (`len` bytes of UTF-8) and answers JSON: whether
/// it is valid, every problem found, its title and language, how many pages
/// it has and their size in points, page labels and headings.
///
/// # Safety
/// `viewer` came from `pmd_viewer_new`; `source` points to `len` readable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_viewer_open(
    viewer: *mut PmdViewer,
    source: *const u8,
    len: usize,
) -> PmdBytes {
    let Some(viewer) = (unsafe { viewer.as_mut() }) else {
        return PmdBytes::empty();
    };
    let bytes = if source.is_null() || len == 0 {
        &[][..]
    } else {
        unsafe { slice::from_raw_parts(source, len) }
    };
    PmdBytes::from_string(open(&mut viewer.0, bytes))
}

/// The open document's pages as a PDF file. On failure the answer is empty
/// and `error`, if not null, receives a message.
///
/// # Safety
/// `viewer` came from `pmd_viewer_new`; `error` is null or writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_viewer_pdf(viewer: *const PmdViewer, error: *mut PmdBytes) -> PmdBytes {
    let Some(viewer) = (unsafe { viewer.as_ref() }) else {
        return PmdBytes::empty();
    };
    let result = catch_unwind(AssertUnwindSafe(|| viewer.0.pdf()))
        .unwrap_or_else(|payload| Err(panic_message(payload)));
    match result {
        Ok(pdf) => PmdBytes::from_vec(pdf),
        Err(message) => {
            if let Some(error) = unsafe { error.as_mut() } {
                *error = PmdBytes::from_string(message);
            }
            PmdBytes::empty()
        }
    }
}

/// A page as SVG, counted from zero. Empty if there is no such page.
///
/// # Safety
/// `viewer` came from `pmd_viewer_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_viewer_page_svg(viewer: *const PmdViewer, index: usize) -> PmdBytes {
    let Some(viewer) = (unsafe { viewer.as_ref() }) else {
        return PmdBytes::empty();
    };
    match catch_unwind(AssertUnwindSafe(|| viewer.0.page(index))) {
        Ok(Some(svg)) => PmdBytes::from_string(svg),
        _ => PmdBytes::empty(),
    }
}

/// The words, links and form fields of a page as JSON, counted from zero.
///
/// # Safety
/// `viewer` came from `pmd_viewer_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_viewer_page_text(viewer: *const PmdViewer, index: usize) -> PmdBytes {
    let Some(viewer) = (unsafe { viewer.as_ref() }) else {
        return PmdBytes::empty();
    };
    match catch_unwind(AssertUnwindSafe(|| viewer.0.text(index))) {
        Ok(Some(text)) => PmdBytes::from_string(text),
        _ => PmdBytes::empty(),
    }
}

/// Frees bytes this library handed out. Empty bytes are allowed.
///
/// # Safety
/// `bytes` came from this library and is not used after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_bytes_free(bytes: PmdBytes) {
    if !bytes.ptr.is_null() {
        drop(unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(bytes.ptr, bytes.len)) });
    }
}

/// The lines each page was laid out from, as JSON; see `page_lines`.
///
/// # Safety
/// `source` points to `len` readable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pmd_page_lines(source: *const u8, len: usize) -> PmdBytes {
    let bytes = if source.is_null() || len == 0 {
        &[][..]
    } else {
        unsafe { slice::from_raw_parts(source, len) }
    };
    PmdBytes::from_string(page_lines(bytes))
}

/// The pmd-rs commit this bridge was built from, as a NUL-terminated string
/// that lives for the whole program.
#[unsafe(no_mangle)]
pub extern "C" fn pmd_engine_revision() -> *const std::ffi::c_char {
    concat!(env!("PMD_RS_REV"), "\0").as_ptr().cast()
}
