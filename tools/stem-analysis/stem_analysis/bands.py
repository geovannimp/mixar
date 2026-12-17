"""Frequency band edges and band-domain resampling for mask payloads.

Edges are integer bin indices in ``0..n_bins``.  ``"log"`` spacing follows the
geometric midpoint density while enforcing a minimum width of one bin, so the
edges stay strictly increasing for every supported band count.
"""

import numpy as np


def band_edges(n_bins: int, bands: int, mode: str = "log") -> np.ndarray:
    """Return ``bands + 1`` strictly increasing edges spanning ``0..n_bins``."""
    n_bins = int(n_bins)
    bands = int(bands)
    if n_bins <= 0 or bands <= 0:
        raise ValueError("n_bins and bands must be positive")
    if bands > n_bins:
        raise ValueError(f"{bands} bands cannot cover {n_bins} bins")
    if mode not in ("log", "linear"):
        raise ValueError(f"unknown band edge mode {mode!r}")
    if bands == n_bins:
        return np.arange(n_bins + 1, dtype=np.int64)

    if mode == "log":
        weights = np.diff(np.geomspace(1.0, n_bins + 1.0, bands + 1))
    else:
        weights = np.ones(bands, dtype=np.float64)

    share = weights * ((n_bins - bands) / weights.sum())
    floors = np.floor(share).astype(np.int64)
    widths = 1 + floors
    leftover = n_bins - int(widths.sum())
    order = np.argsort(-(share - floors), kind="stable")
    widths[order[:leftover]] += 1

    edges = np.empty(bands + 1, dtype=np.int64)
    edges[0] = 0
    np.cumsum(widths, out=edges[1:])
    return edges


def to_band_powers(source_power: np.ndarray, edges: np.ndarray) -> np.ndarray:
    """Sum per-stem power inside each band.

    ``source_power`` is ``(stems, bins, frames, channels)``; the result is
    ``(stems, bands, frames, channels)`` and preserves the total power.
    """
    power = np.asarray(source_power)
    edges = np.asarray(edges, dtype=np.int64)
    if power.ndim < 2:
        raise ValueError("power must have at least a stem and a bin axis")
    if edges.ndim != 1 or edges.size < 2:
        raise ValueError("edges must be a 1-D array of at least two values")
    if edges[0] != 0 or edges[-1] != power.shape[1]:
        raise ValueError("edges must span 0..bins")
    if (np.diff(edges) <= 0).any():
        raise ValueError("edges must be strictly increasing")
    return np.add.reduceat(power, edges[:-1], axis=1)


def interpolate_bands(
    values: np.ndarray,
    edges: np.ndarray,
    n_bins: int,
    mode: str = "linear",
) -> np.ndarray:
    """Expand band values to ``n_bins`` on axis 1 (axis 0 for a 1-D ratio).

    ``"linear"`` interpolates between band centers (clamped outside the outer
    centers), ``"constant"`` repeats each band across its own bins.
    """
    values = np.asarray(values)
    if not np.issubdtype(values.dtype, np.floating):
        raise ValueError("values must be floating point")
    edges = np.asarray(edges, dtype=np.int64)
    n_bins = int(n_bins)
    if edges.ndim != 1 or edges.size < 2:
        raise ValueError("edges must be a 1-D array of at least two values")
    bands = edges.size - 1
    axis = 0 if values.ndim == 1 else 1
    if values.ndim == 0 or values.shape[axis] != bands:
        raise ValueError(f"values must have {bands} bands on axis {axis}")
    if edges[0] != 0 or edges[-1] != n_bins:
        raise ValueError("edges must span 0..n_bins")
    widths = np.diff(edges)
    if (widths <= 0).any():
        raise ValueError("edges must be strictly increasing")

    if mode not in ("constant", "linear"):
        raise ValueError(f"unknown interpolation mode {mode!r}")
    if bands == n_bins:
        return values
    if mode == "constant":
        return np.repeat(values, widths, axis=axis)
    if bands == 1:
        return np.repeat(values, n_bins, axis=axis)

    centers = 0.5 * (edges[:-1] + edges[1:])
    positions = np.arange(n_bins, dtype=np.float64) + 0.5
    lower = np.clip(np.searchsorted(centers, positions, side="right") - 1, 0, bands - 2)
    upper = lower + 1
    span = centers[upper] - centers[lower]
    weight = np.clip((positions - centers[lower]) / span, 0.0, 1.0)
    weight = weight.reshape((1,) * axis + (n_bins,) + (1,) * (values.ndim - axis - 1))

    source = values.astype(np.result_type(values.dtype, weight.dtype), copy=False)
    expanded = np.take(source, lower, axis=axis)
    expanded *= 1.0 - weight
    neighbor = np.take(source, upper, axis=axis)
    neighbor *= weight
    expanded += neighbor
    return expanded.astype(values.dtype, copy=False)
