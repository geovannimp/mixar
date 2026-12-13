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


def test_band_powers_preserve_total_power():
    rng = np.random.default_rng(3)
    power = rng.random((4, 2049, 10, 2))
    edges = band_edges(2049, 128)
    banded = to_band_powers(power, edges)
    assert banded.shape == (4, 128, 10, 2)
    assert np.allclose(banded.sum(axis=1), power.sum(axis=1))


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
        [10.0, 10.0, 14.0, 18.0, 65.0 / 3.0, 25.0, 85.0 / 3.0, 30.0]
    )
    assert linear.shape == (4, 8, 5)
    for band in range(4):
        assert np.allclose(linear[band, :, 0], expected_bins)
