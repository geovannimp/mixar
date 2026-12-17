"""Real-valued ideal-ratio masks over the STFT of a mixture."""

import numpy as np

from .stft import istft

NI_ORDER = ("drums", "bass", "other", "vocals")
OTHER_INDEX = NI_ORDER.index("other")
_EPS = 1e-12


def _stack(stem_specs, mix_shape) -> np.ndarray:
    if isinstance(stem_specs, np.ndarray) and stem_specs.ndim == len(mix_shape) + 1:
        stacked = stem_specs
    else:
        stacked = np.stack(list(stem_specs))
    expected = (len(NI_ORDER),) + tuple(mix_shape)
    if stacked.shape != expected:
        raise ValueError(f"stems must have shape {expected}, got {stacked.shape}")
    return stacked


def _shared_power(power: np.ndarray) -> np.ndarray:
    return power.mean(axis=-1, keepdims=True)


def _normalise_masks(power: np.ndarray, silence_power: np.ndarray) -> np.ndarray:
    """Normalize per-stem power along the stem axis; silent bins go to other.

    ``silence_power`` is the un-exponentiated ``|S|**2`` used only to decide
    silence: a large mask exponent can shrink an audible ratio power below
    ``_EPS`` (vocal magnitude 0.1 at exponent 16 gives 1e-16), which must not
    reclassify that bin as 'other'.
    """
    denominator = power.sum(axis=0)
    silent = silence_power.sum(axis=0) <= _EPS
    masks = np.divide(power, denominator, out=np.zeros_like(power), where=~silent)
    if silent.any():
        masks[OTHER_INDEX] = np.where(silent, 1.0, masks[OTHER_INDEX])
    return masks


def real_masks(
    mix_spec,
    stem_specs,
    exponent: float = 2.0,
    *,
    shared_stereo: bool = False,
) -> np.ndarray:
    """Ideal-ratio masks from ``|S|**exponent`` for each stem.

    Returns float32 masks of shape ``(4, bins, frames, channels)``.  Bins whose
    un-exponentiated ``|S|**2`` is numerically zero put all mass on ``other``.
    With ``shared_stereo`` the stem power is pooled across channels and the same
    mask is applied to both.
    """
    if not 0.0 < exponent < float("inf"):
        raise ValueError("exponent must be finite and positive")
    mix_spec = np.asarray(mix_spec)
    if mix_spec.ndim != 3:
        raise ValueError("mix_spec must have shape (bins, frames, channels)")
    stems = _stack(stem_specs, mix_spec.shape)

    # A large exponent can shrink an audible complex64 magnitude below the
    # float32 range (1e-5**16 == 1e-80), which would leave a silent-looking
    # denominator and NaN masks. Ratios are computed in float64 and only the
    # returned masks are narrowed.
    with np.errstate(over="ignore", under="ignore", invalid="ignore"):
        magnitudes = np.abs(stems).astype(np.float64)
        silence_power = np.square(magnitudes)
        power = magnitudes if exponent == 1.0 else np.power(magnitudes, exponent)
        if shared_stereo:
            power = _shared_power(power)
            silence_power = _shared_power(silence_power)
        masks = _normalise_masks(power, silence_power)
    if not np.isfinite(masks).all():
        raise ValueError("exponent produced non-finite masks")
    if shared_stereo:
        masks = np.broadcast_to(masks, (len(NI_ORDER),) + mix_spec.shape)
    return masks.astype(np.float32, copy=False)


def reconstruct(mix_spec, masks, n_fft: int, hop: int, length: int | None):
    """Apply masks to the mixture and return four float32 wave arrays."""
    mix_spec = np.asarray(mix_spec)
    estimates = []
    for i in range(np.asarray(masks).shape[0]):
        estimates.append(istft(mix_spec * masks[i], n_fft=n_fft, hop=hop, length=length))
    return estimates
