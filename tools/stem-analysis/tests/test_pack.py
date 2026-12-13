import math

import numpy as np

from stem_analysis.pack import (
    apply_temporal_rate,
    compress,
    decompress,
    pack_masks,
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


def test_compress_without_level_is_identity():
    payload = b"stem-analysis" * 10
    assert compress(payload, None, False) == payload


def test_delta_and_zstd_round_trip():
    rng = np.random.default_rng(8)
    payload = rng.integers(0, 256, 4096, dtype=np.uint8).tobytes()
    assert compress(payload, None, True) != payload
    for level, delta in ((None, True), (1, False), (3, False), (3, True)):
        blob = compress(payload, level, delta)
        assert decompress(blob, level, delta) == payload


def test_repetitive_payload_compresses_smaller():
    payload = bytes(1024 * 1024)
    blob = compress(payload, 3, False)
    assert len(blob) < len(payload) // 100
    assert decompress(blob, 3, False) == payload


def test_apply_temporal_rate_keeps_constant_arrays():
    constant = np.full((3, 4, 8), 5, dtype=np.uint16)
    out = apply_temporal_rate(constant, 10.0, 40.0)
    assert out.shape == constant.shape
    assert np.array_equal(out, constant)


def test_apply_temporal_rate_interpolates_between_kept_frames():
    values = np.array([0.0, 4.0, 2.0, 8.0, 1.0, 6.0, 3.0, 9.0])
    coeffs = np.broadcast_to(values.reshape(1, 1, 8), (3, 1, 8)).copy()
    out = apply_temporal_rate(coeffs, 2.0, 8.0)
    expected = np.array([0.0, 0.25, 0.5, 0.75, 1.0, 11.0 / 3.0, 19.0 / 3.0, 9.0])
    assert out.shape == coeffs.shape
    assert np.allclose(out[0, 0, :], expected)
    assert np.array_equal(apply_temporal_rate(coeffs, 20.0, 8.0), coeffs)
