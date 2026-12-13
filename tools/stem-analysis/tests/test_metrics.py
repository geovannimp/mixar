import numpy as np
import pytest

from stem_analysis.metrics import sdr_db, si_snr_db


def test_sdr_and_si_snr():
    x = np.sin(np.arange(4800, dtype=np.float32) * 0.01)
    assert si_snr_db(x, x) == 200.0
    assert si_snr_db(x, x * 2.0) == 200.0
    assert si_snr_db(x, np.zeros_like(x)) < 0.0
    assert sdr_db(x, x) == 200.0
    assert si_snr_db(x[:10], x) is None


def test_si_snr_ignores_constant_offsets_but_sdr_does_not():
    reference = np.array([3.0, 1.0, 3.0, 1.0])
    estimate = np.array([4.5, 2.5, 3.5, 1.5])
    shifted = estimate + 8.0
    for candidate in (estimate, shifted):
        assert si_snr_db(reference, candidate) == pytest.approx(6.020599913279624)
    assert sdr_db(reference, shifted) < sdr_db(reference, estimate)


def test_si_snr_caps_a_1e_minus_13_relative_residual():
    reference = np.array([1.0, -1.0, 1.0, -1.0])
    noise = np.sqrt(1e-13) * np.array([1.0, 1.0, -1.0, -1.0])
    assert si_snr_db(reference, reference + noise) == 200.0


@pytest.mark.parametrize("score", [sdr_db, si_snr_db])
def test_metrics_reject_nan_estimate(score):
    ref = np.array([-1.0, 1.0])
    assert score(ref, np.full_like(ref, np.nan)) is None


def test_sdr_for_quiet_underestimated_reference():
    ref = np.array([-1e-3, 1e-3])
    assert sdr_db(ref, 0.3 * ref) == pytest.approx(3.1, abs=0.01)


@pytest.mark.parametrize("score", [sdr_db, si_snr_db])
def test_metrics_use_relative_error_floor_for_quiet_reference(score):
    ref = 1e-3 * np.array([1.0, -1.0, 1.0, -1.0])
    noise = 2e-7 * np.array([1.0, 1.0, -1.0, -1.0])
    assert score(ref, ref + noise) == pytest.approx(73.9794, abs=1e-4)
