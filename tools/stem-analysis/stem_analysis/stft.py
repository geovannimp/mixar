"""Short-time Fourier transform used by the real-mask reference.

The transform is an unscaled periodic-Hann STFT with sqrt-window analysis and
synthesis.  Both sides use the same window, so the window product in the
overlap-add is the plain Hann window and ``istft`` divides by the accumulated
weight, making the pair an exact inverse (up to float32 rounding).

Frames are centered by reflecting ``n_fft // 2`` samples on each side.  The
frame count is rounded up so that every input sample is covered, which keeps
``istft(..., length=n)`` exact even when ``n`` is not a multiple of ``hop``.
"""

from functools import lru_cache

import numpy as np


@lru_cache(maxsize=8)
def _sqrt_window(n_fft: int) -> np.ndarray:
    """Periodic Hann window, square-rooted for analysis/synthesis symmetry."""
    phase = 2.0 * np.pi * np.arange(n_fft, dtype=np.float64) / n_fft
    window = np.sqrt(0.5 - 0.5 * np.cos(phase)).astype(np.float32)
    window.flags.writeable = False
    return window


def _as_channels(x: np.ndarray, name: str) -> np.ndarray:
    x = np.asarray(x, dtype=np.float32)
    if x.ndim == 1:
        x = x[:, None]
    if x.ndim != 2:
        raise ValueError(f"{name} must have shape (frames,) or (frames, channels)")
    return x


def stft(x, n_fft: int = 4096, hop: int = 1024) -> np.ndarray:
    """Return a complex64 STFT of shape ``(bins, frames, channels)``.

    A 1-D input is treated as a single channel.
    """
    if not 0 < hop <= n_fft // 2:
        raise ValueError("hop must be positive and at most half n_fft")
    x = _as_channels(x, "x")
    n_samples, channels = x.shape
    bins = n_fft // 2 + 1
    if n_samples == 0:
        return np.zeros((bins, 0, channels), dtype=np.complex64)

    pad = n_fft // 2
    mode = "reflect" if n_samples > pad else "constant"
    padded = np.pad(x, ((pad, pad), (0, 0)), mode=mode)

    n_frames = 1 + (n_samples + hop - 1) // hop
    needed = (n_frames - 1) * hop + n_fft
    if padded.shape[0] < needed:
        padded = np.pad(padded, ((0, needed - padded.shape[0]), (0, 0)))

    windows = np.lib.stride_tricks.sliding_window_view(padded, n_fft, axis=0)[::hop]
    windowed = windows[:n_frames] * _sqrt_window(n_fft)
    spec = np.fft.rfft(windowed, n=n_fft, axis=-1)
    return np.ascontiguousarray(spec.transpose(2, 0, 1), dtype=np.complex64)


def istft(
    spec,
    n_fft: int = 4096,
    hop: int = 1024,
    length: int | None = None,
) -> np.ndarray:
    """Invert :func:`stft`; returns float32 ``(frames, channels)``.

    ``length`` trims the centered output to that many samples, padding with
    zeros when the reconstruction is shorter.
    """
    if not 0 < hop <= n_fft // 2:
        raise ValueError("hop must be positive and at most half n_fft")
    spec = np.asarray(spec)
    if spec.ndim == 2:
        spec = spec[..., None]
    if spec.ndim != 3:
        raise ValueError("spec must have shape (bins, frames, channels)")
    _, n_frames, channels = spec.shape

    if n_frames == 0:
        out = np.zeros((0, channels), dtype=np.float32)
    else:
        frames = np.fft.irfft(spec.transpose(1, 0, 2), n=n_fft, axis=1)
        frames = frames.astype(np.float32) * _sqrt_window(n_fft)[None, :, None]
        span = (n_frames - 1) * hop + n_fft
        out = np.zeros((span, channels), dtype=np.float32)
        weight = np.zeros(span, dtype=np.float32)
        window = _sqrt_window(n_fft) ** 2
        for i in range(n_frames):
            start = i * hop
            out[start:start + n_fft] += frames[i]
            weight[start:start + n_fft] += window
        weight = np.maximum(weight, 1e-12)
        out /= weight[:, None]
        pad = n_fft // 2
        out = out[pad:span - pad]

    if length is not None:
        if length < 0:
            raise ValueError("length must be non-negative")
        if out.shape[0] >= length:
            out = out[:length]
        else:
            out = np.pad(out, ((0, length - out.shape[0]), (0, 0)))
    return out
