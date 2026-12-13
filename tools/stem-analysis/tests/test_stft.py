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
    x = np.ones(1000, dtype=np.float32)
    y = istft(stft(x), length=len(x))
    assert y.shape == (1000, 1)
