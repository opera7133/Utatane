"""Probe public GitHub release archives without executing downloaded code."""
import argparse
import datetime
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


def fetch(url, file, limit):
    proc = subprocess.run(["curl", "-q", "-sSL", "--proto", "=https", "-f",
                           "--max-time", "45", "--max-filesize", str(limit),
                           "-o", str(file), "-w", "%{http_code}", url],
                          capture_output=True, text=True)
    if proc.returncode:
        raise ValueError("容量上限" if proc.returncode == 63 else f"HTTP {proc.stdout} / curl {proc.returncode}")


def inspect_archive(path, kind, catalog, validator):
    if kind != "ghost":
        # Limit the non-ghost probe to metadata. Never extract paths from the ZIP.
        with zipfile.ZipFile(path) as z:
            info = next((i for i in z.infolist() if i.filename.lower() == "install.txt"), None)
            if info and info.file_size < 65536:
                fields = z.read(info).decode("ascii", "ignore").lower().splitlines()
                if any(re.fullmatch(r"\s*type\s*,\s*" + kind + r"\s*", line) for line in fields):
                    return "partial", "install.txt の種別のみ確認"
            return "partial", "種別判定不可"
    p = subprocess.run([validator, "--archive", "--json", str(path)], capture_output=True, timeout=35)
    report = json.loads(p.stdout)
    errors = [d["code"] for d in report["diagnostics"] if d["severity"] == "error"]
    if errors:
        return "fail", errors[0]
    shiori = report.get("shioriAssessment") or {}
    module = shiori.get("identifier", "")
    status = shiori.get("supportStatus")
    if status == "unavailable":
        return "unsupported", "SHIORI 利用不可"
    detail = module if module in catalog else "カタログ照合外"
    if shiori.get("provisioning") == "builtin":
        detail = "内蔵"
    warnings = [d["code"] for d in report["diagnostics"]]
    if warnings:
        detail += " / " + warnings[0]
    return ("pass" if status == "supported" and not warnings else "partial"), detail


def probe(kind, repo, author, catalog, validator):
    url = "https://github.com/" + repo + "/releases/latest"
    result = dict(repo=repo, author=author, kind=kind, url=url, sha="", status="download", runtime="未実施")
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        try:
            fetch("https://api.github.com/repos/" + repo + "/releases/latest", tmp / "release", 2_000_000)
            release = json.loads((tmp / "release").read_bytes())
            assets = [a for a in release["assets"] if a["name"].lower().endswith(".nar")]
            if len(assets) != 1:
                raise ValueError(f"NAR {len(assets)}件")
            asset = assets[0]
            link = asset["browser_download_url"]
            if not link.startswith("https://github.com/" + repo + "/releases/download/"):
                raise ValueError("URL要確認")
            result["url"] = release["html_url"]
            if asset["size"] > 32 * 1024**2:
                raise ValueError("32 MiB 超")
            path = tmp / "sample.nar"
            fetch(link, path, 32 * 1024**2)
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if path.stat().st_size != asset["size"] or (asset.get("digest") and asset["digest"] != "sha256:" + digest):
                raise ValueError("サイズまたはハッシュ不一致")
            result["sha"] = digest
            result["status"] = "fail"
            result["status"], result["reason"] = inspect_archive(path, kind, catalog, validator)
        except (zipfile.BadZipFile, subprocess.TimeoutExpired, json.JSONDecodeError, RuntimeError) as exc:
            result["reason"] = type(exc).__name__
        except ValueError as exc:
            result["reason"] = str(exc)
    return result


def render(rows, catalog):
    counts = {status: sum(r["status"] == status for r in rows)
              for status in ("pass", "partial", "unsupported", "fail")}
    downloads = sum(bool(r["sha"]) for r in rows)
    ghosts = [r for r in rows if r["kind"] == "ghost" and r["sha"]]
    checked = sum(r["status"] != "fail" for r in ghosts)
    lines = ["# 公開NARの互換性調査", "",
             f'{datetime.date.today()} に公開リリースを検査。取得 {downloads}/{len(rows)} 件。取得したゴーストの静的検査でエラーなし {checked}/{len(ghosts)} 件（警告ありを含む）。実行試験は0件で成功率は未算出。', "",
             f'取得した{downloads}件の静的判定は pass {counts["pass"]} 件、partial {counts["partial"]} 件、unsupported {counts["unsupported"]} 件、fail {counts["fail"]} 件です。', "",
             "今回の栞照合対象は " + "、".join(sorted(catalog)) + " です。照合外は未導入・非対応を意味するものではありません。", "",
             "配布元の偏りがある標本です。作者欄は配布者のアカウントと確認できた共同制作者です。バルーン・プラグインの確認範囲は種別のみです。", "",
             "download は取得に至らなかったもの、fail は検査エラー、unsupported は栞が利用不可、partial は警告・実験対応・判定保留を含みます。pass は対応候補の栞で静的検査に警告もない場合です。モジュール名は指定したカタログとの照合結果です。", "",
             "再検査はリポジトリ直下で Swift の utatane-validate をビルドし、隣に utatane-modules を置いて python3 Scripts/compatibility-corpus.py を実行します。既定は開発中の全定義で、照合範囲を固定するには --catalog で任意の index.json を指定できます。最新版の単一NARが対象です。取得ファイルは一時領域で検査後に削除されます。", "",
             "| 配布ページ | 作者・配布者 | 種別 | 判定 | 栞・理由 | SHA-256 |", "| --- | --- | --- | --- | --- | --- |"]
    for r in rows:
        sha = " ".join(re.findall(r".{16}", r["sha"])) or "—"
        lines.append(f'| [{r["repo"]}]({r["url"]}) | {r["author"]} | {r["kind"]} | {r["status"]} | {r["reason"]} | {sha} |')
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--catalog", type=Path, default=Path("../utatane-modules/catalog/modules"))
    parser.add_argument("--validator", type=Path, default=Path("packages/.build/debug/utatane-validate"))
    parser.add_argument("--output", type=Path, default=Path("Docs/Support/Corpus.md"))
    args = parser.parse_args()
    modules = (json.loads(args.catalog.read_text())["modules"] if args.catalog.is_file()
               else [json.loads(p.read_text()) for p in args.catalog.glob("*.json")])
    catalog = {m["id"] for m in modules if "shiori" in m["kinds"]}
    if not catalog:
        parser.error("SHIORI catalog missing")
    rows = []
    for line in Path(__file__).with_name("compatibility-targets.tsv").read_text().splitlines():
        kind, repo, author = line.split("\t")
        assert re.fullmatch(r"[\w.-]+/[\w.-]+", repo)
        rows.append(probe(kind, repo, author, catalog, args.validator))
        print(json.dumps(rows[-1], ensure_ascii=False), flush=True)
    if not rows or sum(bool(r["sha"]) for r in rows) * 2 < len(rows):
        parser.error("Fewer than half of the releases downloaded. Keeping previous report.")
    args.output.write_text(render(rows, catalog))
