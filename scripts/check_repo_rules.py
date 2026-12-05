#!/usr/bin/env python3
"""Mechanically enforce architecture, design system, localization, release, and privacy rules.

Replaces unstructured prose rules from AGENTS.md, DESIGN.md, PRODUCT.md, and README.md
with fast deterministic checks runnable locally and in CI.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
import plistlib
import re
import subprocess
import sys
from pathlib import Path


@dataclass(frozen=True)
class Violation:
    rule: str
    path: str
    line: int | None
    message: str

    def format(self) -> str:
        loc = f"{self.path}:{self.line}" if self.line else self.path
        return f"[{self.rule}] {loc}: {self.message}"


IMPORT_RE = re.compile(r"^\s*(?:@\w+\s+)*import\s+([A-Za-z_][A-Za-z0-9_]*)")
SYSTEM_BLUR_RE = re.compile(r"\.(ultraThin|thin|regular|thick|ultraThick)Material\b")
ZERO_SHADOW_RE = re.compile(r"\.shadow\([^)]*radius:\s*0(?:\.0+)?\b")
FONT_SIZE_RE = re.compile(r"(?:\.system\(\s*size:|RoomTheme\.font\()\s*([0-9]+(?:\.[0-9]+)?)")
STRING_ENTRY_RE = re.compile(r'"([^"\\]+)"\s*:\s*"((?:[^"\\]|\\.)*)"')
PRINTF_SPEC_RE = re.compile(
    r"%(?:(\d+)\$)?[-+#0]*(?:(\*)|\d+)?(?:\.(?:(\*)|\d+))?((?:hh|h|ll|l|q|L|z|t|j)?[@dDuUxXoOfeEgGcCsSpaAF])"
)
APP_RELEASE_ENTRY_RE = re.compile(
    r'\.init\(\s*build:\s*(\d+)\s*,\s*version:\s*"([^"]+)"\s*,\s*date:\s*"([^"]+)"(?:\s*,\s*isPublicRelease:\s*(true|false))?\s*\)'
)
PRIVATE_KEY_RE = re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")
PERSONAL_PATH_RE = re.compile(r"(?:/Users/[^/\s\"']+|/Volumes/AI作品素材)")
UDID_RE = re.compile(r"\b00008\d{3}-[0-9A-Fa-f]{16}\b")
PUBLIC_VIEW_RE = re.compile(r"^\s*public\s+(?:struct\s+\w+\s*:\s*View\b|init\s*\()")
RAW_ROOM_KEY_RE = re.compile(r'"room\.\\\(')
A11Y_SWALLOW_RE = re.compile(r"\.accessibilityElement\(\s*children:\s*\.(ignore|combine)\s*\)")
EN_PLURAL_DAYS_RE = re.compile(r"(?<!/\s)%d\s+Days\b")
CARD_STRUCT_RE = re.compile(r"^\s*(?:public\s+|internal\s+|private\s+)?struct\s+(\w+(?:CardView|PosterView))\s*:\s*View\b")

NETWORK_SYMBOLS = ("URLSession", "WKWebView", "NWConnection", "CFNetwork", "URLRequest")
VIEW_FORBIDDEN_IO = ("DiarySaveRepository", "FileManager", "URLSession")
DEBUG_ONLY_TOKENS = ("MockRewardedAdService", "-uiTest", "-useMockAds", "UITEST_")


def strip_line_comment(line: str) -> str:
    in_str = False
    escaped = False
    for idx, ch in enumerate(line):
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_str:
            escaped = True
            continue
        if ch == '"':
            in_str = not in_str
            continue
        if not in_str and ch == "/" and idx + 1 < len(line) and line[idx + 1] == "/":
            return line[:idx]
    return line


def strip_strings_and_comments(line: str) -> str:
    code = strip_line_comment(line)
    out: list[str] = []
    in_str = False
    escaped = False
    for ch in code:
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_str:
            escaped = True
            continue
        if ch == '"':
            in_str = not in_str
            continue
        if not in_str:
            out.append(ch)
    return "".join(out)


def iter_swift_files(directory: Path) -> list[Path]:
    if not directory.is_dir():
        return []
    return sorted(directory.rglob("*.swift"))


def rel(root: Path, path: Path) -> str:
    return path.relative_to(root).as_posix()


def check_core_foundation_only(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    for path in iter_swift_files(root / "CatGameCore" / "Sources"):
        for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            m = IMPORT_RE.match(strip_line_comment(raw))
            if m and m.group(1) != "Foundation":
                violations.append(
                    Violation(
                        "core-foundation-only",
                        rel(root, path),
                        lineno,
                        f"CatGameCore may only import Foundation, found `import {m.group(1)}`",
                    )
                )
    return violations


def check_views_no_persistence_io(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    for path in iter_swift_files(root / "CatLife" / "Views"):
        for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_line_comment(raw)
            for sym in VIEW_FORBIDDEN_IO:
                if re.search(rf"\b{sym}\b", code):
                    violations.append(
                        Violation(
                            "views-no-persistence-io",
                            rel(root, path),
                            lineno,
                            f"Views must not directly reference `{sym}`; coordinate via DiaryAppStore/CatGameCore",
                        )
                    )
    return violations


def check_offline_no_network(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    for directory in (root / "CatGameCore" / "Sources", root / "CatLife"):
        for path in iter_swift_files(directory):
            for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = strip_line_comment(raw)
                for sym in NETWORK_SYMBOLS:
                    if re.search(rf"\b{sym}\b", code):
                        violations.append(
                            Violation(
                                "offline-no-network",
                                rel(root, path),
                                lineno,
                                f"Offline-first app forbids direct networking API `{sym}`",
                            )
                        )
    return violations


_IF_TOKEN_RE = re.compile(r"\s*(&&|\|\||!|\(|\)|[A-Za-z_][A-Za-z0-9_]*(?:\([^()]*\))?)")
_REGEX_PREFIX_KEYWORDS = frozenset(
    {
        "as",
        "await",
        "case",
        "else",
        "for",
        "if",
        "in",
        "is",
        "repeat",
        "return",
        "throw",
        "try",
        "where",
        "while",
        "yield",
    }
)


def eval_release_condition(cond: str) -> bool | None:
    """Evaluate a Swift `#if` condition under Release (`DEBUG == False`) using 3-valued Kleene logic.

    Returns:
      - `False`: provably False in Release (branch is unreachable in Release).
      - `True`: provably True in Release (branch is always taken in Release, making later `#elseif`/`#else`
        branches in the same chain unreachable in Release).
      - `None`: unknown in Release or syntax error (fails closed).
    """
    cleaned = strip_line_comment(cond).strip()
    if not cleaned:
        return None
    tokens: list[str] = []
    pos = 0
    while pos < len(cleaned):
        m = _IF_TOKEN_RE.match(cleaned, pos)
        if not m or m.end() == pos:
            return None
        tokens.append(m.group(1))
        pos = m.end()
    idx = 0

    def parse_or() -> bool | None:
        nonlocal idx
        val = parse_and()
        while idx < len(tokens) and tokens[idx] == "||":
            idx += 1
            rhs = parse_and()
            if val is True or rhs is True:
                val = True
            elif val is False and rhs is False:
                val = False
            else:
                val = None
        return val

    def parse_and() -> bool | None:
        nonlocal idx
        val = parse_unary()
        while idx < len(tokens) and tokens[idx] == "&&":
            idx += 1
            rhs = parse_unary()
            if val is False or rhs is False:
                val = False
            elif val is True and rhs is True:
                val = True
            else:
                val = None
        return val

    def parse_unary() -> bool | None:
        nonlocal idx
        if idx < len(tokens) and tokens[idx] == "!":
            idx += 1
            sub = parse_unary()
            return None if sub is None else (not sub)
        return parse_primary()

    def parse_primary() -> bool | None:
        nonlocal idx
        if idx >= len(tokens):
            raise ValueError("unexpected end")
        tok = tokens[idx]
        if tok == "(":
            idx += 1
            val = parse_or()
            if idx >= len(tokens) or tokens[idx] != ")":
                raise ValueError("unclosed paren")
            idx += 1
            return val
        if tok in (")", "&&", "||", "!"):
            raise ValueError(f"unexpected token {tok}")
        idx += 1
        if tok in ("DEBUG", "false"):
            return False
        if tok == "true":
            return True
        return None

    try:
        result = parse_or()
    except ValueError:
        return None
    return result if idx == len(tokens) else None


def is_strict_debug_condition(cond: str) -> bool:
    """Return True only when the Swift `#if` expression is provably False in Release (`DEBUG == False`)."""
    return eval_release_condition(cond) is False


def _scan_bare_regex_end(src: str, start: int) -> int | None:
    """If `src[start]` opens a valid single-line Swift bare regex `/.../`, return the index of its closing `/`."""
    n = len(src)
    if start + 1 >= n or src[start + 1] in (" ", "\t", "\n", "/", "*"):
        return None
    j = start + 1
    while j < n and src[j] != "\n":
        if src[j] == "\\":
            j += 2 if j + 1 < n and src[j + 1] != "\n" else 1
            continue
        if src[j] == "/":
            return j
        j += 1
    return None


def _iter_swift_code_and_directives(text: str) -> list[tuple[int, str, str, str]]:
    """Lex Swift source into ordered `(lineno, kind, directive, payload)` events.

    - `kind == "code"`: non-comment source fragments (preserving string/regex literal contents so
      string tokens like `"-uiTest..."` remain searchable).
    - `kind == "directive"`: conditional compilation directives (`if`, `elseif`, `else`, `endif`)
      found outside comments, strings, and regex literals, even when preceded by statements,
      `/* ... */` block comments, or a BOM on the same line (all legal in Swift).
    """
    src = text.replace("\r\n", "\n").replace("\r", "\n")
    events: list[tuple[int, str, str, str]] = []
    i = 0
    n = len(src)
    lineno = 1
    block_comment_depth = 0
    in_string: tuple[int, bool] | None = None  # (hash_count, is_multiline)
    in_ext_regex: int | None = None  # hash_count >= 1 for `#/.../#`
    interp_stack: list[tuple[int, bool, int]] = []  # (hash_count, is_multiline, paren_depth)
    code_buf: list[str] = []
    code_lineno = 1
    prev_allows_regex = True

    def flush_code() -> None:
        if code_buf:
            events.append((code_lineno, "code", "", "".join(code_buf)))
            code_buf.clear()

    def append_code(chunk: str) -> None:
        nonlocal code_lineno
        if not code_buf:
            code_lineno = lineno
        code_buf.append(chunk)

    while i < n:
        if block_comment_depth > 0:
            if src.startswith("/*", i):
                block_comment_depth += 1
                i += 2
            elif src.startswith("*/", i):
                block_comment_depth -= 1
                i += 2
                if block_comment_depth == 0 and code_buf:
                    code_buf.append(" ")
            else:
                if src[i] == "\n":
                    flush_code()
                    lineno += 1
                i += 1
            continue

        if in_ext_regex is not None:
            close_delim = "/" + ("#" * in_ext_regex)
            if src[i] == "\\":
                if i + 1 < n and src[i + 1] != "\n":
                    append_code(src[i : i + 2])
                    i += 2
                else:
                    append_code("\\")
                    i += 1
                continue
            if src.startswith(close_delim, i):
                append_code(close_delim)
                i += len(close_delim)
                in_ext_regex = None
                prev_allows_regex = False
                continue
            if src[i] == "\n":
                flush_code()
                lineno += 1
                i += 1
            else:
                append_code(src[i])
                i += 1
            continue

        if in_string is not None:
            hc, is_multiline = in_string
            close_delim = ('"""' if is_multiline else '"') + ("#" * hc)
            if src.startswith(close_delim, i):
                append_code(close_delim)
                i += len(close_delim)
                in_string = None
                prev_allows_regex = False
                continue
            if not is_multiline and src[i] == "\n":
                flush_code()
                lineno += 1
                i += 1
                in_string = None
                prev_allows_regex = True
                continue
            esc_prefix = "\\" + ("#" * hc)
            if src.startswith(esc_prefix, i):
                after = i + len(esc_prefix)
                if after < n and src[after] == "(":
                    append_code(src[i : after + 1])
                    i = after + 1
                    interp_stack.append((hc, is_multiline, 1))
                    in_string = None
                    prev_allows_regex = True
                    continue
                if after < n:
                    if src[after] == "\n":
                        append_code(src[i:after])
                        flush_code()
                        lineno += 1
                        i = after + 1
                    else:
                        append_code(src[i : after + 1])
                        i = after + 1
                    continue
            if src[i] == "\n":
                flush_code()
                lineno += 1
                i += 1
            else:
                append_code(src[i])
                i += 1
            continue

        ch = src[i]
        if ch == "\n":
            flush_code()
            lineno += 1
            i += 1
            prev_allows_regex = True
            continue
        if ch in (" ", "\t", "\ufeff"):
            append_code(ch)
            i += 1
            continue
        if src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j == -1 else j
            continue
        if src.startswith("/*", i):
            block_comment_depth = 1
            i += 2
            continue
        if ch == "/" and prev_allows_regex:
            end_idx = _scan_bare_regex_end(src, i)
            if end_idx is not None:
                append_code(src[i : end_idx + 1])
                i = end_idx + 1
                prev_allows_regex = False
                continue
        if interp_stack:
            if ch == "(":
                hc, ml, depth = interp_stack[-1]
                interp_stack[-1] = (hc, ml, depth + 1)
                append_code("(")
                i += 1
                prev_allows_regex = True
                continue
            if ch == ")":
                hc, ml, depth = interp_stack[-1]
                append_code(")")
                i += 1
                if depth == 1:
                    interp_stack.pop()
                    in_string = (hc, ml)
                else:
                    interp_stack[-1] = (hc, ml, depth - 1)
                    prev_allows_regex = False
                continue

        if ch == '"' or ch == "#":
            hc = 0
            while i + hc < n and src[i + hc] == "#":
                hc += 1
            if i + hc < n and src[i + hc] == '"':
                if src.startswith('"""', i + hc):
                    append_code(src[i : i + hc + 3])
                    i += hc + 3
                    in_string = (hc, True)
                else:
                    append_code(src[i : i + hc + 1])
                    i += hc + 1
                    in_string = (hc, False)
                continue
            if hc >= 1 and i + hc < n and src[i + hc] == "/":
                append_code(src[i : i + hc + 1])
                i += hc + 1
                in_ext_regex = hc
                continue

        if ch == "#":
            matched_kw: str | None = None
            for kw in ("elseif", "endif", "else", "if"):
                end = i + 1 + len(kw)
                if src.startswith(kw, i + 1) and (end == n or not (src[end].isalnum() or src[end] == "_")):
                    matched_kw = kw
                    break
            if matched_kw is not None:
                flush_code()
                dir_lineno = lineno
                i += 1 + len(matched_kw)
                if matched_kw in ("if", "elseif"):
                    cond_parts: list[str] = []
                    while i < n and src[i] != "\n":
                        if block_comment_depth > 0:
                            if src.startswith("/*", i):
                                block_comment_depth += 1
                                i += 2
                            elif src.startswith("*/", i):
                                block_comment_depth -= 1
                                i += 2
                                if block_comment_depth == 0:
                                    cond_parts.append(" ")
                            else:
                                i += 1
                        elif src.startswith("//", i):
                            j = src.find("\n", i)
                            i = n if j == -1 else j
                            break
                        elif src.startswith("/*", i):
                            block_comment_depth = 1
                            i += 2
                        else:
                            cond_parts.append(src[i])
                            i += 1
                    events.append((dir_lineno, "directive", matched_kw, "".join(cond_parts).strip()))
                else:
                    events.append((dir_lineno, "directive", matched_kw, ""))
                prev_allows_regex = True
                continue

        if ch.isalpha() or ch == "_":
            j = i + 1
            while j < n and (src[j].isalnum() or src[j] == "_"):
                j += 1
            word = src[i:j]
            append_code(word)
            i = j
            prev_allows_regex = word in _REGEX_PREFIX_KEYWORDS
            continue

        if ch.isdigit():
            j = i + 1
            while j < n and (src[j].isalnum() or src[j] in ("_", ".")):
                j += 1
            append_code(src[i:j])
            i = j
            prev_allows_regex = False
            continue

        append_code(ch)
        i += 1
        prev_allows_regex = ch not in (")", "]", "}", "'")

    flush_code()
    return events


def check_debug_only_test_hooks(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    for path in iter_swift_files(root / "CatLife"):
        # Stack entries: (branch_unreachable_in_release, any_prior_branch_guaranteed_true_in_release).
        stack: list[tuple[bool, bool]] = []
        for lineno, kind, directive, payload in _iter_swift_code_and_directives(path.read_text(encoding="utf-8")):
            if kind == "directive":
                if directive == "if":
                    val = eval_release_condition(payload)
                    stack.append((val is False, val is True))
                elif directive == "elseif":
                    if stack:
                        _, prior_true = stack[-1]
                        val = eval_release_condition(payload)
                        stack[-1] = (prior_true or (val is False), prior_true or (val is True))
                elif directive == "else":
                    if stack:
                        _, prior_true = stack[-1]
                        stack[-1] = (prior_true, True)
                elif directive == "endif":
                    if stack:
                        stack.pop()
                continue
            if any(unreachable for unreachable, _ in stack):
                continue
            for token in DEBUG_ONLY_TOKENS:
                if token in payload:
                    violations.append(
                        Violation(
                            "debug-only-test-hooks",
                            rel(root, path),
                            lineno,
                            f"`{token}` must be gated inside `#if DEBUG` so it never ships in Release",
                        )
                    )
    return violations


def parse_localization_file(path: Path) -> dict[str, str]:
    pairs: dict[str, str] = {}
    for m in STRING_ENTRY_RE.finditer(path.read_text(encoding="utf-8")):
        pairs[m.group(1)] = m.group(2)
    return pairs


def normalize_format_specs(value: str) -> list[str]:
    """Resolve printf placeholders (including flags/width/precision like `%02d`, `%.1f`) to an
    ordered per-argument type vector `[arg1, arg2, ...]`.

    Handles positional specifiers (`%2$@ %1$d`) by binding each type to its 1-based argument slot
    rather than sorting alphabetically, so swapped argument types (`%1$d %2$@` vs `%@ %d`) are caught.
    """
    cleaned = value.replace("%%", "")
    matches = list(PRINTF_SPEC_RE.finditer(cleaned))
    if not matches:
        return []
    has_positional = any(m.group(1) is not None for m in matches)
    if not has_positional:
        out: list[str] = []
        for m in matches:
            if m.group(2):
                out.append("%d")
            if m.group(3):
                out.append("%d")
            out.append(f"%{m.group(4)}")
        return out
    slots: dict[int, str] = {}
    seq = 1
    for m in matches:
        pos_str, star_w, star_p, conv = m.group(1), m.group(2), m.group(3), f"%{m.group(4)}"
        if star_w:
            slots[seq] = "%d"
            seq += 1
        if star_p:
            slots[seq] = "%d"
            seq += 1
        if pos_str is not None:
            idx = int(pos_str)
            if idx <= 0:
                return [f"INVALID_POS_{idx}:{conv}"]
        else:
            idx = seq
            seq += 1
        if idx in slots and slots[idx] != conv:
            return [f"CONFLICT_POS_{idx}:{slots[idx]}!={conv}"]
        slots[idx] = conv
    max_idx = max(slots)
    return [slots.get(i, "MISSING") for i in range(1, max_idx + 1)]


def check_trilingual_parity(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    loc_dir = root / "CatLife" / "Localization"
    files = {
        "zh-Hans": loc_dir / "GameStrings+ZH.swift",
        "zh-Hant": loc_dir / "GameStrings+ZHT.swift",
        "en": loc_dir / "GameStrings+EN.swift",
    }
    tables: dict[str, dict[str, str]] = {}
    for lang, path in files.items():
        if not path.is_file():
            violations.append(Violation("trilingual-parity", rel(root, path), None, f"Missing localization file for {lang}"))
            return violations
        tables[lang] = parse_localization_file(path)

    all_keys = sorted(set().union(*tables.values()))
    for key in all_keys:
        missing = [lang for lang, table in tables.items() if key not in table]
        if missing:
            violations.append(
                Violation(
                    "trilingual-parity",
                    "CatLife/Localization",
                    None,
                    f"Key `{key}` missing from: {', '.join(missing)}",
                )
            )
            continue
        empties = [lang for lang, table in tables.items() if not table[key].strip()]
        if empties and len(empties) < len(tables):
            violations.append(
                Violation(
                    "trilingual-parity",
                    "CatLife/Localization",
                    None,
                    f"Key `{key}` is empty in {', '.join(empties)} but non-empty in other locales",
                )
            )
        specs = {lang: normalize_format_specs(table[key]) for lang, table in tables.items()}
        if not (specs["zh-Hans"] == specs["zh-Hant"] == specs["en"]):
            violations.append(
                Violation(
                    "trilingual-parity",
                    "CatLife/Localization",
                    None,
                    f"Format specifier mismatch for `{key}`: zh-Hans={specs['zh-Hans']}, zh-Hant={specs['zh-Hant']}, en={specs['en']}",
                )
            )
    return violations


def check_design_rules(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    for path in iter_swift_files(root / "CatLife" / "Views"):
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        has_image_renderer = False
        has_light_pin = False
        for lineno, raw in enumerate(lines, 1):
            code = strip_line_comment(raw)
            if SYSTEM_BLUR_RE.search(code):
                violations.append(
                    Violation(
                        "design-no-system-blur",
                        rel(root, path),
                        lineno,
                        "System blur material is banned; use WarmGlassBackground / PaperCard tokens",
                    )
                )
            if ZERO_SHADOW_RE.search(code):
                violations.append(
                    Violation(
                        "design-diffuse-shadows",
                        rel(root, path),
                        lineno,
                        "Hard `radius: 0` shadow is banned; use diffuse shadows (radius >= 2)",
                    )
                )
            if "lint:allow-decorative-stamp" not in raw:
                for m in FONT_SIZE_RE.finditer(code):
                    size = float(m.group(1))
                    if size < 11.0:
                        violations.append(
                            Violation(
                                "design-11pt-floor",
                                rel(root, path),
                                lineno,
                                f"Font size {size:g}pt violates 11pt floor (use RoomTheme.font >= 11pt)",
                            )
                        )
            if "ImageRenderer(" in code:
                has_image_renderer = True
            if ".environment(\\.colorScheme, .light)" in code:
                has_light_pin = True
                # Light scheme pin must wrap background surfaces rather than sitting inside a dynamic .background(...)
                for nxt_idx in range(lineno, min(len(lines), lineno + 10)):
                    nxt_code = strip_line_comment(lines[nxt_idx]).strip()
                    if not nxt_code:
                        continue
                    if not nxt_code.startswith("."):
                        break
                    if nxt_code.startswith(".background("):
                        violations.append(
                            Violation(
                                "design-daylight-keepsake-export",
                                rel(root, path),
                                nxt_idx + 1,
                                "Place `.environment(\\.colorScheme, .light)` AFTER `.background(...)` so exported keepsake mats stay daylight-colored in Dark Mode",
                            )
                        )
                        break
            if ("rareBadgeFill" in code or "RoomTheme.gold" in code) and (".foregroundStyle(.white)" in code or ".foregroundColor(.white)" in code):
                violations.append(
                    Violation(
                        "design-gold-takes-espresso",
                        rel(root, path),
                        lineno,
                        "White text on gold fill is banned; pair gold surfaces with RoomTheme.rareBadgeInk",
                    )
                )
            if PUBLIC_VIEW_RE.match(code):
                violations.append(
                    Violation(
                        "views-no-public-modifier",
                        rel(root, path),
                        lineno,
                        "App-target SwiftUI views should remain internal (omit unnecessary `public`)",
                    )
                )
            if RAW_ROOM_KEY_RE.search(code):
                violations.append(
                    Violation(
                        "views-use-gamestrings-helpers",
                        rel(root, path),
                        lineno,
                        'Use `GameStrings.roomName(...)` instead of raw `"room.\\(...)"` lookup',
                    )
                )
        if has_image_renderer and not has_light_pin:
            violations.append(
                Violation(
                    "design-daylight-keepsake-export",
                    rel(root, path),
                    None,
                    "Views using ImageRenderer must pin `.environment(\\.colorScheme, .light)` for daylight keepsakes",
                )
            )
    return violations


def check_localization_idiomatic_copy(root: Path) -> list[Violation]:
    """Catch repeated ablation copy failures: mechanical ZHT verbs, duplicate classifiers, singular-unsafe EN."""
    violations: list[Violation] = []
    loc_dir = root / "CatLife" / "Localization"
    zht_path = loc_dir / "GameStrings+ZHT.swift"
    if zht_path.is_file():
        for key, value in parse_localization_file(zht_path).items():
            for bad, replacement in (("導出", "匯出"), ("保存", "儲存"), ("間房間", "間房 / 個房間")):
                if bad in value:
                    violations.append(
                        Violation(
                            "localization-idiomatic-copy",
                            rel(root, zht_path),
                            None,
                            f"Key `{key}` uses non-idiomatic Traditional Chinese `{bad}`; prefer `{replacement}`",
                        )
                    )
    zh_path = loc_dir / "GameStrings+ZH.swift"
    if zh_path.is_file():
        for key, value in parse_localization_file(zh_path).items():
            if "间房间" in value:
                violations.append(
                    Violation(
                        "localization-idiomatic-copy",
                        rel(root, zh_path),
                        None,
                        f"Key `{key}` contains redundant classifier `间房间`; use `间猫房` or `个房间`",
                    )
                )
    en_path = loc_dir / "GameStrings+EN.swift"
    if en_path.is_file():
        for key, value in parse_localization_file(en_path).items():
            if EN_PLURAL_DAYS_RE.search(value):
                violations.append(
                    Violation(
                        "localization-idiomatic-copy",
                        rel(root, en_path),
                        None,
                        f"Key `{key}` uses singular-unsafe `{value}` (reads '1 Days' on day 1); use `Day %d ...`",
                    )
                )
    return violations


def check_a11y_and_card_hygiene(root: Path) -> list[Violation]:
    """Catch repeated ablation UI failures: VoiceOver swallowing buttons, decorative symbols exposed, missing monospacedDigit."""
    violations: list[Violation] = []
    for path in iter_swift_files(root / "CatLife" / "Views"):
        lines = path.read_text(encoding="utf-8").splitlines()
        # 1. Brace-scoped check: .accessibilityElement(children: .ignore|.combine) must not wrap Button/ShareLink
        block_stack: list[dict[str, object]] = []
        last_closed_by_depth: dict[int, dict[str, object]] = {}
        for lineno, raw in enumerate(lines, 1):
            clean = strip_strings_and_comments(raw)
            stripped = clean.strip()
            has_interactive = bool(re.search(r"\b(Button|ShareLink)\s*(\(|\{)", clean))
            if has_interactive:
                for blk in block_stack:
                    blk["has_interactive"] = True
            for ch in clean:
                if ch == "{":
                    block_stack.append({"start": lineno, "has_interactive": False})
                elif ch == "}":
                    if block_stack:
                        closed = block_stack.pop()
                        if closed["has_interactive"] and block_stack:
                            block_stack[-1]["has_interactive"] = True
                        last_closed_by_depth[len(block_stack)] = closed
            m = A11Y_SWALLOW_RE.search(clean)
            if m and "lint:allow-a11y-swallow" not in raw:
                target_blk = last_closed_by_depth.get(len(block_stack))
                if target_blk and target_blk["has_interactive"]:
                    violations.append(
                        Violation(
                            "a11y-container-swallows-button",
                            rel(root, path),
                            lineno,
                            f"`.accessibilityElement(children: .{m.group(1)})` wraps an interactive Button/ShareLink (started line {target_blk['start']}); use `.contain` or scope summary to non-interactive content",
                        )
                    )
            elif stripped and not stripped.startswith(".") and not stripped.startswith("}") and not stripped.startswith(")") and "RoundedRectangle" not in stripped and "strokeBorder" not in stripped and "fill(" not in stripped:
                last_closed_by_depth.pop(len(block_stack), None)

    # 2. Keepsake/Card checks in RoomCardViews.swift
    room_cards = root / "CatLife" / "Views" / "RoomCardViews.swift"
    if room_cards.is_file():
        lines = room_cards.read_text(encoding="utf-8").splitlines()
        # 2a. CardView / PosterView structs rendering formatted/interpolated counters must use .monospacedDigit()
        i = 0
        while i < len(lines):
            m = CARD_STRUCT_RE.match(strip_line_comment(lines[i]))
            if not m:
                i += 1
                continue
            struct_name = m.group(1)
            start_line = i + 1
            depth = 0
            started = False
            body_lines: list[str] = []
            while i < len(lines):
                clean = strip_strings_and_comments(lines[i])
                body_lines.append(strip_line_comment(lines[i]))
                for ch in clean:
                    if ch == "{":
                        depth += 1
                        started = True
                    elif ch == "}":
                        depth -= 1
                i += 1
                if started and depth == 0:
                    break
            joined = "\n".join(body_lines)
            renders_numbers = bool(re.search(r"(GameStrings\.format|\\\([^)]*(Count|days|level|Level|total|Total|got|Got|value|Value))", joined))
            if renders_numbers and ".monospacedDigit()" not in joined:
                violations.append(
                    Violation(
                        "design-monospaced-digit-counters",
                        rel(root, room_cards),
                        start_line,
                        f"`{struct_name}` renders numeric counters without `.monospacedDigit()`",
                    )
                )

        # 2b. Decorative Image(systemName:) in RoomCardViews.swift outside Button/ShareLink must hide or label for VoiceOver
        brace_depth = 0
        interactive_depths: list[int] = []
        clean_lines = [strip_strings_and_comments(raw) for raw in lines]
        for idx, raw in enumerate(lines):
            code = strip_line_comment(raw)
            clean = clean_lines[idx]
            if re.search(r"\b(Button|ShareLink)\s*(\(|\{)", clean):
                interactive_depths.append(brace_depth)
            for pos, ch in enumerate(clean):
                if ch == "{":
                    brace_depth += 1
                elif ch == "}":
                    brace_depth = max(0, brace_depth - 1)
                    if interactive_depths and brace_depth <= interactive_depths[-1]:
                        rest = clean[pos + 1 :].strip()
                        if not rest:
                            for look in range(idx + 1, min(len(clean_lines), idx + 4)):
                                candidate = clean_lines[look].strip()
                                if candidate:
                                    rest = candidate
                                    break
                        # Keep interactive scope open across multi-trailing closures like `Button { ... } label: { ... }`
                        if not re.match(r"^,?\s*label\s*:\s*\{", rest):
                            while interactive_depths and brace_depth <= interactive_depths[-1]:
                                interactive_depths.pop()
            if "Image(systemName:" in code and not interactive_depths:
                window = "\n".join(strip_line_comment(lines[j]) for j in range(idx, min(len(lines), idx + 8)))
                if ".accessibilityHidden(true)" not in window and ".accessibilityLabel(" not in window:
                    violations.append(
                        Violation(
                            "a11y-decorative-symbols-hidden",
                            rel(root, room_cards),
                            idx + 1,
                            "Decorative `Image(systemName:)` in keepsake card must specify `.accessibilityHidden(true)` (or an explicit `.accessibilityLabel`)",
                        )
                    )
    return violations


def check_share_immutability(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    share_file = root / "CatGameCore" / "Sources" / "CatGameCore" / "DiaryShareContent.swift"
    if not share_file.is_file():
        return violations
    for lineno, raw in enumerate(share_file.read_text(encoding="utf-8").splitlines(), 1):
        code = strip_line_comment(raw)
        if "inout DiaryGameState" in code or re.search(r"\b(coins|energy|xp|ownedFurniture)\s*[+\-]?=", code):
            violations.append(
                Violation(
                    "share-zero-reward-immutability",
                    rel(root, share_file),
                    lineno,
                    "Sharing helpers must stay pure and never grant coins, energy, XP, or items",
                )
            )
    return violations


def check_version_release_sync(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    plist_path = root / "CatLife" / "Info.plist"
    release_path = root / "CatLife" / "Views" / "AppRelease.swift"
    if not plist_path.is_file() or not release_path.is_file():
        return violations

    with plist_path.open("rb") as fh:
        plist = plistlib.load(fh)
    plist_version = str(plist.get("CFBundleShortVersionString", ""))
    plist_build_str = str(plist.get("CFBundleVersion", ""))
    try:
        plist_build = int(plist_build_str)
    except ValueError:
        violations.append(
            Violation("version-release-sync", rel(root, plist_path), None, f"CFBundleVersion must be an integer, got `{plist_build_str}`")
        )
        return violations

    entries: list[tuple[int, str, str, bool]] = []
    for m in APP_RELEASE_ENTRY_RE.finditer(release_path.read_text(encoding="utf-8")):
        entries.append((int(m.group(1)), m.group(2), m.group(3), m.group(4) == "true"))

    if not entries:
        violations.append(Violation("version-release-sync", rel(root, release_path), None, "No AppRelease.history entries found"))
        return violations

    latest_build, latest_version, _, _ = entries[0]
    if latest_build != plist_build or latest_version != plist_version:
        violations.append(
            Violation(
                "version-release-sync",
                rel(root, release_path),
                None,
                f"AppRelease.history.first ({latest_version} ({latest_build})) does not match Info.plist ({plist_version} ({plist_build}))",
            )
        )

    for prev, curr in zip(entries, entries[1:]):
        if prev[0] <= curr[0]:
            violations.append(
                Violation(
                    "version-release-sync",
                    rel(root, release_path),
                    None,
                    f"AppRelease.history builds must be strictly descending ({prev[0]} followed by {curr[0]})",
                )
            )
            break

    by_build = {b: v for b, v, _, _ in entries}
    for legacy_build in (10, 11, 12, 13):
        if by_build.get(legacy_build) != "0.1.0":
            violations.append(
                Violation(
                    "version-release-sync",
                    rel(root, release_path),
                    None,
                    f"Historical build {legacy_build} must remain version 0.1.0 (got {by_build.get(legacy_build)!r})",
                )
            )

    loc_dir = root / "CatLife" / "Localization"
    zh = parse_localization_file(loc_dir / "GameStrings+ZH.swift") if (loc_dir / "GameStrings+ZH.swift").is_file() else {}
    for build, version, _, is_public in entries:
        if is_public:
            for suffix in ("title", "body"):
                key = f"release.{build}.{suffix}"
                if key not in zh:
                    violations.append(
                        Violation(
                            "version-release-sync",
                            rel(root, release_path),
                            None,
                            f"Public release {version} ({build}) is missing localized release notes key `{key}`",
                        )
                    )
    return violations


def check_privacy_target(root: Path) -> list[Violation]:
    cover = root / "CatLife" / "Views" / "CoverView.swift"
    if cover.is_file() and "PRIVACY.md" in cover.read_text(encoding="utf-8"):
        if not (root / "PRIVACY.md").is_file():
            return [
                Violation(
                    "privacy-url-target",
                    "PRIVACY.md",
                    None,
                    "PRIVACY.md is linked by CoverView.swift and must exist at repository root",
                )
            ]
    return []


def iter_sanitization_files(root: Path) -> list[Path]:
    """Enumerate repository files respecting `.gitignore` when inside a Git worktree."""
    if (root / ".git").exists():
        try:
            out = subprocess.check_output(
                ["git", "-C", str(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                stderr=subprocess.DEVNULL,
            )
            paths = [root / item for item in out.decode("utf-8", errors="ignore").split("\0") if item]
            return sorted(p for p in paths if p.is_file())
        except (OSError, subprocess.CalledProcessError):
            pass
    return sorted(p for p in root.rglob("*") if p.is_file())


def check_repo_sanitization(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    scan_suffixes = {".swift", ".py", ".rb", ".sh", ".md", ".txt", ".json", ".log", ".yml", ".yaml"}
    skip_dirs = {".git", ".build", "Assets.xcassets", "CatLife.xcodeproj"}
    exempt_personal_path = {
        "AGENTS.md",
        "ArtSource/build68/furniture3d/render.sh",
        "scripts/verify.sh",
        "scripts/check_repo_rules.py",
        "scripts/test_check_repo_rules.py",
    }
    for path in iter_sanitization_files(root):
        if path.suffix.lower() not in scan_suffixes:
            continue
        rpath = rel(root, path)
        if any(part in skip_dirs for part in path.relative_to(root).parts):
            continue
        text = path.read_text(encoding="utf-8", errors="ignore")
        for lineno, line in enumerate(text.splitlines(), 1):
            if PRIVATE_KEY_RE.search(line) and rpath not in ("scripts/check_repo_rules.py", "scripts/test_check_repo_rules.py"):
                violations.append(Violation("repo-sanitization", rpath, lineno, "Private key material must not be committed"))
            if UDID_RE.search(line) and rpath != "scripts/test_check_repo_rules.py":
                violations.append(Violation("repo-sanitization", rpath, lineno, "Personal device UDID must not be committed"))
            if rpath not in exempt_personal_path and PERSONAL_PATH_RE.search(line):
                violations.append(Violation("repo-sanitization", rpath, lineno, "Hardcoded personal local path must not be committed"))
    return violations


def run_all_checks(root: Path) -> list[Violation]:
    checks = (
        check_core_foundation_only,
        check_views_no_persistence_io,
        check_offline_no_network,
        check_debug_only_test_hooks,
        check_trilingual_parity,
        check_localization_idiomatic_copy,
        check_design_rules,
        check_a11y_and_card_hygiene,
        check_share_immutability,
        check_version_release_sync,
        check_privacy_target,
        check_repo_sanitization,
    )
    violations: list[Violation] = []
    for check in checks:
        violations.extend(check(root))
    return violations


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent)
    args = parser.parse_args(argv)
    violations = run_all_checks(args.root.resolve())
    if violations:
        for v in violations:
            print(v.format(), file=sys.stderr)
        print(f"Repo rule check FAILED: {len(violations)} violation(s).", file=sys.stderr)
        return 1
    print("Repo rule check OK: all architecture, localization, design, release, and privacy invariants passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
