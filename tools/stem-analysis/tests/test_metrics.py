def test_sdr_and_si_snr():
    import numpy as np
    from stem_analysis.metrics import si_snr_db, sdr_db
    x = np.sin(np.arange(4800, dtype=np.float32) * 0.01)
    assert si_snr_db(x, x) == 200.0
    assert si_snr_db(x, x * 2.0) == 200.0
    assert si_snr_db(x, np.zeros_like(x)) < 0.0
    assert sdr_db(x, x) == 200.0
    assert si_snr_db(x[:10], x) is None
