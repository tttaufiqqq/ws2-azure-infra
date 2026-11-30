"""Writes the Previous / Docs index / Next links at the top and bottom of every article in docs/.

    python scripts/docs-nav.py

The order below is the reading order of docs/README.md. The links sit between
<!-- docs-nav:start --> and <!-- docs-nav:end --> markers, so running this again replaces them
instead of adding more. scripts/tests/make-report.py calls it after it rewrites docs/testing.md.
"""
import pathlib
import re

DOCS = pathlib.Path(__file__).resolve().parent.parent / "docs"

# (file, title shown in the links). Keep in step with the list in docs/README.md.
ORDER = [
    ("architecture.md", "Architecture"),
    ("docker.md", "Docker images"),
    ("deploy.md", "Deploy, redeploy and destroy"),
    ("roadmap.md", "Roadmap and status"),
    ("implementation-log.md", "Implementation log"),
    ("troubleshooting.md", "Troubleshooting"),
    ("cost-and-teardown.md", "Cost and teardown"),
    ("testing.md", "Testing"),
    ("loadtesting.md", "Load and zero-downtime testing"),
    ("manual-steps.md", "Manual steps"),
    ("restore-drill.md", "Restore drill"),
]
START, END = "<!-- docs-nav:start -->", "<!-- docs-nav:end -->"
BLOCK = re.compile(re.escape(START) + r".*?" + re.escape(END) + r"\n?", re.S)


def nav(i):
    parts = []
    if i > 0:
        parts.append(f"[← Previous: {ORDER[i - 1][1]}]({ORDER[i - 1][0]})")
    parts.append("[← Docs index](README.md)" if i == 0 else "[Docs index](README.md)")
    if i < len(ORDER) - 1:
        parts.append(f"[Next: {ORDER[i + 1][1]} →]({ORDER[i + 1][0]})")
    return f"{START}\n**{' | '.join(parts)}**\n{END}"


for i, (name, _) in enumerate(ORDER):
    path = DOCS / name
    text = path.read_text(encoding="utf-8")
    text = BLOCK.sub("", text)                       # remove old blocks
    lines = text.split("\n")
    # after the title line (and any blank line), then at the very end
    head = lines[0]
    rest = "\n".join(lines[1:]).lstrip("\n")
    text = f"{head}\n\n{nav(i)}\n\n{rest}".rstrip("\n") + f"\n\n{nav(i)}\n"
    path.write_text(text, encoding="utf-8")
print(f"navigation written to {len(ORDER)} articles")
