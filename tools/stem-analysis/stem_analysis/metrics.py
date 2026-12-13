"""SDR and scale-invariant SNR, capped at 200 dB like the Rust reference."""

import math

import numpy as np

CAP_DB = 200.0
_EPS = 1e-12


def _pair(ref, est):
    reference = np.asarray(ref, dtype=np.float64)
    estimate = np.asarray(est, dtype=np.float64)
    if reference.shape != estimate.shape or reference.size == 0:
        return None
    return reference, estimate


def _db(ratio: float) -> float:
    if ratio <= 0.0:
        return float("-inf")
    return min(CAP_DB, 10.0 * math.log10(ratio))


def sdr_db(ref, est) -> float | None:
    """Signal-to-distortion ratio in dB; ``None`` for silent/mismatched input."""
    pair = _pair(ref, est)
    if pair is None:
        return None
    reference, estimate = pair
    reference_energy = float(np.sum(reference * reference))
    if reference_energy <= _EPS:
        return None
    error = reference - estimate
    error_energy = float(np.sum(error * error))
    if error_energy <= _EPS:
        return CAP_DB
    return _db(reference_energy / error_energy)


def si_snr_db(ref, est) -> float | None:
    """Scale-invariant SNR in dB; ``None`` for silent reference or shape mismatch.

    An estimate with no energy after mean removal returns ``-inf``: there is no
    target component at all.
    """
    pair = _pair(ref, est)
    if pair is None:
        return None
    reference, estimate = pair
    reference = reference - reference.mean()
    estimate = estimate - estimate.mean()
    reference_energy = float(np.sum(reference * reference))
    if reference_energy <= _EPS:
        return None
    estimate_energy = float(np.sum(estimate * estimate))
    if estimate_energy <= _EPS:
        return float("-inf")

    scale = float(np.sum(reference * estimate)) / reference_energy
    target_energy = max(0.0, scale * scale * reference_energy)
    noise_energy = float(np.sum((estimate - scale * reference) ** 2))
    if noise_energy <= _EPS * max(1.0, target_energy):
        return CAP_DB
    return _db(target_energy / noise_energy)
