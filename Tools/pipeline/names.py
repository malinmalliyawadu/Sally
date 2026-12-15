"""Name cleanup shared by every source: one place decides what a place is called.

Source names carry junk that truncates badly on a car screen and says things the record
already says elsewhere:

- an appended street address: "Catchpool Camp Ground - 1039 Coast Road" (moved to `address`
  when that is empty)
- rules and status in brackets or after a dash: "(self-contained only)", "- SC only",
  "(paid)", "(CLOSED - FLOOD DAMAGE)", "(register at bar after 16:00)" (rules become
  `selfContainedOnly`, instructions move to `note`, closed places are dropped)
- codes and labels: "T3: Glenfalls Campsite", "Tapotupotu Campground (Icon)",
  "Akapoua Bay Campsite Scenic", "Whakapapa Holiday Park (WHP)"
- marketing tails: "Alpine Pacific Holiday Park : Kaikōura Accommodation",
  "the desi depot - Indian Supermarket"
- several names in one tag: "大华超市;Dahua Supermarket"
- shouting and all-lowercase: "PAIN & KERSHAW", "fruit & veg"
- a sentence where a name should be: 'Unofficial camping, sign "Area open for camping" on
  the gate.' (moved to `note`; the place gets a generated name)

Alternative names in brackets ("Lake Pearson (Moana Rua) Campsite"), macrons, "&" and
numbers that are part of the name ("Castlecliff Beach Freedom Camping #1") are kept.
"""

from __future__ import annotations

import re
from collections import Counter
from dataclasses import dataclass, field

stats: Counter = Counter()
examples: list[tuple[str, str]] = []

STREET_WORDS = (
    r"road|rd|street|st|avenue|ave|highway|hwy|drive|dr|lane|ln|place|pl|terrace|tce|crescent|cres|"
    r"way|parade|quay|esplanade|boulevard|blvd|grove|close|square|track|valley road"
)
ADDRESS_TAIL = re.compile(
    rf"^\d+[A-Za-z]?(?:/\d+)?\s+(?:[A-Z\u0100-\u017f][\w'\u2019\u0100-\u017f-]*\s+)*(?:{STREET_WORDS})\.?$", re.I
)
SC_WORDS = re.compile(r"self[\s-]*contained|\bc?sc\b|\bcsv\b|\bscc\b", re.I)
SC_ONLY_NAME = re.compile(r"^(?:c?sc|self[\s-]*contained)\b.*\bonly\b", re.I)
CLOSED = re.compile(r"\bclosed\b|\bpermanently shut\b", re.I)
INSTRUCTION = re.compile(r"^(attn|attention|register|pay|book|phone|call|note|please|ask)\b", re.I)
LOCATION_HINT = re.compile(r"^(adjacent to|behind|next to|opposite|beside|near|across from)\b", re.I)
LABEL_ONLY = re.compile(
    r"^(paid|free|fee|donation|koha|icon|overnight[\w\s]*|freedom[\w\s/]*|camping[\w\s]*|campervans?[\w\s]*|"
    r"motorhomes?[\w\s]*|free camping[\w\s]*)$",
    re.I,
)
ACRONYM = re.compile(r"^[A-Z]{2,4}$")
DOC_CATEGORY_TAIL = re.compile(r"\b(Campsite|Campground|Camping Area)\s+(Scenic|Serviced|Standard|Basic)$")
CAMP_CODE_PREFIX = re.compile(r"^[A-Z]\d{1,2}\s*(?::|-)?\s+(?=[A-Z\u0100-\u017f][a-z\u0100-\u017f][^()]*\b(?:Campsite|Campground|Camp)\b)")
NON_SC = re.compile(r"non[\s-]*self[\s-]*contained|non[\s-]*sc\b", re.I)
LEADING_GENERIC = re.compile(r"^(?:freedom camping site|freedom camping|free camping|overnight parking)\s*-\s*", re.I)
SHOP_DESCRIPTOR = re.compile(
    r"supermarket|super market|shop|store|mart|market|products|food|grocer|grocery|source|outlet|world|spices?|"
    r"organics?|bulk|refill|wholesale|warehouse|middle eastern|mediterranean|indian|asian|korean|chinese|japanese|"
    r"persian|sri lankan|filipino|african|pacific|halal",
    re.I,
)
KEEP_UPPER = {
    "NZMCA", "DOC", "YMCA", "YHA", "RSA", "TECT", "BP", "NPD", "NZ", "SH", "A&P", "RV", "CSC", "SC",
    "ISM", "NJK", "KC", "CJ", "DH", "GS", "AK", "MP", "ASP", "TOP", "AA", "BBQ", "LPG", "DIY", "MYLK", "KOSCO", "POL",
}


@dataclass
class Cleaned:
    name: str | None
    address: str | None = None
    notes: list[str] = field(default_factory=list)
    self_contained: bool = False
    closed: bool = False


def _sentence(text: str) -> str:
    text = text.strip().rstrip(".")
    return text[:1].upper() + text[1:] + "." if text else ""


def _case(name: str) -> str:
    letters = [c for c in name if c.isalpha()]
    if not letters:
        return name
    if not any(c.islower() for c in letters):
        words = re.findall(r"[A-Za-z\u00c0-\u017f]+", name)
        if not any(len(w) >= 4 and w.upper() not in KEEP_UPPER for w in words):
            return name  # an acronym or a short brand: "V-MART" has MART, "BP 2go" stays
        return re.sub(
            r"[A-Za-z\u00c0-\u017f]+(?:'[A-Za-z]+)?",
            lambda m: m.group(0) if m.group(0).upper() in KEEP_UPPER or len(m.group(0)) <= 1 else m.group(0).capitalize(),
            name,
        )
    if not any(c.isupper() for c in letters):
        return name[:1].upper() + name[1:]  # sentence case: "fruit & veg" -> "Fruit & veg"
    return name


def clean(name: str | None, kind: str, generic=None) -> Cleaned:
    """Clean one source name. `generic(name)` says when what is left names nothing ("Free
    Campground"); the caller then generates a name."""
    if not name:
        return Cleaned(None)
    original = name
    result = Cleaned(name)

    # Several names in one tag: take the first one written in Latin letters.
    if ";" in name:
        parts = [p.strip() for p in name.split(";") if p.strip()]
        latin = [p for p in parts if re.search(r"[A-Za-z]", p)]
        name = (latin or parts)[0]

    # A sentence, not a name.
    if '"' in name or (name.endswith(".") and len(name.split()) >= 6):
        result.notes.append(_sentence(name))
        result.name = None
        stats["sentence_moved_to_note"] += 1
        return _finish(result, original)

    if kind == "camp" and SC_ONLY_NAME.match(name):
        result.self_contained = True
        result.name = None
        stats["rule_only_name"] += 1
        return _finish(result, original)

    # Bracketed rules, status, codes and directions. Alternative names stay.
    def bracket(m: re.Match) -> str:
        inner = m.group(1).strip()
        if CLOSED.search(inner):
            result.closed = True
            return ""
        if NON_SC.search(inner):
            result.notes.append(_sentence(inner))
            return ""
        if SC_WORDS.search(inner):
            result.self_contained = True
            return ""
        if INSTRUCTION.match(inner):
            result.notes.append(_sentence(re.sub(r"^(attn|attention)\s*:\s*", "", inner, flags=re.I)))
            return ""
        if LOCATION_HINT.match(inner):
            result.notes.append(_sentence(inner))
            return ""
        if LABEL_ONLY.match(inner) or ACRONYM.match(inner):
            return ""
        return m.group(0)

    name = re.sub(r"\s*\(([^()]*)\)", bracket, name).strip()
    if CLOSED.search(name) and re.search(r"[-:]\s*closed\b|^closed\b", name, re.I):
        result.closed = True

    if kind == "camp":
        name = CAMP_CODE_PREFIX.sub("", name)
        name = LEADING_GENERIC.sub("", name) or name
        name = DOC_CATEGORY_TAIL.sub(r"\1", name)

    # Tails after a separator.
    for _ in range(3):
        m = re.match(r"^(.*\S)\s*(?:\s-\s|,\s|\s\|\s|\s:\s)\s*(.+)$", name)
        if not m:
            break
        head, tail = m.group(1).strip(), m.group(2).strip()
        sep = name[len(m.group(1)):len(name) - len(m.group(2))].strip()
        if ADDRESS_TAIL.match(tail):
            if not result.address:
                result.address = tail
            name = head
            stats["address_tail"] += 1
            continue
        if CLOSED.search(tail) and len(tail.split()) <= 4:
            result.closed = True
            name = head
            continue
        if SC_WORDS.search(tail) and not NON_SC.search(tail) and (kind == "camp") and (generic is None or generic(tail) or "only" in tail.lower()):
            result.self_contained = True
            name = head
            continue
        if kind == "camp" and sep == "-" and generic and generic(tail):
            name = head
            continue
        if sep in ("|", ":") and len(head.split()) >= 2:
            name = head
            stats["marketing_tail"] += 1
            continue
        if kind == "supermarket" and sep == "-" and (tail[:1].islower() or SHOP_DESCRIPTOR.search(tail)):
            name = head
            stats["descriptor_tail"] += 1
            continue
        break

    name = re.sub(r"[\s,;:/\-]+$", "", name)
    name = re.sub(r"(?<=[a-z]{3})\.$", "", name)
    name = re.sub(r"^[\s,;:/\-]+", "", name)
    name = re.sub(r"\s+", " ", name).strip()
    name = _case(name)
    if not name or (generic and kind == "camp" and generic(name)):
        result.name = None
    else:
        result.name = name
    return _finish(result, original)


def _finish(result: Cleaned, original: str) -> Cleaned:
    if result.name != original and not result.closed:
        stats["names_changed"] += 1
        examples.append((original, result.name or "(generated)"))
    return result


# Words that repeat the camp type the app already shows beside the name ("Freedom camping
# Evans Bay Marina" reads "Freedom camping, Freedom camping Evans Bay ..." on the car screen).
TYPE_WORDS = {
    "freedom": re.compile(
        r"^(?:freedom|free)[\s-]+camp(?:ing|site|ground)?(?:\s+(?:area|site|spot))?\s*[,:\-]?\s+(?P<lead>.+)$"
        r"|^(?P<trail>.+?)\s+(?:self[\s-]*contained\s+)?(?:freedom|free)[\s-]+camp(?:ing|site|ground)?(?:\s+(?:area|site|spot|reserve))?$",
        re.I,
    ),
    "doc": re.compile(r"^DOC\s+(?P<lead>.+)$|^(?P<trail>.+?)\s+(?:\(DOC\)|DOC)$"),
}
# What is left must still name a place: two or more words, or a feature word.
FEATURE_WORD = re.compile(
    r"\b(reserve|domain|park|beach|bay|marina|wharf|river|stream|creek|lake|point|road|car ?park|club|"
    r"campsite|campground|hall|gardens?|esplanade|lookout|bridge|hill|valley|forest|island|spit|estuary)\b",
    re.I,
)
NOT_A_PLACE = re.compile(r"\b(council|district|city|and|water|toilets?)\b|^the\b", re.I)


kept_bare: list[str] = []


def strip_type_words(name: str, camp_type: str | None) -> str:
    """Drop leading or trailing words that repeat the camp type, when what is left is still a
    proper name: "Freedom camping Evans Bay Marina" is "Evans Bay Marina"; "Bendigo Freedom
    Camping Area" stays (a bare town name would read as the town itself)."""
    pattern = TYPE_WORDS.get(camp_type or "")
    m = pattern.match(name) if pattern else None
    if not m:
        return name
    rest = (m.group("lead") or m.group("trail")).strip(" ,-:")
    rest = re.sub(r"\s+N?SC$", "", rest)  # "Lake Rotomanu NSC": the caller sets the flag
    words = rest.split()
    if NOT_A_PLACE.search(rest) or not (len(words) >= 2 or FEATURE_WORD.search(rest)):
        stats["type_words_kept_bare_remainder"] += 1
        kept_bare.append(name)
        return name
    stats[f"type_words_stripped_{camp_type}"] += 1
    examples.append((name, rest))
    return rest


def apply(places: list[dict], generic) -> list[dict]:
    """Clean every place's name in place; drop places whose name says they are closed."""
    out = []
    for p in places:
        if not p.get("name"):
            out.append(p)
            continue
        c = clean(p["name"], p["kind"], generic)
        if c.closed:
            stats[f"closed_dropped_{p['kind']}"] += 1
            examples.append((p["name"], "(dropped: closed)"))
            continue
        if c.address and not p.get("address"):
            p["address"] = c.address
        if c.notes:
            existing = p.get("note")
            extra = " ".join(n for n in c.notes if not existing or n.rstrip(".").lower() not in existing.lower())
            p["note"] = " ".join(x for x in (extra, existing) if x) or None
        camp = p.get("camp")
        if c.self_contained and camp is not None and camp.get("selfContainedOnly") is None:
            camp["selfContainedOnly"] = True
            stats["self_contained_from_name"] += 1
        if c.name is None:
            p["name"] = None
            if not p.get("_name_template"):
                if p["kind"] == "camp":
                    p["_name_template"] = "Freedom camping" if (camp or {}).get("type") == "freedom" else "Campsite"
                else:
                    p["_name_template"] = p.get("brand") or "Unnamed"
        else:
            p["name"] = strip_type_words(c.name, (camp or {}).get("type")) if p["kind"] == "camp" else c.name
            if p["kind"] == "camp" and p["name"] != c.name and camp.get("selfContainedOnly") is None:
                if re.search(r"\bNSC\b|non[\s-]*self[\s-]*contained", c.name, re.I):
                    camp["selfContainedOnly"] = False
                elif re.search(r"self[\s-]*contained|\bSC\b", c.name, re.I):
                    camp["selfContainedOnly"] = True
        out.append(p)
    return out
