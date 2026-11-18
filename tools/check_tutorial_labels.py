"""Lists the on-screen labels the tutorial guides name that no longer exist in the code.

The guides in docs/tutorials write every on-screen label in **bold**, exactly as the screen shows it
(docs/tutorials/MAINTAINING.md). When a feature is renamed or removed, its label lingers in a guide. This reads
every bold phrase from the guides and looks for it in the project's sources.

Run from the repo root:

    python tools/check_tutorial_labels.py          labels written in capitals, as nearly every on-screen label is
    python tools/check_tutorial_labels.py --all    every bold phrase, which also lists plain emphasis

A phrase is looked for without regard to capitals, because much of the interface writes its words in ordinary
case and shows them in capitals. A symbol in front of a label (as in "⚙ OPTIONS") is not required to match.
A phrase that names several labels ("OPTIONS → GENERAL", "▶ PLAY / ❚❚ PAUSE") is checked label by label, and
the part of a label that changes on screen (a count, a number, "(N)") is not looked for.
The exit code is 1 when a capitalised label is missing, so this can gate a release.
"""

import io
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
GUIDES_FOLDER = REPO_ROOT / "docs" / "tutorials"
# The page that explains how the guides are kept is about the guides, not the app.
GUIDES_LEFT_OUT = {"MAINTAINING.md"}

SOURCE_FOLDERS = ["scripts", "Globals", "scenes", "locale", "data"]
SOURCE_FILE_ENDINGS = {".gd", ".cs", ".tscn", ".tres", ".csv", ".json"}

BOLD_PHRASE = re.compile(r"\*\*(.+?)\*\*")
# Inside a fenced block or inline code, asterisks are not bold.
FENCED_BLOCK = re.compile(r"```.*?```", re.DOTALL)
INLINE_CODE = re.compile(r"`[^`\n]*`")

# What stands between the labels of a phrase that names several: a path, or alternatives.
BETWEEN_LABELS = re.compile(r"\s*(?:→|·|\s/\s)\s*")
# The parts of a label the screen fills in: "(N)", "×N", a number, a bracketed note, an ellipsis.
FILLED_IN_ON_SCREEN = re.compile(r"\([^)]*\)?|×\s*(?:n\b|\d+)|\bn\b|\d+(?:\.\d+)?%?|…")

# Bold capitals in the guides that are not labels of the app: a remark, another program's name, and a word an
# author types in as an example. Add to this only what the app could never show by itself.
NOT_LABELS = {"IN CAPS", "MPC-HC.", "STILL LOCKED."}

SHORTEST_LABEL = 2


def read_text(path):
    return io.open(path, encoding="utf-8", errors="replace").read()


def bold_phrases_by_line(guide_text):
    """Every bold phrase of a guide, each with the number of the line it is on."""
    without_code = FENCED_BLOCK.sub(lambda block: "\n" * block.group(0).count("\n"), guide_text)
    found = []
    for line_number, line in enumerate(without_code.split("\n"), start=1):
        for match in BOLD_PHRASE.finditer(INLINE_CODE.sub("", line)):
            found.append((line_number, match.group(1)))
    return found


def as_searched(phrase):
    """A phrase as it is looked for: one case, single spaces, no punctuation or symbols round it."""
    words = " ".join(phrase.split()).lower()
    return words.strip(" .,:;!?()[]\"'…") if words else words


def without_leading_symbols(searched):
    """The phrase from its first letter or digit on, for a label that starts with an icon."""
    first_word_character = re.search(r"\w", searched)
    return searched[first_word_character.start():] if first_word_character else ""


def is_written_in_capitals(phrase):
    letters = [character for character in phrase if character.isalpha()]
    return bool(letters) and all(character.isupper() for character in letters)


def all_source_text():
    """Everything the app could show, as one lower-case text."""
    parts = []
    for folder in SOURCE_FOLDERS:
        for path in sorted((REPO_ROOT / folder).rglob("*")):
            if path.is_file() and path.suffix in SOURCE_FILE_ENDINGS:
                parts.append(read_text(path))
    return " ".join("\n".join(parts).lower().split())


def labels_named_by(phrase):
    """The labels a bold phrase names: itself, or each step of a path or each alternative."""
    return [label for label in BETWEEN_LABELS.split(phrase) if label.strip()]


def is_in_the_code(label, source_text):
    searched = as_searched(label)
    if len(searched) < SHORTEST_LABEL:
        return True
    if searched in source_text or without_leading_symbols(searched) in source_text:
        return True
    # Whatever the screen fills in is left out, and each piece of fixed wording round it is looked for.
    fixed_wording = [as_searched(piece) for piece in FILLED_IN_ON_SCREEN.split(searched)]
    fixed_wording = [without_leading_symbols(piece) for piece in fixed_wording]
    fixed_wording = [piece for piece in fixed_wording if len(piece) >= SHORTEST_LABEL]
    if not fixed_wording or fixed_wording == [without_leading_symbols(searched)]:
        return False
    return all(piece in source_text for piece in fixed_wording)


def missing_labels(check_every_phrase):
    """{guide path: [(line number, phrase, written in capitals)]} for the phrases not found in the code."""
    source_text = all_source_text()
    missing = {}
    for guide in sorted(GUIDES_FOLDER.rglob("*.md")):
        if guide.name in GUIDES_LEFT_OUT:
            continue
        for line_number, phrase in bold_phrases_by_line(read_text(guide)):
            for label in labels_named_by(phrase):
                in_capitals = is_written_in_capitals(label)
                if label.strip() in NOT_LABELS or (not in_capitals and not check_every_phrase):
                    continue
                if not is_in_the_code(label, source_text):
                    missing.setdefault(guide, []).append((line_number, label.strip(), in_capitals))
    return missing


def main():
    check_every_phrase = "--all" in sys.argv[1:]
    missing = missing_labels(check_every_phrase)
    capitalised_missing = 0
    for guide, phrases in missing.items():
        print(guide.relative_to(REPO_ROOT).as_posix())
        for line_number, phrase, in_capitals in phrases:
            capitalised_missing += in_capitals
            note = "" if in_capitals else "   (not in capitals: may be plain emphasis)"
            print(f"  line {line_number}: {phrase}{note}")
    if not missing:
        print("Every label the guides name is in the code.")
    else:
        print(f"\n{capitalised_missing} label(s) in capitals not found in the code.")
    return 1 if capitalised_missing else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
