#!/usr/bin/env python3
"""Prototype of the filename logic planned for Photo Dedupe 1.2 (the Swift NameMatcher mirrors this)."""
import os, re

EDIT_WORDS = r"(?:edit|edited|enhanced(?:[\s_\-]nr)?|nr|hdr|pano|crop|cropped|final|retouched|retouch|export|exported|resized|compressed|small|large|web|copy)"

def normalize(file_name):
    """-> (stem_without_markers, [markers removed])"""
    stem = os.path.splitext(file_name)[0].lower().strip()
    markers = []
    m = re.match(r"^(img)[_\-]e(\d{3,})$", stem)                  # Apple: IMG_E1234 = edited IMG_1234
    if m:
        stem = f"{m.group(1)}_{m.group(2)}"; markers.append("iOS edit")
    for _ in range(5):
        before = stem
        m = re.search(r"\s*\(\d{1,3}\)$", stem)                    # "name (1)"
        if m: stem = stem[:m.start()]; markers.append("copy")
        m = re.search(r"[\s_\-]*copy(?:[\s_\-]*\d+)?$", stem)       # "name copy", "name - Copy 2"
        if m: stem = stem[:m.start()]; markers.append("copy")
        m = re.search(r"[\s_\-]+" + EDIT_WORDS + r"$", stem)        # "name-Edit", "name_edited", "name hdr"
        if m: stem = stem[:m.start()]; markers.append(m.group(0).strip(" _-"))
        m = re.search(r"~\d+$", stem)                               # Pixel "~2"
        if m: stem = stem[:m.start()]; markers.append("copy")
        m = re.search(r"[\-_ ]\d{1,2}$", stem)                      # Lightroom "-2", Android "_1" (only when a real ID remains)
        if m and re.search(r"\d{4,}", stem[:m.start()]): stem = stem[:m.start()]; markers.append("copy")
        if stem == before: break
    return stem.strip(" _-"), markers

def has_id(stem):
    return re.search(r"\d{3,}", stem) is not None or len(stem) >= 8

def link(a, b, same_folder=True, time_delta=None):
    """a, b: file names. -> (strength, reason, edited_name) or None."""
    sa, ma = normalize(a); sb, mb = normalize(b)
    if not sa or sa != sb: return None
    if not has_id(sa) and not (same_folder and ma != mb): return None   # plain words need a copy/edit marker AND the same folder
    if os.path.splitext(a)[0].lower() == os.path.splitext(b)[0].lower() and os.path.splitext(a)[1].lower() == os.path.splitext(b)[1].lower() and same_folder:
        return None                                              # literally the same file name in the same folder
    if time_delta is not None and time_delta > 86400: return None   # collision guard: shot on different days
    strong = same_folder or (time_delta is not None and time_delta <= 2)
    if ma != mb:
        edited = a if len(ma) > len(mb) else b
        original = b if edited == a else a
        what = "iOS edit" if "iOS edit" in (ma + mb) else ((ma + mb)[0] if (ma + mb) else "edit")
        reason = f"{edited} is the edited version of {original}" if what == "iOS edit" else f"same name apart from “{what}”"
        return ("strong" if strong else "medium", reason, edited)
    if os.path.splitext(a)[1].lower() != os.path.splitext(b)[1].lower():
        return ("strong" if strong else "medium", "same name, different format", None)
    return ("strong" if strong else "medium", "same file name in another folder", None)

if __name__ == "__main__":
    tests = [
        ("IMG_9518.HEIC", "IMG_E9518.HEIC", True, "strong"), ("IMG_E5713.HEIC", "IMG_5713.HEIC", True, "strong"),
        ("IMG_9518.HEIC", "IMG_9517.HEIC", True, None), ("IMG_9518.HEIC", "IMG_E9517.HEIC", True, None),
        ("PXL_20240101_123456789.jpg", "PXL_20240101_123456789~2.jpg", True, "strong"),
        ("IMG_20240101_123456.jpg", "IMG_20240101_123456 (1).jpg", True, "strong"),
        ("IMG-20240101-WA0001.jpg", "IMG-20240101-WA0001 (1).jpg", True, "strong"),
        ("DSC_0123.NEF", "DSC_0123.JPG", True, "strong"), ("DSC_0123.jpg", "DSC_0123-Edit.jpg", True, "strong"),
        ("DSC_0123.jpg", "DSC_0123-2.jpg", True, "strong"), ("_DSC1234.jpg", "_DSC1234-Enhanced-NR.jpg", True, "strong"),
        ("beach.jpg", "beach copy.jpg", True, "strong"), ("IMG_0001.JPG", "IMG_0001.JPG", False, "medium"),
        ("IMG_0001.JPG", "IMG_0001.JPG", True, None), ("IMG_0001.JPG", "IMG_E0001.JPG", False, "medium"),
        ("holiday.jpg", "holiday-edit.jpg", True, "strong"), ("holiday.jpg", "holiday-edit.jpg", False, None),   # words only: same folder required
        ("DSC03189.JPG", "IMG_E9514.HEIC", True, None), ("34F81F11-5EDA-4C65-BD1A-09319485FF40.jpg", "IMG_9677.JPEG", True, None),
    ]
    bad = 0
    for a, b, same, want in tests:
        got = link(a, b, same)
        g = got[0] if got else None
        ok = g == want; bad += not ok
        print(("ok  " if ok else "FAIL"), f"{a:<34} {b:<34} same_folder={same!s:<5} -> {got[:2] if got else None}")
    print("failures:", bad)
