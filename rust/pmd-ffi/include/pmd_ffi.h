// C interface to the Portable Markdown reference implementation (pmd-rs).
// Written by hand to match rust/pmd-ffi/src/lib.rs.

#ifndef PMD_FFI_H
#define PMD_FFI_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Bytes owned by the library; free them with pmd_bytes_free. ptr is NULL when empty.
typedef struct PmdBytes {
    uint8_t *ptr;
    size_t len;
} PmdBytes;

/// An open document.
typedef struct PmdViewer PmdViewer;

PmdViewer *pmd_viewer_new(void);
void pmd_viewer_free(PmdViewer *viewer);

/// Opens UTF-8 source and answers a JSON description: valid, problems, title, pages, width, height, labels...
PmdBytes pmd_viewer_open(PmdViewer *viewer, const uint8_t *source, size_t len);

/// The pages as PDF. Empty on failure, with a message in *error when error is not NULL.
PmdBytes pmd_viewer_pdf(const PmdViewer *viewer, PmdBytes *error);

/// One page as SVG, counted from zero.
PmdBytes pmd_viewer_page_svg(const PmdViewer *viewer, size_t index);

/// The words, links and form fields of one page as JSON, counted from zero.
PmdBytes pmd_viewer_page_text(const PmdViewer *viewer, size_t index);

/// The lines of the file each page was laid out from, as JSON: one [first, last] pair or null per page.
PmdBytes pmd_page_lines(const uint8_t *source, size_t len);

/* The pmd-rs commit the bridge was built from. Never freed. */
const char *pmd_engine_revision(void);

void pmd_bytes_free(PmdBytes bytes);

#ifdef __cplusplus
}
#endif

#endif
