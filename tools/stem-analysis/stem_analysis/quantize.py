"""Deterministic largest-remainder quantization of simplex mask weights.

Only the first three weights are stored; the fourth is implied by the unit
budget, so a tile costs ``3 * bits`` bits.
"""

import numpy as np


def _validate(weights: np.ndarray, bits: int) -> None:
    if bits < 0 or bits > 15:
        raise ValueError("bits must be in 0..15")
    if weights.ndim < 1 or weights.shape[0] != 4:
        raise ValueError("weights must have shape (4, ...)")
    if not np.issubdtype(weights.dtype, np.floating):
        raise ValueError("weights must be floating point")
    if (weights < 0.0).any():
        raise ValueError("weights must be non-negative")


def quantize_simplex(weights: np.ndarray, bits: int) -> np.ndarray:
    """Quantize four simplex weights into three ``uint16`` coefficients.

    Each weight is scaled by ``2**bits - 1``, floored, and the units that remain
    in the budget go to the largest fractional parts (ties broken by index).
    The returned tile sums to at most ``2**bits - 1``, leaving the implied
    fourth coefficient non-negative.
    """
    weights = np.asarray(weights)
    _validate(weights, bits)
    unit = (1 << bits) - 1
    scaled = weights.astype(np.float64) * unit
    floors = np.floor(scaled).astype(np.int64)
    leftover = unit - floors.sum(axis=0)
    fractions = scaled - floors
    order = np.argsort(-fractions, axis=0, kind="stable")

    ranks = np.empty_like(order)
    np.put_along_axis(
        ranks, order, np.arange(4).reshape((4,) + (1,) * (weights.ndim - 1)), axis=0
    )
    allocation = floors + (ranks < leftover)
    return allocation[:3].astype(np.uint16)


def dequantize_simplex(coeffs: np.ndarray, bits: int) -> np.ndarray:
    """Expand three packed coefficients back into four normalized weights."""
    coeffs = np.asarray(coeffs)
    if coeffs.ndim < 1 or coeffs.shape[0] != 3:
        raise ValueError("coeffs must have shape (3, ...)")
    if bits < 0 or bits > 15:
        raise ValueError("bits must be in 0..15")
    unit = (1 << bits) - 1
    if unit == 0:
        weights = np.zeros((4,) + coeffs.shape[1:], dtype=np.float64)
        weights[3] = 1.0
        return weights

    stored = coeffs.astype(np.float64) / unit
    weights = np.empty((4,) + coeffs.shape[1:], dtype=np.float64)
    weights[:3] = stored
    weights[3] = 1.0 - stored.sum(axis=0)
    return weights
