#!/usr/bin/env python3
"""Writes Sources/WhisperUltraKit/ChineseWords.swift from OpenCC's dictionaries (https://github.com/BYVoid/OpenCC, Apache-2.0)
and how often words are used from jieba (https://github.com/fxsjy/jieba, MIT).
Usage: scripts/make-characters.py <folder with STPhrases.txt, STCharacters.txt and TWVariants.txt> <jieba's dict.txt>
"""
import sys

readings = {}
def load(name):
    out = {}
    for line in open(f"{sys.argv[1]}/{name}.txt", encoding="utf-8"):
        line = line.rstrip("\n")
        if line and line[0] != "#" and "\t" in line:
            key, values = line.split("\t")[:2]
            if name == "STCharacters": readings[key] = values.split(" ")
            out[key] = values.split(" ")[0]
    return out

# Taiwan's forms, except where nearly everybody there types another one.
taiwan = {k: v for k, v in load("TWVariants").items() if k not in "污"} | {"臺": "台", "孃": "娘", "祕": "秘", "溼": "濕"}
def form(s): return "".join(taiwan.get(c, c) for c in s)
characters = {k: form(v) for k, v in load("STCharacters").items()} | {"钟": "鐘", "赞": "讚", "签": "簽", "台": "台"}
characters |= {k: v for k, v in taiwan.items() if k not in characters}
def usual(s):
    for old, new in (("計劃", "計畫"), ("瞭解", "了解"), ("宣佈", "宣布"), ("公佈", "公布"), ("分佈", "分布"), ("發佈", "發布"), ("傢俱", "家具")): s = s.replace(old, new)
    return s
phrases = {k: usual(form(v)) for k, v in load("STPhrases").items()}
def plain(s): return "".join(characters.get(c, c) for c in s)

# In use on both sides: 里 is a village in Taiwan too.
both = "".join(sorted(k for k in characters if any(k in v for v in readings.get(k, []))))
traditional = "".join(sorted({v for vs in readings.values() for v in vs if len(v) == 1} - set(readings) - set("妳牠祂著")))
singles = " ".join(k + v for k, v in sorted(characters.items()) if k != v and len(k) == len(v) == 1)
jieba = [line.split() for line in open(sys.argv[2], encoding="utf-8")]
often = {p[0]: int(p[1]) for p in jieba}
def rank(k): return "".join(str(n) for n, least in ((3, 2000), (2, 100), (1, 5)) if often.get(k, 0) >= least)[:1]
words = " ".join((k if plain(k) == v else f"{k}={v}") + rank(k) for k, v in sorted(phrases.items()))
# Said by everybody, so never the misheard form of a name. Rare names of people and places are left out: "志强" may well be a misheard one.
def han(k): return all("\u4e00" <= c <= "\u9fff" for c in k)
common = {p[0] for p in jieba if int(p[1]) >= (100 if p[2][:2] in ("nr", "ns", "nz", "nt") else 5 if p[0] in phrases else 20)}
def everyday(n): return "".join(sorted(k for k in common if len(k) == n and han(k)))
assert '"' not in singles + words and "\\" not in singles + words
with open("Sources/WhisperUltraKit/ChineseWords.swift", "w", encoding="utf-8") as f:
    f.write(f'''/// Made by scripts/make-characters.py from the dictionaries of OpenCC (https://github.com/BYVoid/OpenCC), Copyright Carbo Kuo and contributors, Apache License 2.0,
/// and the word counts of jieba (https://github.com/fxsjy/jieba), Copyright (c) 2013 Sun Junyi, MIT License.
/// Changed: only the first reading of every word, in the forms used in Taiwan.
enum ChineseWords {{
    /// A simplified character and the usual traditional one.
    static let characters: StaticString = "{singles}"
    /// Characters that a traditional text can have as well.
    static let both: StaticString = "{both}"
    /// Characters that no simplified text has.
    static let traditional: StaticString = "{traditional}"
    /// Words in simplified characters. Those that are not simply written with the characters above have "=" and how they are written. The number behind a word says how common it is.
    static let words: StaticString = "{words}"
    /// Everyday words of two and of three characters, in order and right behind one another, so that one can be looked up in place.
    static let everyday2: StaticString = "{everyday(2)}"
    static let everyday3: StaticString = "{everyday(3)}"
}}
''')
print(len(characters), "characters,", len(phrases), "words,", len(everyday(2)) // 2 + len(everyday(3)) // 3, "everyday words")
