"""Synthetic release and validator checks. No network or third-party content."""
import json
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

corpus = runpy.run_path(str(Path(__file__).with_name("compatibility-corpus.py")))


class CorpusTests(unittest.TestCase):
    def test_assessment_is_independent_of_catalog(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "ghost.nar"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("install.txt", "type,ghost")
            for status, severity, expected in [
                ("supported", None, "pass"), ("supported", "warning", "partial"),
                ("experimental", None, "partial"), ("unavailable", None, "unsupported"),
                ("supported", "error", "fail"),
            ]:
                report = {"shioriAssessment": {"identifier": "fixture", "supportStatus": status},
                          "diagnostics": [{"severity": severity, "code": "test"}] if severity else []}
                with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0, json.dumps(report))):
                    result, reason = corpus["inspect_archive"](path, "ghost", set(), "mock")
                self.assertEqual(result, expected)
                self.assertIn("fixture / " + status + " / 照合外", reason)

    def test_misaka_catalog_id(self):
        origin = corpus["catalog_origin"]
        self.assertEqual(origin("misaka", {"misaka-native"}), "掲載（misaka-native）")
        self.assertEqual(origin("misaka", set()), "照合外")
        self.assertEqual(origin("yaya", {"yaya"}), "掲載")

    def test_multiple_is_not_a_download_error(self):
        def fetch(url, path, limit):
            path.write_text(json.dumps({"html_url": url, "assets": [{"name": "1.nar"}, {"name": "2.nar"}]}))
        with patch.dict(corpus["probe"].__globals__, fetch=fetch):
            row = corpus["probe"]("ghost", "owner/project", "owner", set(), "mock")
        self.assertEqual(row["status"], "multiple")
        rows = [row] + [dict(row, status=status, sha="a"*64) for status in ["pass", "partial", "unsupported", "fail"]]
        page = corpus["render"](rows, {"fixture"}, "build-hash", "catalog-hash")
        for value in ["owner 5件", "（multiple）が 1 件", "（download）が 0 件", "partial になったものは 2 件",
                      "unsupported 1 件", "build-hash", "catalog-hash", "実行試験は0件"]:
            self.assertIn(value, page)


if __name__ == "__main__":
    unittest.main()
