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
