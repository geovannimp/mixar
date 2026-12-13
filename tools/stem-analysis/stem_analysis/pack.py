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
    if bits == 0:
        return b""

    flat = np.moveaxis(coeffs, 0, -1).reshape(-1)
    limit = (1 << bits) - 1
    if flat.size and (flat.min() < 0 or flat.max() > limit):
        raise ValueError(f"coefficients must be in 0..{limit}")
    flat = flat.astype(np.uint16)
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


def apply_temporal_rate(
    coeffs: np.ndarray,
    mask_rate_hz: float,
    frame_rate_hz: float,
    axis: int = -1,
) -> np.ndarray:
    """Resample the frame axis to ``mask_rate_hz`` and interpolate it back.

    Every ``round(frame_rate_hz / mask_rate_hz)``-th frame is kept (plus the
    last frame, so the tail is not clamped) and the removed frames are linearly
    interpolated.  Integer inputs are rounded to the nearest integer.
    """
    coeffs = np.asarray(coeffs)
    if mask_rate_hz <= 0.0 or frame_rate_hz <= 0.0:
        raise ValueError("rates must be positive")
    frames = coeffs.shape[axis]
    step = max(1, int(round(frame_rate_hz / mask_rate_hz)))
    if frames == 0 or step <= 1 or frames <= 2:
        return coeffs.copy()

    kept = np.arange(0, frames, step)
    if kept[-1] != frames - 1:
        kept = np.append(kept, frames - 1)

    moved = np.moveaxis(coeffs, axis, -1)
    flat = moved.reshape(-1, frames).astype(np.float64)
    positions = np.arange(frames, dtype=np.float64)
    interpolated = np.empty_like(flat)
    for row in range(flat.shape[0]):
        interpolated[row] = np.interp(positions, kept, flat[row, kept])

    if np.issubdtype(coeffs.dtype, np.integer):
        info = np.iinfo(coeffs.dtype)
        interpolated = np.clip(np.rint(interpolated), info.min, info.max)

    expanded = np.moveaxis(interpolated.reshape(moved.shape), -1, axis)
    return expanded.astype(coeffs.dtype, copy=False)


def _delta_encode(payload: bytes) -> bytes:
    data = np.frombuffer(payload, dtype=np.uint8)
    if data.size == 0:
        return b""
    encoded = np.empty_like(data)
    encoded[0] = data[0]
    encoded[1:] = data[1:] - data[:-1]
    return encoded.tobytes()


def _delta_decode(payload: bytes) -> bytes:
    data = np.frombuffer(payload, dtype=np.uint8)
    if data.size == 0:
        return b""
    return np.cumsum(data, dtype=np.uint8).tobytes()


def compress(payload: bytes, level: int | None, delta: bool) -> bytes:
    """Optionally delta-filter and zstd-compress a packed payload.

    ``level=None`` skips compression; without ``delta`` the payload is returned
    byte-identical.
    """
    data = _delta_encode(payload) if delta else bytes(payload)
    if level is None:
        return data
    return zstandard.ZstdCompressor(level=level).compress(data)


def decompress(payload: bytes, level: int | None, delta: bool = False) -> bytes:
    """Invert :func:`compress` for the same level and delta settings."""
    data = bytes(payload) if level is None else zstandard.ZstdDecompressor().decompress(payload)
    return _delta_decode(data) if delta else data
