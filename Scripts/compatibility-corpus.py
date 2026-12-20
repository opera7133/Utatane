"""Probe public GitHub release archives without executing downloaded code."""
import argparse
from collections import Counter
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


def catalog_origin(module, catalog):
    if module in catalog:
        return "掲載"
    # See GhostModuleRequirements for the catalog ID of the native Misaka module.
    if module == "misaka" and "misaka-native" in catalog:
        return "掲載（misaka-native）"
    return "照合外"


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
    shiori = report.get("shioriAssessment") or {}
    module = shiori.get("identifier") or "未識別"
    status = shiori.get("supportStatus") or "unknown"
    origin = "内蔵" if shiori.get("execution") == "builtIn" else catalog_origin(module, catalog)
    detail = f"{module} / {status} / {origin}"
    errors = [d["code"] for d in report["diagnostics"] if d["severity"] == "error"]
    warnings = [d["code"] for d in report["diagnostics"] if d["severity"] == "warning"]
    if errors:
        return "fail", detail + " / " + errors[0]
    if status == "unavailable":
        return "unsupported", detail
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
            result["url"] = release["html_url"]
            if len(assets) > 1:
                result.update(status="multiple", reason=f"NAR {len(assets)}件のため選定対象外")
                return result
            if not assets:
                raise ValueError(f"NAR {len(assets)}件")
            asset = assets[0]
            link = asset["browser_download_url"]
            if not link.startswith("https://github.com/" + repo + "/releases/download/"):
                raise ValueError("URL要確認")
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


def revision(directory):
    result = subprocess.run(["git", "-C", directory, "rev-parse", "HEAD"], capture_output=True, text=True)
    return result.stdout.strip() or "不明"


def render(rows, catalog, validator_revision, catalog_source):
    counts = Counter(r["status"] for r in rows)
    owners = Counter(r["repo"].split("/")[0] for r in rows)
    downloads = sum(bool(r["sha"]) for r in rows)
    ghosts = [r for r in rows if r["kind"] == "ghost" and r["sha"]]
    checked = sum(r["status"] in {"pass", "partial"} for r in ghosts)
    lines = ["# 公開NARの互換性調査", "",
             f'{datetime.date.today()} に配布元 {len(rows)} 件を調査し、{downloads} 件を取得しました。NARが複数あり選定対象外（multiple）が {counts["multiple"]} 件、取得失敗（download）が {counts["download"]} 件です。', "",
             f'取得したゴースト {len(ghosts)} 件のうち、静的検査で pass または partial になったものは {checked} 件です。実行試験は0件で、起動や会話の成功率は未算出です。', "",
             f'全種別の取得分 {downloads} 件の内訳は pass {counts["pass"]} 件、partial {counts["partial"]} 件、unsupported {counts["unsupported"]} 件、fail {counts["fail"]} 件です。', "",
             "## 対象と判定方法", "",
             "公開配布一覧とGitHubの ukagaka-ghost トピックから、リリースでNARを配布する候補を選び、Scripts/compatibility-targets.tsv に固定しました。配布者に偏りがあるため、全作品の互換率を示す標本ではありません。", "",
             "配布者別の候補数は " + "、".join(f"{k} {v}件" for k, v in owners.most_common()) + " です。作者欄には確認できた共同制作者も記載しています。", "",
             "pass はバリデータの supportStatus が supported で、エラーも警告もないゴーストです。partial は警告・実験対応・判定保留、unsupported は栞が利用不可、fail は検査エラーです。バルーンとプラグインは install.txt の種別のみを調べ、partial に含めます。", "",
             "栞の欄は識別子、supportStatus、カタログ照合結果の順です。掲載と照合外は識別子の照合による参考情報（misaka は misaka-native も対象）で、pass の条件には含みません。照合対象は " + "、".join(sorted(catalog)) + " です。", "",
             "## 再検査の条件", "",
             f"- バリデータのビルド情報　{validator_revision}",
             f"- カタログ　{catalog_source}",
             "- 各配布元の実行時点での最新リリースで、NARが1件かつ32 MiB以下の場合に取得します。表のリンクとSHA-256で検査時の版を確認できます。検査後に一時ファイルを削除します。", "",
             "標準の再検査では、隣に utatane-modules を置き、上記のリビジョンを用意して次のコマンドを実行します。配布内容が更新されると結果も変わります。", "",
             "~~~sh", "swift build --package-path packages --product utatane-validate", "python3 Scripts/compatibility-corpus.py --catalog ../utatane-modules/catalog/modules", "~~~", "",
             "| 配布ページ | 作者・配布者 | 種別 | 判定 | 栞・理由 | SHA-256 |", "| --- | --- | --- | --- | --- | --- |"]
    for r in rows:
        sha = " ".join(re.findall(r".{16}", r["sha"])) or "—"
        lines.append(f'| [{r["repo"]}]({r["url"]}) | {r["author"]} | {r["kind"]} | {r["status"]} | {r["reason"]} | {sha} |')
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--catalog", type=Path, default=Path("../utatane-modules/catalog/modules"))
    parser.add_argument("--validator", type=Path, default=Path("packages/.build/debug/utatane-validate"))
    parser.add_argument("--output", type=Path, default=Path("Internal-Docs/Corpus.md"))
    args = parser.parse_args()
    modules = (json.loads(args.catalog.read_text())["modules"] if args.catalog.is_file()
               else [json.loads(p.read_text()) for p in args.catalog.glob("*.json")])
    catalog = {m["id"] for m in modules if "shiori" in m["kinds"]}
    if not catalog:
        parser.error("SHIORI catalog missing")
    validator_revision = revision(".")
    catalog_revision = revision(args.catalog.parent if args.catalog.is_file() else args.catalog)
    rows = []
    for line in Path(__file__).with_name("compatibility-targets.tsv").read_text().splitlines():
        kind, repo, author = line.split("\t")
        assert re.fullmatch(r"[\w.-]+/[\w.-]+", repo)
        rows.append(probe(kind, repo, author, catalog, args.validator))
        print(json.dumps(rows[-1], ensure_ascii=False), flush=True)
    if not rows or sum(bool(r["sha"]) for r in rows) * 2 < len(rows):
        parser.error("Fewer than half of the releases downloaded. Keeping previous report.")
    validator_info = f"Utatane {validator_revision} / 実行ファイル SHA-256 {hashlib.sha256(args.validator.read_bytes()).hexdigest()}"
    if args.catalog.is_file():
        catalog_info = f"--catalog {args.catalog.name} / SHA-256 {hashlib.sha256(args.catalog.read_bytes()).hexdigest()}"
    else:
        catalog_info = f"--catalog {args.catalog if not args.catalog.is_absolute() else args.catalog.name} / utatane-modules {catalog_revision}"
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(render(rows, catalog, validator_info, catalog_info))
