#!/usr/bin/env python3
"""Builds Resources/Emoji.tsv, the emoji list behind the ":" picker.

One line per emoji, only the common ones listed in Tools/common-emoji.txt, in that order (most used first):
    emoji <TAB> Vietnamese name <TAB> Vietnamese keywords (| between) <TAB> English name <TAB> English keywords

Sources (all open data, downloaded here, nothing is fetched by the app):
    emoji-test.txt   https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/emoji/dev/emoji-test.txt
    CLDR annotations https://github.com/unicode-org/cldr-json  (annotations and annotations-derived, vi and en)
Usage: python3 Tools/generate-emoji.py <directory with emoji-test.txt, vi.json, en.json, vi-derived.json, en-derived.json>
"""
import json
import re
import sys
from pathlib import Path

MAX_EMOJI_VERSION = 17.0   # newer emoji would show as a box on macOS
SKIN = re.compile("[\U0001F3FB-\U0001F3FF]")

# Words Vietnamese people type that CLDR does not list for the emoji. They are added to the Vietnamese keywords.
EXTRA_VIETNAMESE = {
    "❤": "tim|yêu|thương", "😂": "haha|cười|lol", "👍": "like|thích|ok|tốt|đồng ý", "🙏": "cảm ơn|cám ơn|xin|làm ơn",
    "🔥": "lửa|nóng|hot", "✅": "xong|đúng|hoàn thành|ok", "❌": "sai|không|hủy", "🎉": "chúc mừng|ăn mừng|party",
    "💯": "100|tuyệt|điểm 10", "😭": "khóc|buồn", "😊": "vui|cười|mỉm cười", "🥰": "yêu|thương", "😍": "yêu|mê",
    "👏": "vỗ tay|giỏi", "💪": "cố lên|mạnh|khỏe", "⏰": "báo thức|đồng hồ|giờ", "📌": "ghim", "📝": "ghi chú|note",
    "🤔": "suy nghĩ|nghĩ|hmm", "😴": "ngủ", "👀": "xem|nhìn|mắt", "🚀": "tên lửa|nhanh|ra mắt", "💡": "ý tưởng|bóng đèn",
    "⚠": "cảnh báo|lưu ý", "❓": "hỏi|câu hỏi", "❗": "chú ý|quan trọng", "☕": "cà phê|cafe",
}

def bare(emoji):
    return emoji.replace("\ufe0f", "")

def common_emoji():
    """The emoji of Tools/common-emoji.txt, in file order, without the variation selector."""
    path = Path(__file__).resolve().parent / "common-emoji.txt"
    wanted = []
    for line in path.read_text().splitlines():
        if not line.startswith("#"):
            wanted.extend(line.split())
    return [bare(emoji) for emoji in wanted]

def annotations(folder, name, key):
    data = json.loads((folder / name).read_text())
    return data[key]["annotations"]

def lookup(table, emoji):
    for candidate in (emoji, emoji.replace("\ufe0f", "")):
        if candidate in table:
            return table[candidate]
    return None

def main():
    folder = Path(sys.argv[1])
    vi = annotations(folder, "vi.json", "annotations")
    en = annotations(folder, "en.json", "annotations")
    vi_derived = annotations(folder, "vi-derived.json", "annotationsDerived")
    en_derived = annotations(folder, "en-derived.json", "annotationsDerived")

    wanted = common_emoji()
    rank = {emoji: i for i, emoji in enumerate(wanted)}
    rows = {}
    seen = set()
    for line in (folder / "emoji-test.txt").read_text().splitlines():
        match = re.match(r"^([0-9A-F ]+?)\s*; fully-qualified\s+# (\S+) E(\d+\.\d+) (.*)$", line)
        if not match:
            continue
        emoji = "".join(chr(int(code, 16)) for code in match.group(1).split())
        if float(match.group(3)) > MAX_EMOJI_VERSION or SKIN.search(emoji) or emoji in seen or bare(emoji) not in rank:
            continue
        seen.add(emoji)

        def entry(primary, derived, fallback_name):
            item = lookup(primary, emoji) or lookup(derived, emoji) or {}
            name = (item.get("tts") or [fallback_name])[0]
            words = [w for w in item.get("default", []) if w != name]
            return name, "|".join(words)

        vi_name, vi_words = entry(vi, vi_derived, "")
        extra = EXTRA_VIETNAMESE.get(bare(emoji))
        if extra:
            vi_words = "|".join(filter(None, [vi_words, extra]))
        en_name, en_words = entry(en, en_derived, match.group(4))
        rows[rank[bare(emoji)]] = "\t".join([emoji, vi_name, vi_words, en_name, en_words])

    missing = [e for e in wanted if rank[e] not in rows]
    if missing:
        print("not found in emoji-test.txt:", " ".join(missing))
    rows = [rows[i] for i in sorted(rows)]

    out = Path(__file__).resolve().parent.parent / "Resources" / "Emoji.tsv"
    out.write_text("\n".join(rows) + "\n")
    print(f"{len(rows)} emoji -> {out}")

if __name__ == "__main__":
    main()
