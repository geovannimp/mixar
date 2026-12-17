import numpy as np
import pytest

from stem_analysis.bands import band_edges, interpolate_bands, to_band_powers


def test_band_edges_are_strict_and_span_all_bins():
    for bands in (32, 64, 128, 256, 512):
        edges = band_edges(2049, bands)
        assert len(edges) == bands + 1
        assert edges[0] == 0 and edges[-1] == 2049
        assert (np.diff(edges) > 0).all()


def test_band_edges_linear_and_full_resolution():
    assert np.array_equal(band_edges(8, 4, mode="linear"), [0, 2, 4, 6, 8])
    assert np.array_equal(band_edges(16, 16), np.arange(17))
    with pytest.raises(ValueError):
        band_edges(4, 8)
    with pytest.raises(ValueError):
        band_edges(8, 4, mode="mel")
    with pytest.raises(ValueError):
        band_edges(16, 16, mode="mel")


def test_band_powers_sum_each_bin_interval():
    rng = np.random.default_rng(3)
    power = rng.random((4, 2049, 10, 2))
    edges = band_edges(2049, 128)
    banded = to_band_powers(power, edges)
    assert banded.shape == (4, 128, 10, 2)
    np.testing.assert_allclose(banded, np.add.reduceat(power, edges[:-1], axis=1))


def test_interpolate_bands_constant_repeats_and_linear_uses_centers():
    edges = np.array([0, 2, 5, 8])
    band_values = np.array([10.0, 20.0, 30.0])
    values = np.broadcast_to(band_values.reshape(1, 3, 1), (4, 3, 5)).copy()

    constant = interpolate_bands(values, edges, 8, mode="constant")
    expected = np.broadcast_to(
        np.array([10.0, 10.0, 20.0, 20.0, 20.0, 30.0, 30.0, 30.0]).reshape(1, 8, 1),
        (4, 8, 5),
    )
    assert np.array_equal(constant, expected)

    linear = interpolate_bands(values, edges, 8)
    expected_bins = np.array(
        [10.0, 12.0, 16.0, 20.0, 70.0 / 3.0, 80.0 / 3.0, 30.0, 30.0]
    )
    assert linear.shape == (4, 8, 5)
    for band in range(4):
        assert np.allclose(linear[band, :, 0], expected_bins)


@pytest.mark.parametrize("mode", ["linear", "constant"])
def test_full_resolution_interpolation_preserves_one_hot_masks(mode):
    one_hot = np.eye(4, dtype=np.float32).reshape(4, 4, 1, 1)
    expanded = interpolate_bands(one_hot, band_edges(4, 4), 4, mode=mode)
    np.testing.assert_array_equal(expanded, one_hot)
    assert expanded is one_hot


def test_interpolate_two_bands_into_a_bounded_monotonic_ramp():
    expanded = interpolate_bands(np.array([0.2, 0.8]), np.array([0, 3, 6]), 6)
    assert (np.diff(expanded) >= 0.0).all()
    assert ((expanded >= 0.2) & (expanded <= 0.8)).all()
    np.testing.assert_allclose(expanded, [0.2, 0.2, 0.4, 0.6, 0.8, 0.8])


@pytest.mark.parametrize("bands", [1, 2, 4])
def test_interpolation_rejects_unknown_modes(bands):
    with pytest.raises(ValueError, match="interpolation mode"):
        interpolate_bands(np.ones(bands), band_edges(4, bands), 4, mode="liner")


@pytest.mark.parametrize("bands", [2, 4])
def test_interpolation_rejects_non_floating_values(bands):
    with pytest.raises(ValueError, match="floating point"):
        interpolate_bands(np.arange(bands), band_edges(4, bands), 4)
