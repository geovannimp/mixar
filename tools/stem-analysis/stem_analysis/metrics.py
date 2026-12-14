"""SDR and SI-SNR, capped at 120 dB by a 1e-12 relative error floor."""

import math

import numpy as np

_EPS = 1e-12
_RELATIVE_FLOOR = 1e-12


def _pair(ref, est):
    reference = np.asarray(ref, dtype=np.float64)
    estimate = np.asarray(est, dtype=np.float64)
    if reference.shape != estimate.shape or reference.size == 0:
        return None
    if not (np.isfinite(reference).all() and np.isfinite(estimate).all()):
        return None
    return reference, estimate


def _db(ratio: float) -> float | None:
    if not math.isfinite(ratio):
        return None
    if ratio <= 0.0:
        return float("-inf")
    return 10.0 * math.log10(ratio)


CAP_DB = _db(1.0 / _RELATIVE_FLOOR)


def sdr_db(ref, est) -> float | None:
    """Signal-to-distortion ratio in dB; ``None`` for silent/mismatched input."""
    pair = _pair(ref, est)
    if pair is None:
        return None
    reference, estimate = pair
    reference_energy = float(np.sum(reference * reference))
    if not math.isfinite(reference_energy) or reference_energy <= 0.0:
        return None
    error = reference - estimate
    error_energy = float(np.sum(error * error))
    if not math.isfinite(error_energy):
        return None
    if error_energy <= _RELATIVE_FLOOR * reference_energy:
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
    if not math.isfinite(reference_energy) or reference_energy <= _EPS:
        return None
    estimate_energy = float(np.sum(estimate * estimate))
    if not math.isfinite(estimate_energy):
        return None
    if estimate_energy <= _EPS:
        return float("-inf")

    scale = float(np.sum(reference * estimate)) / reference_energy
    target_energy = scale * scale * reference_energy
    noise_energy = float(np.sum((estimate - scale * reference) ** 2))
    if not (math.isfinite(target_energy) and math.isfinite(noise_energy)):
        return None
    if noise_energy <= _RELATIVE_FLOOR * target_energy:
        return CAP_DB
    return _db(target_energy / noise_energy)
