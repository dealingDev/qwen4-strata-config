# Builds the bench corpus: ASCII-printable text, capped at 600000 chars.
# Parameterized copy. Default sources: the Strata terminal Python sources of YOUR install
# (strata_cli, strata_control, serve under %LOCALAPPDATA%\Strata\terminal\current).
# Extra files/dirs can be appended as arguments (dirs are scanned for *.py, *.md, *.log, *.txt).
#
# Usage:
#   python build_corpus.py [OUT] [EXTRA_FILE_OR_DIR ...]
#     OUT  output path (default: corpus.txt next to this script)
#
# NOTE: the reference measurements shipped in this repo used a corpus that ALSO included
# llama.cpp server logs and session notes from the reference machine. Those are not
# redistributable (local paths), so your regenerated corpus will differ somewhat.
# Absolute numbers are therefore not strictly comparable across machines; compare the
# Strata/llama.cpp RATIO measured on ONE corpus on YOUR machine. See BENCH.md.
# corpus.txt is gitignored: never commit it.
import glob, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "corpus.txt")
term = os.path.join(os.environ["LOCALAPPDATA"], "Strata", "terminal", "current")
srcs = []
for d in ("strata_cli", "strata_control", "serve"):
    srcs += sorted(glob.glob(os.path.join(term, d, "**", "*.py"), recursive=True))
for extra in sys.argv[2:]:
    if os.path.isdir(extra):
        for pat in ("*.py", "*.md", "*.log", "*.txt"):
            srcs += sorted(glob.glob(os.path.join(extra, "**", pat), recursive=True))
    elif os.path.isfile(extra):
        srcs.append(extra)
if not srcs:
    sys.exit("no sources found: is Strata installed at " + term + " ?")
raw = "\n".join(open(p, encoding="utf-8", errors="ignore").read() for p in srcs)
raw = "".join(ch if 32 <= ord(ch) < 127 or ch in "\r\n\t" else " " for ch in raw)
raw = raw[:600000]
open(OUT, "w", encoding="utf-8").write(raw)
print("files:", len(srcs), "| corpus chars:", len(raw), "| out:", OUT)
