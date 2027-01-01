"""Score model outputs against the synthetic benchmark. / 依据合成样例统计模型实测结果。"""

import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import re
from statistics import median
import unicodedata

CASES = Path(__file__).parent / "v1/cases.json"


def normalized(text):
    return unicodedata.normalize("NFKC", text).casefold()


def tokens(text, language):
    plain = normalized(text).replace("’", "'")
    if language == "zh":
        return [c for c in plain if c.isalnum()]
    return re.findall(r"[^\W_]+(?:'[^\W_]+)?", plain)


def distance(reference, output):
    previous = list(range(len(output) + 1))
    for i, expected in enumerate(reference, start=1):
        current = [i]
        for j, found in enumerate(output, start=1):
            current.append(min(previous[j] + 1, current[-1] + 1, previous[j - 1] + (found != expected)))
        previous = current
    return previous[-1]


def distribution(values):
    ordered = sorted(values)
    if not ordered:
        return {"n": 0}
    return dict(n=len(ordered), p50=median(ordered), p95=ordered[math.ceil(len(ordered) * 0.95) - 1])


def share(count, total):
    return dict(count=count, total=total, percent=round(100 * count / total, 2) if total else None)


def common(items):
    ok = [(case, row) for case, row in items if not row.get("error") and row.get("output", "").strip()]
    return ok, dict(availability=share(len(ok), len(items)),
                    latency_ms=distribution(row["latency_ms"] for _, row in ok),
                    first_ms=distribution(row["first_ms"] for _, row in ok if row.get("first_ms") is not None))


def speech_metrics(items):
    _, metrics = common(items)
    total = errors = 0
    review = []
    for case, row in items:
        language = case["language"]
        ref = tokens(case["source"], language)
        actual = tokens(row.get("output", "") if not row.get("error") else "", language)
        edits = distance(ref, actual)
        errors += edits
        total += len(ref)
        if edits:
            review.append(case["id"])
    metric = "cer" if items[0][0]["language"] == "zh" else "wer"
    metrics[metric] = share(errors, total)
    metrics["review"] = review
    return metrics


def digits(text):
    # Keep signs, decimal precision and duplicate values for manual review.
    # 保留正负号、小数精度和重复数字供人工复核。
    return Counter(re.findall(r"[±+\-]?[0-9]+(?:\.[0-9]+)?", normalized(text).replace("−", "-")))


def appears(term, output):
    escaped = re.escape(normalized(term))
    left = r"(?<![a-z0-9_])" if re.match("[a-z0-9_]", escaped) else ""
    right = r"(?![a-z0-9_])" if re.search("[a-z0-9_]$", escaped) else ""
    return bool(re.search(left + escaped + right, normalized(output)))


def script_matches(case, output):
    body = output
    for literal in case["emoji"] + case["protected"]:
        body = body.replace(literal, "")
    han = len(re.findall(r"[\u3400-\u9fff]", body))
    latin = len(re.findall(r"[A-Za-z]+", body))
    return (han > 0 and han >= latin) if case["target"] == "zh" else (latin > 0 and latin > han)


def text_metrics(items):
    ok, metrics = common(items)
    checks = ("target_script", "terms", "protected", "numbers", "emoji_order")
    counts, totals = Counter(), Counter()
    review = {}

    def check(key, passed):
        totals[key] += 1
        counts[key] += int(passed)
        if not passed:
            review.setdefault(case["id"], set()).add(key)

    for case, row in items:
        if row.get("error") or not row.get("output", "").strip():
            review[case["id"]] = {"unavailable"}
    for case, row in ok:
        output = row["output"]
        check("target_script", script_matches(case, output))
        for term in case["glossary"]:
            check("terms", appears(term[case["target"]], output))
        for literal in case["protected"]:
            check("protected", output.count(literal) == case["source"].count(literal))
        if digits(case["source"]) or digits(output):
            check("numbers", digits(case["source"]) == digits(output))
        # The app can flag an inserted label outside the source vocabulary.
        # 应用还能识别原文以外额外插入的表情。
        inserted = "表情" in row.get("review", [])
        if case["emoji"] or inserted:
            alternatives = sorted(set(case["emoji"]), key=len, reverse=True)
            pattern = "|".join(map(re.escape, alternatives))
            check("emoji_order", not inserted and re.findall(pattern, output) == case["emoji"])
    metrics.update({key: share(counts[key], totals[key]) for key in checks})
    metrics["review"] = {key: sorted(flags) for key, flags in review.items()}
    return metrics


def evaluate(rows, corpus, manifest=(), scope="submitted"):
    text = {item["id"]: item for item in corpus["text"]}
    audio = {item["id"]: item for item in manifest}
    if corpus["version"] != 1 or len(text) != len(corpus["text"]) or len(audio) != len(manifest) or text.keys() & audio.keys():
        raise ValueError("Invalid benchmark version or duplicate fixture IDs")
    if not rows:
        raise ValueError("Empty result file")
    grouped = defaultdict(dict)
    for row in rows:
        key, model = row["id"], row["model"]
        if key not in text and key not in audio:
            raise ValueError(f"Unknown case ID {key!r}. For speech results supply --manifest.")
        if not isinstance(model, str) or not model.strip() or key in grouped[model]:
            raise ValueError(f"Missing model or duplicate result for {key!r}")
        if not isinstance(row.get("output", ""), str) or ("output" not in row and not row.get("error")):
            raise ValueError(f"Missing output or error for {key!r}")
        if "review" in row and (not isinstance(row["review"], list) or
                                not all(isinstance(item, str) for item in row["review"])):
            raise ValueError(f"Invalid review flags for {key!r}")
        for field in ("latency_ms", "first_ms"):
            if field == "first_ms" and row.get(field) is None:
                continue
            value = row.get(field)
            if type(value) not in (float, int) or not math.isfinite(value) or value < 0:
                raise ValueError(f"Invalid {field} for {key!r}")
        if row.get("first_ms") is not None and row["first_ms"] > row["latency_ms"]:
            raise ValueError(f"First response later than completion for {key!r}")
        grouped[model][key] = row

    report = {}
    for model, results in grouped.items():
        sections = report[model] = {}
        for task, cases in [("translation", text), ("speech", audio)]:
            received = [(cases[key], result) for key, result in results.items() if key in cases]
            if not received:
                continue
            selected = {key for key, case in cases.items() if scope != "smoke" or task == "speech" or case["smoke"]}
            if scope != "submitted" and {case["id"] for case, _ in received} != selected:
                raise ValueError(f"Results do not match scope {scope!r} for {task} of {model}")
            summary = sections[task] = {"coverage": share(len(received), len(selected))}
            if task == "translation":
                summary["overall"] = text_metrics(received)
                for target in ("zh", "en"):
                    group = [item for item in received if item[0]["target"] == target]
                    if group:
                        summary["to_" + target] = text_metrics(group)
            else:
                groups = defaultdict(list)
                for case, row in received:
                    groups[case["language"] + "_" + case["noise"]].append((case, row))
                for name, group in sorted(groups.items()):
                    summary[name] = speech_metrics(group)
    return report


def markdown(report):
    def ratio(values):
        if not values["total"]:
            return "—"
        return f'{values["count"]}/{values["total"]} ({values["percent"]:.2f}%)'

    def latency(values):
        if not values["n"]:
            return "—"
        return f'{values["p50"]:g} / {values["p95"]:g}'

    lines = ["# FastTranslate 合成样本实测", "",
             "时延单位为毫秒，按有效响应报告中位数和第 95 百分位。空响应与错误计入可用率分母。",
             "文字检查只标示需要人工复核的项目。语音基线针对固定合成声音和模拟噪声，不能推算真实会议表现。", ""]
    for model, tasks in report.items():
        label = re.sub(r"[^\w .:/+-]", "_", model, flags=re.UNICODE)
        lines.extend([f"## {label}", ""])
        if "speech" in tasks:
            speech = tasks["speech"]
            lines.extend([f'语音覆盖 {ratio(speech["coverage"])}。错误率按总编辑次数除以总参考字符数或词数，缺失输出按全句删除计。', "",
                          "| 语言及条件 | 可用 | 错误率 | 完成时延 | 待复核样本 |",
                          "| --- | --- | --- | --- | --- |"])
            for group, title in [("zh_clean", "中文原声"), ("zh_office", "中文模拟底噪"),
                                 ("en_clean", "英文原声"), ("en_office", "英文模拟底噪")]:
                if group not in speech:
                    continue
                result = speech[group]
                kind = "cer" if group.startswith("zh") else "wer"
                review = "、".join(result["review"]) or "—"
                lines.append(f'| {title} | {ratio(result["availability"])} | {kind.upper()} {ratio(result[kind])} '
                             f'| {latency(result["latency_ms"])} | {review} |')
            lines.append("")
        if "translation" in tasks:
            text = tasks["translation"]
            lines.extend([f'文本覆盖 {ratio(text["coverage"])}。数字和表情按句检查，术语和原样保留词按条检查。', "",
                          "| 翻译方向 | 可用 | 目标文字 | 术语 | 保留词 | 数字 | 表情顺序 | 首次时延 | 完成时延 |",
                          "| --- | --- | --- | --- | --- | --- | --- | --- | --- |"])
            names = dict(target_script="目标文字", terms="术语", protected="保留词", numbers="数字",
                         emoji_order="表情顺序")
            for key, title in [("to_en", "中译英"), ("to_zh", "英译中"), ("overall", "合计")]:
                if key not in text:
                    continue
                result = text[key]
                values = [title, ratio(result["availability"])] + [ratio(result[k]) for k in names]
                lines.append("| " + " | ".join(values + [latency(result["first_ms"]), latency(result["latency_ms"])]) + " |")
            lines.append("")
            names["unavailable"] = "空响应或错误"
            for key, flags in text["overall"]["review"].items():
                lines.append(f"- {key}　" + "、".join(names[flag] for flag in flags))
            lines.append("")
    return "\n".join(lines)


def main():
    cli = argparse.ArgumentParser(description="Summarize completed model runs. No network access.")
    cli.add_argument("--results", required=True, type=Path, nargs="+")
    cli.add_argument("--manifest", type=Path)
    cli.add_argument("--scope", choices=["submitted", "all", "smoke"], default="submitted")
    cli.add_argument("--output", type=Path)
    cli.add_argument("--markdown", type=Path)
    args = cli.parse_args()
    corpus = json.loads(CASES.read_text(encoding="utf-8"))
    manifest = json.loads(args.manifest.read_text(encoding="utf-8")) if args.manifest else []
    rows = [json.loads(line) for path in args.results for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
    report = evaluate(rows, corpus, manifest, args.scope)
    formatted = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False)
    if args.output:
        args.output.write_text(formatted + "\n", encoding="utf-8")
    elif not args.markdown:
        print(formatted)
    if args.markdown:
        args.markdown.write_text(markdown(report), encoding="utf-8")


if __name__ == "__main__":
    main()
