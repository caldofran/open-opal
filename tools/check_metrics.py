"""Synthetic F0-04 checks. No devices or telemetry."""
import unittest

MS = 1_000_000  # Inputs use nanoseconds.


def p95_ns(captures, deliveries):
    """Match timestamps on (session, frame). Count each valid key once."""
    values = sorted(
        end - captures[key]
        for key, end in deliveries.items()
        if key in captures and end >= captures[key]
    )
    n = len(values)
    if not n:
        return None, 0
    rank = (95 * n + 99) // 100
    return values[rank - 1], n


def classify_gap(duration_ns, *, induced=False):
    if duration_ns is None:
        return "unmeasured"
    if induced:
        return "recovery"
    return "fail" if duration_ns > 1_000 * MS else "pass"


class Protocol(unittest.TestCase):
    def test_p95_unordered(self):
        captures = {(1, i): i * 33 * MS for i in range(1, 101)}
        deliveries = {k: captures[k] + k[1] * MS for k in reversed(captures)}
        self.assertEqual(p95_ns(captures, deliveries), (95 * MS, 100))

    def test_round_up(self):
        captures = {(1, i): 0 for i in range(3)}
        deliveries = {(1, i): (i + 1) * MS for i in range(3)}
        self.assertEqual(p95_ns(captures, deliveries), (3 * MS, 3))

    def test_other_session_and_invalid_timestamp(self):
        captures = {(1, 1): 10, (1, 2): 20}
        deliveries = {(2, 1): 30, (1, 2): 19}
        self.assertEqual(p95_ns(captures, deliveries), (None, 0))

    def test_threshold_and_recovery(self):
        self.assertEqual(classify_gap(1_000 * MS), "pass")
        self.assertEqual(classify_gap(1_100 * MS), "fail")
        self.assertEqual(classify_gap(1_100 * MS, induced=True), "recovery")
        self.assertEqual(classify_gap(None), "unmeasured")


if __name__ == "__main__":
    unittest.main()
