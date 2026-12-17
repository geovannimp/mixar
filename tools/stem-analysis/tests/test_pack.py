import math

import numpy as np
import pytest

from stem_analysis.pack import (
    apply_delta,
    compress,
    decimate_frames,
    decompress,
    interpolate_frames,
    pack_masks,
    undo_delta,
    unpack_masks,
)

BITS = (2, 4, 6, 8)


def test_pack_round_trip_and_size():
    rng = np.random.default_rng(5)
    for bits in BITS:
        coeffs = rng.integers(0, 1 << bits, size=(3, 7, 11, 2), dtype=np.uint16)
        payload = pack_masks(coeffs, bits)
        count = coeffs.size // 3
        assert len(payload) == math.ceil(3 * bits * count / 8)
        unpacked = unpack_masks(payload, count, bits)
        assert unpacked.shape == (3, count)
        assert np.array_equal(unpacked.reshape(coeffs.shape), coeffs)


def test_pack_is_msb_first_per_tile():
    coeffs = np.array([[1], [2], [3]], dtype=np.uint16)
    payload = pack_masks(coeffs, 2)
    assert payload == bytes([0b01_10_11_00])
    assert np.array_equal(unpack_masks(payload, 1, 2), coeffs)


def test_zero_bits_is_empty():
    coeffs = np.zeros((3, 5), dtype=np.uint16)
    assert pack_masks(coeffs, 0) == b""
    assert np.array_equal(unpack_masks(b"", 5, 0), coeffs)


@pytest.mark.parametrize("value", [1, -1, np.nan])
def test_zero_bits_rejects_nonzero_coefficients(value):
    with pytest.raises(ValueError, match="coefficients"):
        pack_masks(np.array([0, value, 0]), 0)


@pytest.mark.parametrize("value", [1.5, -0.5])
def test_pack_rejects_fractional_coefficients(value):
    with pytest.raises(ValueError, match="coefficients must be integers"):
        pack_masks(np.array([[value], [0.0], [0.0]]), 4)


def test_compress_without_level_is_identity():
    payload = b"stem-analysis" * 10
    assert compress(payload, None) == payload


def test_zstd_round_trip():
    rng = np.random.default_rng(8)
    payload = rng.integers(0, 256, 4096, dtype=np.uint8).tobytes()
    for level in (1, 3, 6):
        assert decompress(compress(payload, level), level) == payload


def test_temporal_delta_wraps_and_round_trips_each_stream():
    for bits in (2, 4, 8):
        limit = (1 << bits) - 1
        coeffs = np.zeros((3, 2, 4, 2), dtype=np.uint16)
        coeffs[2, 1, :, 0] = [limit, 0, limit, limit]
        coeffs[0, 0, :, 1] = [1, 1, 0, 0]
        expected = np.zeros_like(coeffs)
        expected[2, 1, :, 0] = [limit, 1, limit, 0]
        expected[0, 0, :, 1] = [1, 0, limit, 0]
        delta = apply_delta(coeffs, bits)
        np.testing.assert_array_equal(delta, expected)
        np.testing.assert_array_equal(undo_delta(delta, bits), coeffs)


def test_repetitive_payload_compresses_smaller():
    payload = bytes(1024 * 1024)
    blob = compress(payload, 3)
    assert len(blob) < len(payload) // 100
    assert decompress(blob, 3) == payload


def test_decimate_frames_keeps_every_step():
    values = np.arange(10, dtype=np.float32).reshape(1, 1, 10)
    stored = decimate_frames(values, 3)
    assert stored.shape[-1] == math.ceil(10 / 3)
    assert np.array_equal(stored[0, 0], [0.0, 3.0, 6.0, 9.0])


def test_interpolate_frames_restores_constant_arrays():
    constant = np.full((3, 4, 8), 5, dtype=np.uint16)
    stored = decimate_frames(constant, 2)
    out = interpolate_frames(stored, 8, keep_every=2)
    assert out.shape == constant.shape
    assert np.array_equal(out, constant)


def test_interpolate_frames_linearly_fills_a_decimated_sequence():
    values = np.array([0.0, 4.0, 2.0, 8.0, 1.0, 6.0, 3.0, 9.0])
    coeffs = np.broadcast_to(values.reshape(1, 1, 8), (3, 1, 8)).copy()
    stored = decimate_frames(coeffs, 2)
    out = interpolate_frames(stored, 8, keep_every=2)
    expected = np.array([0.0, 1.0, 2.0, 1.5, 1.0, 2.0, 3.0, 3.0])
    assert out.shape == coeffs.shape
    assert np.allclose(out[0, 0, :], expected)


def test_interpolate_frames_without_stride_spreads_samples_evenly():
    stored = np.array([[0.0, 10.0, 20.0]])
    out = interpolate_frames(stored, 5)
    assert np.allclose(out[0], [0.0, 5.0, 10.0, 15.0, 20.0])
