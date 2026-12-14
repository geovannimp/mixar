def test_zero_energy_bins_go_to_other():
    import numpy as np
    from stem_analysis.masks import real_masks
    mix = np.zeros((8, 3, 2), dtype=np.complex64)
    stems = [np.zeros_like(mix) for _ in range(4)]
    masks = real_masks(mix, stems, exponent=2.0)
    assert np.allclose(masks.sum(axis=0), 1.0)
    assert np.allclose(masks[2], 1.0)


def test_disjoint_bins_give_onehot_masks():
    import numpy as np
    from stem_analysis.masks import real_masks
    bins, frames = 128, 4
    mix = np.zeros((bins, frames, 2), dtype=np.complex64)
    stems = [np.zeros_like(mix) for _ in range(4)]
    for i in range(4):
        stems[i][i * 32:(i + 1) * 32] = 1.0 + 0.5j
        mix[i * 32:(i + 1) * 32] += stems[i][i * 32:(i + 1) * 32]
    masks = real_masks(mix, stems, exponent=2.0)
    for i in range(4):
        assert np.allclose(masks[i, i * 32:(i + 1) * 32], 1.0), f"stem {i}"
        others = np.ones(4, dtype=bool)
        others[i] = False
        for j in np.flatnonzero(others):
            assert np.allclose(masks[int(j), i * 32:(i + 1) * 32], 0.0)


def test_reconstruct_sums_back_to_mixture():
    import numpy as np
    from stem_analysis.masks import real_masks, reconstruct
    from stem_analysis.stft import stft
    rng = np.random.default_rng(5)
    stems = [rng.standard_normal((3000, 2)).astype(np.float32) * 0.1 for _ in range(4)]
    mix = np.sum(stems, axis=0, dtype=np.float32)
    mix_spec = stft(mix)
    stem_specs = [stft(stem) for stem in stems]
    masks = real_masks(mix_spec, stem_specs, exponent=2.0)
    estimates = reconstruct(mix_spec, masks, 4096, 1024, len(mix))
    assert len(estimates) == 4
    assert np.max(np.abs(np.sum(estimates, axis=0) - mix)) < 1e-5


def test_shared_stereo_pools_channels():
    import numpy as np
    from stem_analysis.masks import real_masks
    rng = np.random.default_rng(9)
    shape = (32, 3, 2)
    real = rng.standard_normal(shape)
    imag = rng.standard_normal(shape)
    mix = (real + 1j * imag).astype(np.complex64)
    stems = [mix * (0.1 + 0.2 * i) for i in range(4)]
    masks = real_masks(mix, stems, exponent=1.0, shared_stereo=True)
    assert masks.shape == (4, *shape)
    assert np.allclose(masks[..., 0], masks[..., 1])
    assert np.allclose(masks.sum(axis=0), 1.0)


def test_shared_stereo_exponent_applies_before_channel_mean():
    import numpy as np
    from stem_analysis.masks import real_masks

    stems = np.array([[0, 2], [1, 1], [0, 0], [0, 0]], dtype=np.complex64)
    stems = stems.reshape(4, 1, 1, 2)
    masks = real_masks(stems.sum(axis=0), stems, exponent=2.0, shared_stereo=True)
    np.testing.assert_allclose(
        masks[:, 0, 0], [[2 / 3, 2 / 3], [1 / 3, 1 / 3], [0, 0], [0, 0]]
    )


def test_silence_is_decided_on_unexponentiated_power():
    import numpy as np
    from stem_analysis.masks import NI_ORDER, real_masks

    vocals = NI_ORDER.index("vocals")
    other = NI_ORDER.index("other")
    stems = np.zeros((4, 1, 1, 1), dtype=np.complex64)
    stems[vocals, 0, 0, 0] = 0.1
    masks = real_masks(stems.sum(axis=0), stems, exponent=16.0)
    # |S|**16 == 1e-16 would look silent, but |S|**2 is clearly audible.
    assert masks[vocals, 0, 0, 0] == 1.0
    assert masks[other, 0, 0, 0] == 0.0


def test_complex64_ratio_power_does_not_underflow():
    import numpy as np
    from stem_analysis.masks import NI_ORDER, real_masks

    vocals = NI_ORDER.index("vocals")
    stems = np.zeros((4, 1, 1, 1), dtype=np.complex64)
    stems[vocals, 0, 0, 0] = 1e-5
    masks = real_masks(stems.sum(axis=0), stems, exponent=16.0)
    # 1e-5**16 underflows float32 to zero, but the bin is audible and the
    # exponentiated ratio must still be normalized in float64.
    assert np.isfinite(masks).all()
    assert masks[vocals, 0, 0, 0] == 1.0
    assert masks.sum(axis=0)[0, 0, 0] == 1.0


def test_real_masks_rejects_non_finite_exponents():
    import numpy as np
    import pytest
    from stem_analysis.masks import real_masks

    mix = np.zeros((1, 1, 1), dtype=np.complex64)
    stems = np.zeros((4, *mix.shape), dtype=mix.dtype)
    for exponent in (float("nan"), float("inf")):
        with pytest.raises(ValueError, match="exponent"):
            real_masks(mix, stems, exponent=exponent)


def test_real_masks_rejects_non_finite_results():
    import numpy as np
    import pytest
    from stem_analysis.masks import real_masks

    mix = np.ones((1, 1, 1), dtype=np.complex64)
    stems = np.full((4, *mix.shape), 0.1, dtype=mix.dtype)
    # These audible bins have zero powered energy after underflow.
    with pytest.raises(ValueError, match="non-finite"), np.errstate(all="raise"):
        real_masks(mix, stems, exponent=1024.0)
