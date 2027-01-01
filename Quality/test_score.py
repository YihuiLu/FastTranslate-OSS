import json
import unittest

import score


class BenchmarkTests(unittest.TestCase):
    def setUp(self):
        self.corpus = json.loads(score.CASES.read_text(encoding="utf-8"))
        self.rows = [dict(model="test", id=c["id"], output=c["reference"], latency_ms=15)
                     for c in self.corpus["text"]]

    def test_reference_pairs_and_benchmark_integrity(self):
        samples = self.corpus["text"]
        self.assertGreaterEqual(len({item["source"] for item in samples}), 200)
        self.assertEqual({item["target"] for item in samples}, {"en", "zh"})
        self.assertEqual(sum(item["smoke"] for item in samples), 12)
        self.assertGreaterEqual(len({item["category"] for item in samples}), 10)
        metrics = score.evaluate(self.rows, self.corpus, scope="all")["test"]["translation"]["overall"]
        self.assertEqual(metrics["review"], {})
        self.assertEqual(metrics["terms"]["percent"], 100)
        self.assertGreater(metrics["terms"]["total"], 50)
        self.assertEqual(metrics["first_ms"], {"n": 0})

    def test_errors_and_empty_results_not_counted_as_success(self):
        a, b, c = self.rows[:3]
        a.update(error="timeout", output="partial")
        b.update(output=" ")
        report = score.evaluate([a, b, c], self.corpus)
        results = report["test"]["translation"]
        self.assertEqual(results["coverage"]["count"], 3)
        self.assertEqual(results["overall"]["availability"]["count"], 1)
        self.assertEqual(results["overall"]["latency_ms"]["n"], 1)
        self.assertIn("1/3", score.markdown(report))

    def test_flags_dropped_terms_numbers_emoji_and_wrong_direction(self):
        bad = {"t025": "请调到 53 毫米。", "t049": "Set the output voltage to 120 V.",
               "t121": "Okay, I'll check."}
        rows = [dict(row, output=bad[row["id"]]) for row in self.rows if row["id"] in bad]
        review = score.evaluate(rows, self.corpus)["test"]["translation"]["overall"]["review"]
        self.assertEqual(set(review["t025"]), {"target_script", "numbers", "protected", "terms"})
        self.assertEqual(set(review["t049"]), {"numbers", "protected"})
        self.assertEqual(review["t121"], ["emoji_order"])
        self.assertNotEqual(score.digits("-20.5 °C"), score.digits("20.5 °C"))
        self.assertNotEqual(score.digits("0.50"), score.digits("0.5"))
        self.assertNotEqual(score.digits("10 10"), score.digits("10"))

    def test_app_detects_added_emoji_outside_the_reference_vocabulary(self):
        row = dict(self.rows[0], review=["表情"], output=self.rows[0]["output"] + "😂")
        report = score.evaluate([row], self.corpus)
        self.assertEqual(report["test"]["translation"]["overall"]["review"][row["id"]], ["emoji_order"])

    def test_rejects_duplicates_incomplete_scope_and_invalid_timing(self):
        a = self.rows[0]
        for rows in ([], [a, a], [dict(a, id="absent")], [dict(a, latency_ms=-1)],
                     [dict(a, first_ms=17)], [dict(a, latency_ms=float("nan"))]):
            with self.assertRaises(ValueError):
                score.evaluate(rows, self.corpus)
        with self.assertRaises(ValueError):
            score.evaluate([a], self.corpus, scope="smoke")
        self.assertEqual(score.distribution(range(1, 21)), {"n": 20, "p50": 10.5, "p95": 19})

    def test_speech_error_rates_include_missing_outputs(self):
        clips = [
            dict(id="zh1", language="zh", noise="clean", source="你好！"),
            dict(id="zh2", language="zh", noise="clean", source="没问题。"),
            dict(id="en1", language="en", noise="office", source="I’ll call tomorrow."),
        ]
        results = [dict(id=item["id"], output=output, model="demo", latency_ms=10)
                   for item, output in zip(clips, ("你好", "", "I'll call today"))]
        speech = score.evaluate(results, self.corpus, clips, scope="all")["demo"]["speech"]
        self.assertEqual(speech["zh_clean"]["cer"], score.share(3, 5))
        self.assertEqual(speech["en_office"]["wer"], score.share(1, 3))
        self.assertEqual(speech["zh_clean"]["review"], ["zh2"])


if __name__ == "__main__":
    unittest.main()
