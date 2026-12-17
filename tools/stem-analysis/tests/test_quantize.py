import numpy as np
import pytest

from stem_analysis.quantize import dequantize_simplex, quantize_simplex


def test_simplex_quantization_is_exact_and_deterministic():
    rng = np.random.default_rng(7)
    w = rng.random((4, 64, 8, 2))
    w /= w.sum(axis=0, keepdims=True)
    for bits in (2, 4, 6, 8):
        coeffs = quantize_simplex(w, bits)
        assert coeffs.min() >= 0
        assert coeffs.max() <= 2**bits - 1
        assert (coeffs.sum(axis=0) < 2**bits).all()
        q = dequantize_simplex(coeffs, bits)
        assert np.allclose(q.sum(axis=0), 1.0, atol=1e-12)
        assert (q >= 0).all()
        assert np.array_equal(coeffs, quantize_simplex(w, bits))


def test_quantization_ties_award_the_extra_unit_to_the_earlier_stem():
    weights = np.array([0.5, 0.5, 0.0, 0.0])
    np.testing.assert_array_equal(quantize_simplex(weights, bits=2), [2, 1, 0])


@pytest.mark.parametrize("value", [np.nan, np.inf, -np.inf])
def test_quantization_rejects_non_finite_weights(value):
    weights = np.array([0.25, 0.25, 0.25, value])
    with pytest.raises(ValueError, match="finite"):
        quantize_simplex(weights, bits=2)


@pytest.mark.parametrize("total", [1.0 - 2e-6, 1.0 + 2e-6, 4.0])
def test_quantization_rejects_non_simplex_weights_per_bin(total):
    weights = np.full((4, 2), 0.25)
    weights[:, 1] *= total
    with pytest.raises(ValueError, match="sum"):
        quantize_simplex(weights, bits=2)


@pytest.mark.parametrize("total", [1.0 - 1e-6, 1.0 + 1e-6])
def test_quantization_accepts_weights_at_the_sum_tolerance(total):
    np.testing.assert_array_equal(
        quantize_simplex(np.array([total, 0.0, 0.0, 0.0]), bits=2), [3, 0, 0]
    )


def test_quantization_error_is_within_one_step():
    rng = np.random.default_rng(13)
    w = rng.random((4, 128))
    w /= w.sum(axis=0, keepdims=True)
    for bits in (4, 6, 8):
        q = dequantize_simplex(quantize_simplex(w, bits), bits)
        assert np.max(np.abs(q - w)) <= 1.0 / (2**bits - 1) + 1e-12


def test_zero_bits_is_other_only():
    w = np.full((4, 5), 0.25)
    coeffs = quantize_simplex(w, 0)
    assert coeffs.dtype == np.uint16
    assert (coeffs == 0).all()
    q = dequantize_simplex(coeffs, 0)
    assert np.allclose(q[:3], 0.0)
    assert np.allclose(q[3], 1.0)
    assert (q >= 0).all()
    assert np.allclose(q.sum(axis=0), 1.0, atol=1e-12)


def test_dequantized_fourth_weight_is_zero_at_exact_integer_budget():
    coeffs = np.array([66, 132, 57], dtype=np.uint16)
    weights = dequantize_simplex(coeffs, bits=8)
    assert weights[3] == 0.0
    assert (weights >= 0.0).all()
