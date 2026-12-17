"""Shared file names for a ``bench_split --dump`` directory.

``bench_split`` is the producer and the Python analysis tools are readers;
keeping the layout in one module stops a rename on either side from failing
only at runtime. The Rust producer keeps the same names in
``crates/analyzer-stems/examples/support/dump_manifest.rs``.
"""

MANIFEST_FILENAME = "manifest.json"
RATE_FILENAME = "rate"
MIX_FILENAME = "mix.f32"
STEM_FILENAME_TEMPLATE = "stem{index}.f32"


def stem_filename(index: int) -> str:
    """Return the interleaved f32 stem filename for a NI stem index."""
    return STEM_FILENAME_TEMPLATE.format(index=index)
