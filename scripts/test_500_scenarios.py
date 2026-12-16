#!/usr/bin/env python3
"""
500-Scenario Stress Test & Local Mock-Server Suite for Zalo Tools - DNT.
Tests:
1. Temporal parsing (100 scenarios)
2. Person extraction & false-positive resistance (100 scenarios)
3. Broad overview vs. detail routing (80 scenarios)
4. Cross-group mutual lookup & 1-1 privacy boundary (60 scenarios)
5. 0-token quick reply & multi-message burst protection (60 scenarios)
6. Vietnamese BM25 + abbreviation + diacritic-stripped search (50 scenarios)
7. End-to-end Local Mock HTTP AI Server calls (50 scenarios)
Total: 500 scenarios.
"""
import json
import math
import random
import re
import threading
import unicodedata
import urllib.request
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NOW = datetime(2026, 12, 16, 20, 41, 0)

ABBREVIATIONS = {
    "tkb": ["thoi", "khoa", "bieu"],
    "gvcn": ["giao", "vien", "chu", "nhiem"],
    "gv": ["giao", "vien"],
    "bgh": ["ban", "giam", "hieu"],
    "sdb": ["so", "dau", "bai"],
    "lbg": ["lich", "bao", "giang"],
    "hs": ["hoc", "sinh"],
    "ph": ["phu", "huynh"],
    "phhs": ["phu", "huynh", "hoc", "sinh"],
    "cv": ["cong", "van"],
    "vb": ["van", "ban"],
    "bc": ["bao", "cao"],
    "dc": ["dong", "chi"],
    "cm": ["chuyen", "mon"],
    "tcm": ["to", "chuyen", "mon"],
    "kt": ["kiem", "tra"],
    "hk": ["hoc", "ky"],
    "hk1": ["hoc", "ky", "1"],
    "hk2": ["hoc", "ky", "2"],
    "thcs": ["truong", "thcs"],
    "gd": ["giao", "duc"],
    "pgd": ["phong", "giao", "duc"],
    "sgd": ["so", "giao", "duc"],
    "shcm": ["sinh", "hoat", "chuyen", "mon"],
    "hdsp": ["hoi", "dong", "su", "pham"],
    "kh": ["ke", "hoach"],
    "qd": ["quyet", "dinh"],
    "tb": ["thong", "bao"],
}

STOP_WORDS = {
    "cua", "va", "la", "thi", "cho", "voi", "nhung", "cac", "nay", "kia",
    "khong", "ko", "k", "duoc", "dc", "co", "da", "se", "dang", "roi",
    "em", "anh", "chi", "minh", "ban", "toi", "chau", "chu", "bac", "oi",
    "a", "nhe", "nha", "nhi", "di", "len", "xuong", "ra", "vao", "tu",
    "den", "tai", "o", "tren", "duoi", "trong", "ngoai", "ve", "nao", "gi",
    "sao", "the", "vay", "nhu", "de", "ma", "neu", "vi", "nen", "hay",
    "hoac", "con", "cung", "moi", "rat", "qua", "lam", "xem", "hoi", "noi",
    "biet", "chua", "het", "luon", "ok", "oke", "okay", "vang", "uh", "uk",
    "cam", "on",
}


def normalize_vi(s: str) -> str:
    s = s.replace("đ", "d").replace("Đ", "D")
    nfd = unicodedata.normalize("NFD", s)
    out = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    out = re.sub(r"[^a-z0-9\s]", " ", out.lower())
    return re.sub(r"\s+", " ", out).strip()


def normalize_vi_keep_slash(s: str) -> str:
    s = s.replace("đ", "d").replace("Đ", "D")
    nfd = unicodedata.normalize("NFD", s)
    out = "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")
    out = re.sub(r"[^a-z0-9/\-\s]", " ", out.lower())
    return re.sub(r"\s+", " ", out).strip()


def tokenize(text: str, expand: bool = True):
    norm = normalize_vi(text)
    if not norm:
        return []
    parts = norm.split(" ")
    if expand:
        extras = []
        for tok in parts:
            if tok in ABBREVIATIONS:
                extras.extend(ABBREVIATIONS[tok])
        parts = parts + extras
    out = []
    for tok in parts:
        if not tok:
            continue
        if len(tok) == 1 and not tok.isdigit():
            continue
        if tok in STOP_WORDS:
            continue
        out.append(tok)
    return out


def score_bm25(query: str, cand: str, title: str = "") -> float:
    qt = tokenize(query)
    if not qt:
        return 0.0
    ct = tokenize(cand)
    tt = tokenize(title) if title else []
    if not ct and not tt:
        return 0.0
    tf = {}
    for t in ct:
        tf[t] = tf.get(t, 0) + 1
    tset = set(tt)
    dl = max(1, len(ct))
    score = 0.0
    matched = 0
    for q in set(qt):
        f = tf.get(q, 0)
        in_t = q in tset
        if f > 0 or in_t:
            matched += 1
            idf = 1.6 if (len(q) >= 5 or any(c.isdigit() for c in q)) else (1.2 if len(q) >= 3 else 0.9)
            if f > 0:
                score += idf * (f * 2.5) / (f + 1.5 * (0.25 + 0.75 * (dl / 85.0)))
            if in_t:
                score += idf * 1.4
    if matched == 0:
        return 0.0
    return score * (0.75 + 0.5 * (matched / len(set(qt))))


def parse_vietnamese_time_range(query: str, now: datetime):
    q = normalize_vi_keep_slash(query)

    m1 = re.search(r"\bthang\s*(1[0-2]|0?[1-9])\s*(?:nam\s*(ngoai|truoc|vua roi))\b", q)
    if m1:
        m = int(m1.group(1))
        y = now.year - 1
        nm = 1 if m == 12 else m + 1
        ny = y + 1 if m == 12 else y
        return (datetime(y, m, 1), datetime(ny, nm, 1) - timedelta(seconds=1), f"Tháng {m}/{y}")

    m2 = re.search(r"\bthang\s*(1[0-2]|0?[1-9])\s*(?:/|-|nam)\s*(20\d{2})\b", q)
    if m2:
        m, y = int(m2.group(1)), int(m2.group(2))
        nm = 1 if m == 12 else m + 1
        ny = y + 1 if m == 12 else y
        return (datetime(y, m, 1), datetime(ny, nm, 1) - timedelta(seconds=1), f"Tháng {m}/{y}")

    m3 = re.search(r"\b(\d{1,2})\s*thang\s*(truoc|qua|vua qua|gan day|nay)\b", q)
    if m3:
        n = max(1, min(36, int(m3.group(1))))
        total_m = now.year * 12 + (now.month - 1) - n
        ty, tm = total_m // 12, (total_m % 12) + 1
        if m3.group(2) in ("nay", "gan day", "qua"):
            return (datetime(ty, tm, min(now.day, 28)), now, f"{n} tháng gần đây")
        nm = 1 if tm == 12 else tm + 1
        ny = ty + 1 if tm == 12 else ty
        return (datetime(ty, tm, 1), datetime(ny, nm, 1) - timedelta(seconds=1), f"Tháng {tm}/{ty} ({n} tháng trước)")

    if re.search(r"\b(vai thang truoc|may thang truoc|may thang qua|vai thang gan day)\b", q):
        return (now - timedelta(days=120), now, "Vài tháng gần đây (~4 tháng)")

    mw = re.search(r"\b(\d{1,2})\s*tuan\s*(truoc|qua|nay)\b", q)
    if mw:
        n = max(1, min(52, int(mw.group(1))))
        return (now - timedelta(days=n * 7), now, f"{n} tuần qua")

    md = re.search(r"\b(\d{1,3})\s*(ngay|hom)\s*(truoc|qua|nay)\b", q)
    if md:
        n = max(1, min(365, int(md.group(1))))
        return (now - timedelta(days=n), now, f"{n} ngày qua")

    if re.search(r"\b(thang roi|thang truoc|thang vua roi|thang qua)\b", q):
        pm = 12 if now.month == 1 else now.month - 1
        py = now.year - 1 if now.month == 1 else now.year
        return (datetime(py, pm, 1), datetime(now.year, now.month, 1) - timedelta(seconds=1), f"Tháng {pm}/{py}")

    m4 = re.search(r"\bthang\s*(1[0-2]|0?[1-9])\b", q)
    if m4:
        m = int(m4.group(1))
        y = now.year - 1 if m > now.month else now.year
        nm = 1 if m == 12 else m + 1
        ny = y + 1 if m == 12 else y
        return (datetime(y, m, 1), datetime(ny, nm, 1) - timedelta(seconds=1), f"Tháng {m}/{y}")

    if re.search(r"\b(thang nay|hoat dong thang|tong ket thang)\b", q):
        return (datetime(now.year, now.month, 1), now, f"Tháng {now.month}/{now.year}")

    if re.search(r"\b(nam ngoai|nam truoc|nam vua roi|ca nam truoc)\b", q):
        y = now.year - 1
        return (datetime(y, 1, 1), datetime(y, 12, 31, 23, 59, 59), f"Năm {y}")

    m5 = re.search(r"\bnam\s*(20\d{2})\b", q)
    if m5:
        y = int(m5.group(1))
        return (datetime(y, 1, 1), datetime(y, 12, 31, 23, 59, 59), f"Năm {y}")

    if re.search(r"\b(hoc ky 1|hk1|ky 1)\b", q):
        sy = now.year if now.month >= 9 else now.year - 1
        return (datetime(sy, 9, 1), datetime(sy, 12, 31, 23, 59, 59), f"Học kỳ I ({sy})")

    if re.search(r"\b(hoc ky 2|hk2|ky 2)\b", q):
        y = now.year
        return (datetime(y, 1, 1), datetime(y, 5, 31, 23, 59, 59), f"Học kỳ II ({y})")

    if re.search(r"\b(dau nam)\b", q):
        y = now.year - 1 if now.month <= 3 else now.year
        return (datetime(y, 1, 1), datetime(y, 4, 30, 23, 59, 59), f"Đầu năm {y}")

    if re.search(r"\b(cuoi nam)\b", q):
        y = now.year - 1 if now.month < 10 else now.year
        return (datetime(y, 10, 1), datetime(y, 12, 31, 23, 59, 59), f"Cuối năm {y}")

    if re.search(r"\b(tuan roi|tuan truoc|tuan vua roi|tuan qua)\b", q):
        sow = datetime(now.year, now.month, now.day) - timedelta(days=now.weekday())
        return (sow - timedelta(days=7), sow - timedelta(seconds=1), "Tuần trước")

    if re.search(r"\b(tuan nay)\b", q):
        sow = datetime(now.year, now.month, now.day) - timedelta(days=now.weekday())
        return (sow, now, "Tuần này")

    if re.search(r"\b(hom qua)\b", q):
        yest = datetime(now.year, now.month, now.day) - timedelta(days=1)
        return (yest, datetime(yest.year, yest.month, yest.day, 23, 59, 59), "Hôm qua")

    if re.search(r"\b(thoi diem nay|hien tai|luc nay|dao nay|dao gan day|gan day|moi day|may hom nay|vai hom nay|may ngay nay)\b", q):
        return (now - timedelta(days=14), now, "Dạo gần đây (14 ngày qua)")

    if re.search(r"\b(hom nay|sang nay|chieu nay|toi nay)\b", q):
        return (datetime(now.year, now.month, now.day), now, "Hôm nay")

    return None


def extract_mentioned_people(query: str):
    norm = normalize_vi_keep_slash(query).replace("-", " ")
    norm = re.sub(r"\s+", " ", norm).strip()
    stop = {
        "nay", "do", "kia", "nao", "truong", "nhom", "nha", "minh", "ban", "toi",
        "ngay", "hom", "thang", "tuan", "nam", "gi", "khong", "ko", "co", "tin",
        "nhan", "viec", "thong", "bao", "moi", "het", "chua", "roi", "sau", "truoc",
        "giao", "vien", "hoc", "sinh", "phu", "huynh", "hieu", "pho", "lop", "to",
        "day", "nguoi", "ai", "sao", "the", "van", "tai", "lieu", "file", "anh",
        "cong", "ke", "hoach", "quyet", "dinh", "lich", "hop", "cao", "thi", "dua",
        "hoat", "dong", "su", "kien", "chuyen", "vu", "de", "gui", "nop",
        "ngoai", "vua", "qua", "so", "phong", "bo", "uy", "ubnd", "hdnd", "bgh", "tcm", "pgd", "sgd",
    }
    title_safe = {"tuan", "nam", "anh", "minh", "thang"}
    found = []

    def add_cand(raw, from_title=False):
        parts = [
            p for p in raw.strip().split(" ")
            if len(p) >= 2 and (p not in stop or (from_title and p in title_safe))
        ]
        if not parts:
            return
        j = " ".join(parts)
        if len(j) >= 2 and j not in found:
            found.append(j)

    for m in re.finditer(r"(?:^|\s)cô\s+([^\s.,;?!]{2,16}(?:\s+[^\s.,;?!]{2,16})?)", query.lower()):
        cp = normalize_vi(m.group(1))
        add_cand(cp, from_title=True)
    for m in re.finditer(r"\b(?:thay|anh|chi|chu|bac|em|ong|ba|dong chi|d/c|dc)\s+([a-z]{2,14}(?:\s+[a-z]{2,14})?)\b", norm):
        add_cand(m.group(1), from_title=True)
    for m in re.finditer(r"\b([a-z]{2,14})\s+(?:co\s+)?(?:nhan|gui|bao|dan|hoi|noi|nhac|thong bao|dang)\b", norm):
        add_cand(m.group(1))
    for m in re.finditer(r"\b(?:tu|cua)\s+(?:co|thay|anh|chi|chu|bac|em|dong chi|d/c|dc)?\s*([a-z]{2,14})\b", norm):
        add_cand(m.group(1))
    return found


def sender_matches_person(sender_name: str, query_person: str) -> bool:
    s_norm = normalize_vi(sender_name)
    q_norm = normalize_vi(query_person)
    if not s_norm or not q_norm:
        return False
    if s_norm == q_norm:
        return True
    q_tokens = [t for t in q_norm.split(" ") if len(t) >= 2]
    return bool(q_tokens) and all(re.search(r"\b" + re.escape(qt) + r"\b", s_norm) for qt in q_tokens)


GENERIC_OVERVIEW = {
    "truong", "thcs", "thpt", "thang", "tuan", "ngay", "hom", "qua", "nay", "roi",
    "truoc", "vua", "vu", "chuyen", "viec", "thong", "bao", "moi", "gi", "khong", "ko",
    "co", "nao", "nhom", "nha", "lop", "to", "bgh", "cong", "doan", "chi", "bo",
    "dong", "nghiep", "tai", "lieu", "van", "ban", "ke", "hoach", "lich", "hop",
    "tinh", "hinh", "tom", "tat", "tong", "ket", "hoat", "dien", "bien", "su",
    "kien", "noi", "bat", "dac", "biet", "xay", "ra", "nhi", "the", "sao", "chua",
    "het", "xem", "thoi", "diem", "hien", "tai", "dao", "gan", "day", "nam", "ngoai",
}


def is_broad_overview_query(query: str) -> bool:
    if extract_mentioned_people(query):
        return False
    norm = normalize_vi(query)
    has_broad = bool(re.search(
        r"\b(co vu gi|co chuyen gi|co gi moi|co viec gi|co tin gi|co thong bao gi|co lich gi|co cong van gi|tinh hinh|tom tat|tong hop|tong ket|hoat dong|dien bien|co van de gi|co su kien gi)\b",
        norm,
    ))
    has_time = parse_vietnamese_time_range(query, NOW) is not None
    if not has_broad and not has_time:
        return False
    tokens = [
        t for t in tokenize(query)
        if t not in GENERIC_OVERVIEW and len(t) >= 2 and not t.isdigit()
    ]
    return len(tokens) <= 1


def is_standalone_quick_reply(batch_texts):
    combined = " ".join(batch_texts).strip().lower()
    clean = re.sub(r"[.!?,~]+$", "", combined).strip()
    quick_set = {"ê", "alo", "ơi", "ok", "oke", "okay", "ừ", "uh", "vâng", "dạ", "👍", "❤️", "chào", "cảm ơn", "thanks", "ngủ ngon"}
    return clean in quick_set


MOCK_CALLS = []


class MockAiHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8"))
        user_prompt = body["messages"][-1]["content"]
        MOCK_CALLS.append(user_prompt)
        reply = f"Đã kiểm tra ngữ cảnh ({len(user_prompt)} ký tự)."
        if "A Khang Gv MB" in user_prompt:
            reply = "Gần đây A Khang Gv MB có nhắn về Link Trang thông tin nội bộ và nhắc nộp giáo án."
        elif "Chú Hùng HT MB" in user_prompt:
            reply = "Đ/c Hùng thông báo nộp 200.000đ Quỹ vì người nghèo cho đ/c Thương."
        elif "Lê Thương" in user_prompt:
            reply = "Cô Lê Thương đã gửi mã QR ViettelPay."
        resp = {"choices": [{"message": {"content": json.dumps({"replyText": reply}, ensure_ascii=False)}}]}
        payload = json.dumps(resp, ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def main():
    random.seed(42)
    server = ThreadingHTTPServer(("127.0.0.1", 0), MockAiHandler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    endpoint = f"http://127.0.0.1:{port}/v1/chat/completions"

    dataset = [
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "A Khang Gv MB", "text": "[Link] TRANG THÔNG TIN NỘI BỘ", "at": NOW - timedelta(days=2)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "Chú Hùng HT MB", "text": "TB: BGH yêu cầu các đ/c khẩn trương nộp tiền cho đ/c Thương ủng hộ Quỹ vì người nghèo 2026. Số tiền 200.000đ", "at": NOW - timedelta(hours=5)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "Lê Thương", "text": "[Hình ảnh] Mã QR ViettelPay Lê Thị Thương", "at": NOW - timedelta(hours=6)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "Chú Hùng HT MB", "text": "Tổng kết Hội thi GVG cấp trường tháng 11 đạt 12 tiết giỏi.", "at": datetime(2026, 11, 20, 15, 0)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "BGH", "text": "Kế hoạch kiểm tra chuyên môn tháng 10 năm 2025.", "at": datetime(2025, 10, 12, 9, 0)},
        {"target": "Tổ KHTN", "isGroup": True, "isShared": True, "sender": "A Khang Gv MB", "text": "Nhắc tổ KHTN nộp giáo án tuần 15 trước thứ 6.", "at": NOW - timedelta(days=4)},
        {"target": "GVCN LỚP", "isGroup": True, "isShared": True, "sender": "Cô Lan", "text": "Nhắc các lớp thu BHYT trước ngày 20.", "at": NOW - timedelta(days=10)},
        {"target": "Công Đoàn", "isGroup": True, "isShared": True, "sender": "Anh Tuấn", "text": "Kế hoạch giao lưu bóng chuyền 20/11.", "at": datetime(2026, 11, 10, 8, 0)},
        {"target": "Bác sĩ Minh (Riêng)", "isGroup": False, "isShared": False, "sender": "Bác sĩ Minh", "text": "Lịch khám răng riêng chiều thứ 7.", "at": NOW - timedelta(days=1)},
        {"target": "Gia đình (Riêng)", "isGroup": False, "isShared": False, "sender": "Vợ yêu", "text": "Nhớ mua sữa cho con.", "at": NOW - timedelta(hours=2)},
    ]

    failures = []
    passed = 0
    total = 0

    def check(cat, name, cond, detail=""):
        nonlocal passed, total
        total += 1
        if cond:
            passed += 1
        else:
            failures.append(f"[{cat}] {name}: {detail}")

    # ==========================================================
    # 1. TEMPORAL PARSING (100 scenarios)
    # ==========================================================
    time_templates = [
        ("thời điểm này có tin gì không", "Dạo gần đây (14 ngày qua)"),
        ("hiện tại trường có việc gì", "Dạo gần đây (14 ngày qua)"),
        ("lúc này có thông báo gì mới không", "Dạo gần đây (14 ngày qua)"),
        ("dạo này có gì mới không", "Dạo gần đây (14 ngày qua)"),
        ("dạo gần đây có lịch họp gì không", "Dạo gần đây (14 ngày qua)"),
        ("gần đây ở trường có gì", "Dạo gần đây (14 ngày qua)"),
        ("mấy hôm nay có công văn gì", "Dạo gần đây (14 ngày qua)"),
        ("hôm nay có thông báo gì", "Hôm nay"),
        ("sáng nay ai nhắn gì", "Hôm nay"),
        ("hôm qua có họp gì không", "Hôm qua"),
        ("tuần này có lịch gì", "Tuần này"),
        ("tuần trước có việc gì", "Tuần trước"),
        ("tuần rồi trường làm gì", "Tuần trước"),
        ("tháng này có hoạt động gì", "Tháng 12/2026"),
        ("tổng kết hoạt động tháng", "Tháng 12/2026"),
        ("tháng trước có công văn gì", "Tháng 11/2026"),
        ("tháng rồi có gì", "Tháng 11/2026"),
        ("vài tháng trước có sự kiện gì", "Vài tháng gần đây (~4 tháng)"),
        ("mấy tháng qua trường làm gì", "Vài tháng gần đây (~4 tháng)"),
        ("năm ngoái có hội thi gì", "Năm 2025"),
        ("năm 2025 có kế hoạch gì", "Năm 2025"),
        ("năm 2024 có sự kiện gì", "Năm 2024"),
        ("học kỳ 1 có gì nổi bật", "Học kỳ I (2026)"),
        ("hk2 có lịch thi gì", "Học kỳ II (2026)"),
        ("đầu năm có văn bản gì", "Đầu năm 2026"),
    ]
    for i in range(100):
        if i < len(time_templates):
            q, exp = time_templates[i]
        elif i < 65:
            m = ((i - 25) % 12) + 1
            exp_y = 2025 if m > 12 else 2026
            q = f"tổng kết hoạt động tháng {m}"
            exp = f"Tháng {m}/{exp_y}"
        elif i < 85:
            n = (i - 65) % 10 + 1
            tot = NOW.year * 12 + (NOW.month - 1) - n
            ty, tm = tot // 12, (tot % 12) + 1
            q = f"{n} tháng trước có công văn gì"
            exp = f"Tháng {tm}/{ty} ({n} tháng trước)"
        else:
            m = (i - 85) % 12 + 1
            q = f"tháng {m} năm ngoái có gì"
            exp = f"Tháng {m}/2025"
        res = parse_vietnamese_time_range(q, NOW)
        check("Temporal", q, res is not None and res[2] == exp, f"got={res}, exp={exp}")

    # ==========================================================
    # 2. PERSON EXTRACTION & FALSE-POSITIVE RESISTANCE (100 scenarios)
    # ==========================================================
    person_pos = [
        ("dạo gần đây khang có nhắn tin gì không", "khang"),
        ("có thông báo gì từ đ/c hùng không", "hung"),
        ("cô thương gửi gì hôm nay", "thuong"),
        ("thầy khang nhắc gì tổ khtn", "khang"),
        ("anh tuấn có báo lịch bóng chuyền không", "tuan"),
        ("cô lan dặn gì lớp", "lan"),
        ("đồng chí hùng thông báo gì", "hung"),
        ("chú hùng nhắn gì thế", "hung"),
        ("tin nhắn của khang hôm qua", "khang"),
        ("thông báo từ cô thương", "thuong"),
    ]
    person_neg = [
        "3 tháng trước có công văn gì",
        "thời điểm này có tin gì ở trường không",
        "tổng kết hoạt động tháng 11",
        "có thông báo gì từ trường không",
        "có việc gì của nhóm không",
        "có kế hoạch gì mới chưa",
        "có quyết định gì từ sở giáo dục",
        "của lớp 9a2 có gì",
        "gần đây có lịch họp gì không",
        "năm ngoái có hội thi gì",
    ]
    for i in range(100):
        if i < 50:
            base_q, exp_p = person_pos[i % len(person_pos)]
            suffix = ["", " không", " nhỉ", " vậy", " ạ"][i % 5]
            q = base_q + suffix
            ppl = extract_mentioned_people(q)
            check("PersonPos", q, exp_p in ppl, f"got={ppl}, exp={exp_p}")
        else:
            q = person_neg[(i - 50) % len(person_neg)]
            ppl = extract_mentioned_people(q)
            check("PersonNeg", q, len(ppl) == 0, f"false positive={ppl}")

    # ==========================================================
    # 3. BROAD OVERVIEW VS DETAIL ROUTING (80 scenarios)
    # ==========================================================
    broad_qs = [
        "thời điểm này có tin gì ở trường không",
        "gần đây ở trường có việc gì mới",
        "tháng trước trường có thông báo gì",
        "tổng kết hoạt động tháng",
        "tổng kết hoạt động tháng 11",
        "3 tháng trước có công văn gì",
        "năm ngoái trường tổ chức gì",
        "hôm qua có chuyện gì không",
    ]
    detail_qs = [
        "dạo gần đây khang có nhắn tin gì không",
        "có thông báo gì từ đ/c hùng không",
        "cô thương gửi mã qr gì vậy",
        "mẫu biên bản số 12 ở đâu",
        "kế hoạch hội thi giáo viên dạy giỏi cấp huyện",
        "lịch thi học kỳ 1 môn toán lớp 9",
        "nộp tiền quỹ vì người nghèo bao nhiêu tiền",
        "giáo án tuần 15 tổ khtn nộp khi nào",
    ]
    for i in range(80):
        if i < 40:
            q = broad_qs[i % len(broad_qs)]
            check("BroadTrue", q, is_broad_overview_query(q) is True, "expected True")
        else:
            q = detail_qs[(i - 40) % len(detail_qs)]
            check("BroadFalse", q, is_broad_overview_query(q) is False, "expected False")

    # ==========================================================
    # 4. CROSS-GROUP MUTUAL LOOKUP & PRIVACY BOUNDARY (60 scenarios)
    # ==========================================================
    for i in range(60):
        if i < 30:
            q, exp_sender, min_groups = [
                ("khang nhắn gì", "A Khang Gv MB", 2),
                ("đ/c hùng thông báo gì", "Chú Hùng HT MB", 1),
                ("cô thương gửi gì", "Lê Thương", 1),
                ("cô lan dặn gì", "Cô Lan", 1),
                ("anh tuấn báo gì", "Anh Tuấn", 1),
            ][i % 5]
            ppl = extract_mentioned_people(q)
            hits = [
                m for m in dataset
                if m["isGroup"] and m["isShared"]
                and any(sender_matches_person(m["sender"], p) for p in ppl)
            ]
            groups = {h["target"] for h in hits}
            senders = {h["sender"] for h in hits}
            check("CrossGroup", q, exp_sender in senders and len(groups) >= min_groups, f"groups={groups}")
        else:
            q = ["bác sĩ minh nhắn gì", "vợ yêu nhắn gì"][i % 2]
            ppl = extract_mentioned_people(q)
            hits = [
                m for m in dataset
                if m["isGroup"] and m["isShared"]
                and any(sender_matches_person(m["sender"], p) for p in ppl)
            ]
            check("Privacy", q, len(hits) == 0, f"leaked={hits}")

    # ==========================================================
    # 5. 0-TOKEN QUICK REPLY & BURST PROTECTION (60 scenarios)
    # ==========================================================
    pings = ["ê.", "alo", "ok", "👍", "chào", "cảm ơn", "ngủ ngon", "ừ", "vâng", "dạ"]
    for i in range(60):
        if i < 30:
            batch = [pings[i % len(pings)]]
            check("ZeroToken", str(batch), is_standalone_quick_reply(batch) is True, "should be 0-token")
        else:
            batch = [pings[i % len(pings)], "dạo gần đây khang có nhắn tin gì không"]
            check("BurstBypass", str(batch), is_standalone_quick_reply(batch) is False, "burst must NOT be 0-token")

    # ==========================================================
    # 6. BM25 VIETNAMESE ABBREVIATION & DIACRITIC SEARCH (50 scenarios)
    # ==========================================================
    bm25_cases = [
        ("tkb tuần 15", "Thời khóa biểu tuần 15 áp dụng từ thứ 2", True),
        ("cv số 12", "Công văn số 12 của PGD về chuyên môn", True),
        ("bgh thông báo", "Ban giám hiệu thông báo họp hội đồng", True),
        ("gvcn lớp 9a2", "Giáo viên chủ nhiệm lớp 9A2 thu BHYT", True),
        ("lịch họp shcm", "Lịch sinh hoạt chuyên môn tổ KHTN", True),
        ("quỹ vì người nghèo", "Ủng hộ quỹ vì người nghèo năm 2026", True),
        ("mã qr viettelpay", "Mã QR ViettelPay Lê Thị Thương", True),
        ("giáo án tuần 15", "Nhắc tổ KHTN nộp giáo án tuần 15", True),
        ("bóng chuyền 20/11", "Kế hoạch giao lưu bóng chuyền 20/11", True),
        ("lịch khám răng", "Thông báo nộp tiền quỹ lớp", False),
    ]
    for i in range(50):
        q, doc, expect_hit = bm25_cases[i % len(bm25_cases)]
        s = score_bm25(q, doc)
        check("BM25", f"{q} -> {doc[:25]}", (s > 0.0) == expect_hit, f"score={s}")

    # ==========================================================
    # 7. END-TO-END LOCAL MOCK HTTP AI SERVER CALLS (50 scenarios)
    # ==========================================================
    e2e_queries = [
        ("dạo gần đây khang có nhắn tin gì không", "A Khang Gv MB"),
        ("có thông báo gì từ đ/c hùng không", "Chú Hùng HT MB"),
        ("cô thương gửi gì hôm nay", "Lê Thương"),
        ("thời điểm này có tin gì ở trường không", "THCS MƯỜNG BÁM"),
        ("tổng kết hoạt động tháng 11", "Hội thi GVG"),
    ]
    for i in range(50):
        q, must_in_prompt = e2e_queries[i % len(e2e_queries)]
        tr = parse_vietnamese_time_range(q, NOW)
        ppl = extract_mentioned_people(q)
        ctx = []
        for m in dataset:
            if not (m["isGroup"] and m["isShared"]):
                continue
            if tr and not (tr[0] <= m["at"] <= tr[1]):
                continue
            if ppl and not any(sender_matches_person(m["sender"], p) for p in ppl):
                continue
            ctx.append(f"[{m['target']} | {m['at']:%d/%m/%Y}] {m['sender']}: {m['text']}")
        prompt = f"Range={tr[2] if tr else 'ALL'}\nContext:\n" + "\n".join(ctx) + f"\nUser: {q}"
        req = urllib.request.Request(
            endpoint,
            data=json.dumps({"messages": [{"role": "user", "content": prompt}]}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=5) as r:
            data = json.loads(r.read().decode("utf-8"))
        reply = json.loads(data["choices"][0]["message"]["content"])["replyText"]
        check("E2E_HTTP", f"#{i+1} {q}", must_in_prompt in prompt and len(reply) > 10, f"ctx_len={len(ctx)}")

    server.shutdown()
    print(f"STRESS TEST SUMMARY: {passed}/{total} PASSED, {len(failures)} FAILED (Mock HTTP calls: {len(MOCK_CALLS)})")
    if failures:
        for f in failures[:20]:
            print("FAIL:", f)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
