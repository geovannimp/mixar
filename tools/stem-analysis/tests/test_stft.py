def test_stft_istft_roundtrip():
    import numpy as np
    from stem_analysis.stft import istft, stft
    rng = np.random.default_rng(0)
    x = rng.standard_normal((44100, 2)).astype(np.float32) * 0.1
    y = istft(stft(x), length=len(x))
    assert y.shape == x.shape
    assert np.max(np.abs(y - x)) < 1e-5


def test_stft_handles_mono_and_short_input():
    from stem_analysis.stft import istft, stft
    import numpy as np
    x = np.linspace(-1.0, 1.0, 1000, dtype=np.float32)
    y = istft(stft(x), length=len(x))
    assert y.shape == (1000, 1)
    np.testing.assert_allclose(y[:, 0], x, atol=1e-5, rtol=0.0)


def test_stft_and_istft_require_at_least_half_overlap():
    import numpy as np
    import pytest
    from stem_analysis.stft import istft, stft

    x = np.ones(8, dtype=np.float32)
    with pytest.raises(ValueError, match="hop"):
        stft(x, n_fft=8, hop=8)
    spec = stft(x, n_fft=8, hop=4)
    with pytest.raises(ValueError, match="hop"):
        istft(spec, n_fft=8, hop=8, length=len(x))
    np.testing.assert_allclose(
        istft(spec, n_fft=8, hop=4, length=len(x))[:, 0], x, atol=1e-6
    )
