"""Bit packing and optional compression of simplex mask coefficients.

A tile is the three stored coefficients of one mask cell.  Tiles are written in
C order, each tile most-significant bit first, and the byte stream is padded
with zero bits so its length is ``ceil(3 * bits * count / 8)``.
"""

import numpy as np
import zstandard


def pack_masks(coeffs: np.ndarray, bits: int) -> bytes:
    """Pack ``(3, ...)`` coefficients into ``3 * bits`` bits per tile."""
    coeffs = np.asarray(coeffs)
    if coeffs.ndim < 1 or coeffs.shape[0] != 3:
        raise ValueError("coeffs must have shape (3, ...)")
    if bits < 0 or bits > 15:
        raise ValueError("bits must be in 0..15")
    limit = (1 << bits) - 1
    if coeffs.size:
        if not np.issubdtype(coeffs.dtype, np.number):
            raise ValueError("coefficients must be numeric")
        if not np.all(np.isfinite(coeffs)):
            raise ValueError(f"coefficients must be finite and in 0..{limit}")
        if not np.issubdtype(coeffs.dtype, np.integer) and not np.all(
            coeffs == np.floor(coeffs)
        ):
            raise ValueError("coefficients must be integers")
        if not (0 <= coeffs.min() and coeffs.max() <= limit):
            raise ValueError(f"coefficients must be in 0..{limit}")
    if bits == 0:
        return b""

    flat = np.moveaxis(coeffs, 0, -1).reshape(-1).astype(np.uint16, copy=False)
    shifts = np.arange(bits - 1, -1, -1, dtype=np.uint16)
    bit_matrix = (flat[:, None] >> shifts) & 1
    return np.packbits(bit_matrix.reshape(-1).astype(np.uint8)).tobytes()


def unpack_masks(payload: bytes, count: int, bits: int) -> np.ndarray:
    """Invert :func:`pack_masks`; returns ``(3, count)`` ``uint16`` values."""
    count = int(count)
    if count < 0:
        raise ValueError("count must be non-negative")
    if bits < 0 or bits > 15:
        raise ValueError("bits must be in 0..15")
    if bits == 0:
        return np.zeros((3, count), dtype=np.uint16)

    needed_bits = 3 * count * bits
    needed_bytes = (needed_bits + 7) // 8
    if len(payload) < needed_bytes:
        raise ValueError(f"payload holds {len(payload)} bytes, need {needed_bytes}")

    flat = np.unpackbits(np.frombuffer(payload, dtype=np.uint8), count=needed_bits)
    tiles = flat.reshape(count, 3, bits)
    weights = np.left_shift(1, np.arange(bits - 1, -1, -1, dtype=np.uint16))
    values = (tiles * weights).sum(axis=-1).astype(np.uint16)
    return np.moveaxis(values, -1, 0)


def decimate_frames(coeffs: np.ndarray, keep_every: int, axis: int = -1) -> np.ndarray:
    """Keep frame 0 and every ``keep_every``-th frame along ``axis``.

    The stored frame count is ``ceil(frames / keep_every)``.
    """
    coeffs = np.asarray(coeffs)
    keep_every = int(keep_every)
    if keep_every < 1:
        raise ValueError("keep_every must be positive")
    frames = coeffs.shape[axis]
    if frames == 0:
        return coeffs.copy()
    return np.take(coeffs, np.arange(0, frames, keep_every), axis=axis)


def interpolate_frames(
    decimated: np.ndarray,
    frame_count: int,
    keep_every: int | None = None,
    axis: int = -1,
) -> np.ndarray:
    """Linearly interpolate decimated frames back to ``frame_count`` frames.

    ``keep_every`` is the stride used by :func:`decimate_frames`; when omitted
    the stored frames are spread evenly across the full interval.  Integer
    inputs are rounded to the nearest integer.
    """
    decimated = np.asarray(decimated)
    frame_count = int(frame_count)
    stored = decimated.shape[axis]
    if frame_count < 0:
        raise ValueError("frame_count must be non-negative")
    if stored == 0:
        if frame_count == 0:
            return decimated.copy()
        raise ValueError("cannot interpolate an empty frame axis")
    if stored == frame_count:
        return decimated.copy()

    if keep_every is None:
        positions = (
            np.linspace(0.0, frame_count - 1.0, stored)
            if stored > 1
            else np.zeros(1, dtype=np.float64)
        )
    else:
        keep_every = int(keep_every)
        if keep_every < 1:
            raise ValueError("keep_every must be positive")
        positions = np.arange(stored, dtype=np.float64) * keep_every

    moved = np.moveaxis(decimated, axis, -1)
    flat = moved.reshape(-1, stored).astype(np.float64)
    targets = np.arange(frame_count, dtype=np.float64)
    expanded = np.empty((flat.shape[0], frame_count), dtype=np.float64)
    for row in range(flat.shape[0]):
        expanded[row] = np.interp(targets, positions, flat[row])

    if np.issubdtype(decimated.dtype, np.integer):
        info = np.iinfo(decimated.dtype)
        expanded = np.clip(np.rint(expanded), info.min, info.max)

    result = np.moveaxis(
        expanded.reshape(moved.shape[:-1] + (frame_count,)), -1, axis
    )
    return result.astype(decimated.dtype, copy=False)


def apply_delta(coeffs: np.ndarray, bits: int) -> np.ndarray:
    """Encode differences from the previous time frame modulo ``2**bits``."""
    encoded = np.empty_like(coeffs)
    encoded[:, :, :1] = coeffs[:, :, :1]
    np.subtract(coeffs[:, :, 1:], coeffs[:, :, :-1], out=encoded[:, :, 1:])
    encoded &= (1 << bits) - 1
    return encoded


def undo_delta(coeffs: np.ndarray, bits: int) -> np.ndarray:
    """Recover coefficients with a modular cumulative sum over time."""
    decoded = np.cumsum(coeffs, axis=2, dtype=coeffs.dtype)
    decoded &= (1 << bits) - 1
    return decoded


def compress(payload: bytes, level: int | None) -> bytes:
    """Apply zstd at the selected level, or leave the payload uncompressed."""
    if level is None:
        return payload
    return zstandard.ZstdCompressor(level=level).compress(payload)


def decompress(payload: bytes, level: int | None) -> bytes:
    """Invert :func:`compress` for the same compression setting."""
    return payload if level is None else zstandard.ZstdDecompressor().decompress(payload)
