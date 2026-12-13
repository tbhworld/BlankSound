"""Render public release archive counts for the two BlankSound READMEs."""

import json
import re
import subprocess
import sys
from pathlib import Path

PACKAGES = (
    "macos-arm64.zip",
    "windows-x64.zip",
    "linux-x64.tar.gz",
)


def download_counts(releases):
    counts = [0] * len(PACKAGES)
    for release in releases:
        if release["draft"] or release["prerelease"]:
            continue
        tag = release["tag_name"]
        if not re.fullmatch(r"v\d+\.\d+(?:\.\d+)?", tag):
            continue
        assets = {
            asset["name"]: asset["download_count"]
            for asset in release["assets"] if asset["state"] == "uploaded"
        }
        for i, suffix in enumerate(PACKAGES):
            counts[i] += assets.get(f"BlankSound-{tag[1:]}-{suffix}", 0)
    return counts


def render(labels, values):
    description = ", ".join(f"{key} {n}" for key, n in zip(labels, values))
    svg = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="130" viewBox="0 0 1200 130" role="img">',
        f'<title>BlankSound · {description}</title>',
        '<rect width="1200" height="130" rx="22" fill="#f1f5fd"/>',
        '<rect width="200" height="130" rx="22" fill="#e1ebff"/>',
        '<path d="M400 28v74m200-74v74m200-74v74m200-74v74" stroke="#d4deef" stroke-width="2"/>',
        '<g font-family="Helvetica Neue,Arial,sans-serif" text-anchor="middle">',
    ]
    for i, (label, value) in enumerate(zip(labels, values)):
        x = i * 200 + 100
        color = "#194edc" if i == 0 else "#152039"
        string = f"{value:,}".replace(",", " ")
        size = min(44, 270 // len(string))
        svg.append(f'<text x="{x}" y="60" font-size="{size}" font-weight="700" fill="{color}">{string}</text>')
        svg.append(f'<text x="{x}" y="99" font-size="24" font-weight="500" fill="#435574">{label}</text>')
    return "\n".join(svg + ["</g>", "</svg>", ""])


def github_api(path, *args):
    return json.loads(subprocess.check_output(["gh", "api", path, *args]))


def main(repo, output):
    project = github_api(f"repos/{repo}")
    pages = github_api(f"repos/{repo}/releases?per_page=100", "--paginate", "--slurp")
    counts = download_counts(r for page in pages for r in page)
    values = [sum(counts), *counts, project["stargazers_count"], project["forks_count"]]
    for name, labels in [
        ("downloads.svg", ["Downloads", "macOS", "Windows", "Linux", "Stars", "Forks"]),
        ("downloads-ru.svg", ["Загрузки", "macOS", "Windows", "Linux", "Звёзды", "Форки"]),
    ]:
        (output / name).write_text(render(labels, values), encoding="utf-8")
    print("Archive downloads, macOS, Windows, Linux, stars, forks", values)


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]))
