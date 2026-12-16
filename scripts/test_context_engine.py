#!/usr/bin/env python3
"""
Local Mock-Server & End-to-End Context Retrieval Test Suite for Zalo Tools - DNT.
Tests Vietnamese temporal parsing, person extraction across mutual/shared groups,
broad overview vs. detail routing, 0-token quick reply + multi-message burst protection,
and end-to-end HTTP call to a local mock OpenAI/Gemini server.
"""
import json
import re
import threading
import unicodedata
import urllib.request
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NOW = datetime(2026, 12, 16, 20, 35, 0)


def normalize_vi(s: str) -> str:
    s = s.replace("đ", "d").replace("Đ", "D")
    nfd = unicodedata.normalize("NFD", s)
    return "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn")


def parse_vietnamese_time_range(query: str, now: datetime):
    q = normalize_vi(query).lower()
    q = re.sub(r"[^a-z0-9/\-\s]", " ", q)
    q = re.sub(r"\s+", " ", q).strip()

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

    if re.search(r"\b(hom qua)\b", q):
        yest = datetime(now.year, now.month, now.day) - timedelta(days=1)
        return (yest, datetime(yest.year, yest.month, yest.day, 23, 59, 59), "Hôm qua")

    if re.search(r"\b(thoi diem nay|hien tai|luc nay|dao nay|dao gan day|gan day|moi day|may hom nay|vai hom nay|may ngay nay)\b", q):
        return (now - timedelta(days=14), now, "Dạo gần đây (14 ngày qua)")

    return None


def extract_mentioned_people(query: str):
    norm = normalize_vi(query).lower()
    norm = re.sub(r"[^a-z0-9/\s]", " ", norm)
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
        cp = re.sub(r"\s+", " ", re.sub(r"[^a-z\s]", " ", normalize_vi(m.group(1)).lower())).strip()
        add_cand(cp, from_title=True)
    for m in re.finditer(r"\b(?:thay|anh|chi|chu|bac|em|ong|ba|dong chi|d/c|dc)\s+([a-z]{2,14}(?:\s+[a-z]{2,14})?)\b", norm):
        add_cand(m.group(1), from_title=True)
    for m in re.finditer(r"\b([a-z]{2,14})\s+(?:co\s+)?(?:nhan|gui|bao|dan|hoi|noi|nhac|thong bao|dang)\b", norm):
        add_cand(m.group(1))
    for m in re.finditer(r"\b(?:tu|cua)\s+(?:co|thay|anh|chi|chu|bac|em|dong chi|d/c|dc)?\s*([a-z]{2,14})\b", norm):
        add_cand(m.group(1))
    return found


def sender_matches_person(sender_name: str, query_person: str) -> bool:
    s_norm = re.sub(r"\s+", " ", re.sub(r"[^a-z0-9\s]", " ", normalize_vi(sender_name).lower())).strip()
    q_norm = re.sub(r"\s+", " ", re.sub(r"[^a-z0-9\s]", " ", normalize_vi(query_person).lower())).strip()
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
    norm = normalize_vi(query).lower()
    has_broad = bool(re.search(
        r"\b(co vu gi|co chuyen gi|co gi moi|co viec gi|co tin gi|co thong bao gi|co lich gi|co cong van gi|tinh hinh|tom tat|tong hop|tong ket|hoat dong|dien bien|co van de gi|co su kien gi)\b",
        norm,
    ))
    has_time = parse_vietnamese_time_range(query, NOW) is not None
    if not has_broad and not has_time:
        return False
    tokens = [
        t for t in re.findall(r"[a-z0-9]+", norm)
        if t not in GENERIC_OVERVIEW and len(t) >= 2 and not re.match(r"^\d{1,4}$", t)
    ]
    return len(tokens) <= 1


# --- Local Mock AI HTTP Server ---
MOCK_CALLS = []


class MockAiHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8"))
        user_prompt = body["messages"][-1]["content"]
        MOCK_CALLS.append(user_prompt)

        reply = "Dạ mình đã kiểm tra dữ liệu rồi nhé."
        if "A Khang Gv MB" in user_prompt:
            reply = "Gần đây anh Khang có gửi link Trang thông tin nội bộ trong nhóm THCS MƯỜNG BÁM."
        elif "Chú Hùng HT MB" in user_prompt:
            reply = "Đ/c Hùng vừa thông báo trong nhóm THCS MƯỜNG BÁM về việc nộp 200.000đ Quỹ vì người nghèo cho đ/c Thương."
        elif "Tháng 11/2026" in user_prompt or "Hội thi GVG" in user_prompt:
            reply = "Tháng 11/2026 trường tổ chức Hội thi GVG cấp trường và họp chi bộ."
        elif "Năm 2025" in user_prompt or "2025" in user_prompt:
            reply = "Tháng 10/2025 trường có kế hoạch kiểm tra chuyên môn đầu năm."

        resp = {
            "choices": [
                {"message": {"content": json.dumps({"replyText": reply, "usedPromptLen": len(user_prompt)}, ensure_ascii=False)}}
            ]
        }
        payload = json.dumps(resp, ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def main():
    server = ThreadingHTTPServer(("127.0.0.1", 0), MockAiHandler)
    port = server.server_address[1]
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    endpoint = f"http://127.0.0.1:{port}/v1/chat/completions"

    # Simulated Zalo dataset across groups + 1 private unrelated chat
    dataset = [
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "A Khang Gv MB", "text": "[Link] TRANG THÔNG TIN NỘI BỘ", "at": NOW - timedelta(days=2)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "Chú Hùng HT MB", "text": "TB: BGH yêu cầu các đ/c khẩn trương nộp tiền cho đ/c Thương ủng hộ Quỹ vì người nghèo 2026. Số tiền 200.000đ", "at": NOW - timedelta(hours=5)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "Lê Thương", "text": "[Hình ảnh] Mã QR ViettelPay Lê Thị Thương", "at": NOW - timedelta(hours=6)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "Chú Hùng HT MB", "text": "Tổng kết Hội thi GVG cấp trường tháng 11 đạt 12 tiết giỏi.", "at": datetime(2026, 11, 20, 15, 0)},
        {"target": "THCS MƯỜNG BÁM", "isGroup": True, "isShared": True, "sender": "BGH", "text": "Kế hoạch kiểm tra chuyên môn tháng 10 năm 2025.", "at": datetime(2025, 10, 12, 9, 0)},
        {"target": "Tổ KHTN", "isGroup": True, "isShared": True, "sender": "A Khang Gv MB", "text": "Nhắc tổ KHTN nộp giáo án tuần 15 trước thứ 6.", "at": NOW - timedelta(days=4)},
        {"target": "Bác sĩ Minh (Riêng)", "isGroup": False, "isShared": False, "sender": "Bác sĩ Minh", "text": "Lịch khám răng riêng chiều thứ 7.", "at": NOW - timedelta(days=1)},
    ]

    # 1. Temporal parsing assertions
    temporal_cases = [
        ("thời điểm này có tin gì ở trường không", "Dạo gần đây (14 ngày qua)", True),
        ("gần đây ở trường có việc gì mới", "Dạo gần đây (14 ngày qua)", True),
        ("tháng trước trường có thông báo gì", "Tháng 11/2026", True),
        ("tổng kết hoạt động tháng", "Tháng 12/2026", True),
        ("tổng kết hoạt động tháng 11", "Tháng 11/2026", True),
        ("3 tháng trước có công văn gì", "Tháng 9/2026 (3 tháng trước)", True),
        ("tháng 10 năm ngoái có gì", "Tháng 10/2025", True),
        ("năm ngoái trường tổ chức gì", "Năm 2025", True),
        ("năm 2025 có hội thi nào không", "Năm 2025", False),
    ]
    for q, exp_label, exp_broad in temporal_cases:
        tr = parse_vietnamese_time_range(q, NOW)
        assert tr is not None and tr[2] == exp_label, f"Temporal fail for {q!r}: got {tr}"
        broad = is_broad_overview_query(q)
        assert broad == exp_broad, f"Broad fail for {q!r}: got {broad}, expected {exp_broad}"

    # 2. Person extraction & cross-group lookup assertions (including privacy check)
    person_cases = [
        ("dạo gần đây khang có nhắn tin gì không", ["khang"], "Dạo gần đây (14 ngày qua)", ["A Khang Gv MB"]),
        ("có thông báo gì từ đ/c hùng không", ["hung"], None, ["Chú Hùng HT MB"]),
        ("cô thương gửi gì hôm nay", ["thuong"], None, ["Lê Thương"]),
    ]
    for q, exp_people, exp_time, exp_senders in person_cases:
        ppl = extract_mentioned_people(q)
        assert ppl == exp_people, f"People fail for {q!r}: got {ppl}"
        assert not is_broad_overview_query(q), f"Person query must NOT be broad overview: {q!r}"
        tr = parse_vietnamese_time_range(q, NOW)
        if exp_time:
            assert tr and tr[2] == exp_time, f"Time fail for {q!r}: {tr}"
        # Only search shared/mutual groups (never private 1-1 chats!)
        hits = [
            m for m in dataset
            if m["isGroup"] and m["isShared"]
            and (tr is None or (tr[0] <= m["at"] <= tr[1]))
            and any(sender_matches_person(m["sender"], p) for p in ppl)
        ]
        found_senders = {h["sender"] for h in hits}
        for es in exp_senders:
            assert es in found_senders, f"Missing expected sender {es} for {q!r}; got {found_senders}"

    # Privacy boundary test: private 1-1 chat must NOT appear in cross-group lookup
    priv_ppl = extract_mentioned_people("bác sĩ minh có nhắn gì không")
    assert priv_ppl, "Should extract bác sĩ minh"
    priv_hits = [
        m for m in dataset
        if m["isGroup"] and m["isShared"]
        and any(sender_matches_person(m["sender"], p) for p in priv_ppl)
    ]
    assert len(priv_hits) == 0, f"Privacy leak! {priv_hits}"

    # 3. End-to-end Mock HTTP Server loop test (simulating multi-message burst + 0-token skip)
    def simulate_incoming(batch_texts):
        combined = " ".join(batch_texts).strip()
        is_meaningless = combined.lower() in {"ê", "ê.", "alo", "ok", "👍"}
        if is_meaningless:
            return {"mode": "LOCAL_0_TOKEN", "reply": "Ơi, gì thế?" if "ê" in combined.lower() else "NO_REPLY"}
        tr = parse_vietnamese_time_range(combined, NOW)
        ppl = extract_mentioned_people(combined)
        ctx_lines = []
        for m in dataset:
            if not (m["isGroup"] and m["isShared"]):
                continue
            if tr and not (tr[0] <= m["at"] <= tr[1]):
                continue
            if ppl and not any(sender_matches_person(m["sender"], p) for p in ppl):
                continue
            ctx_lines.append(f"[{m['target']} | {m['at']:%d/%m/%Y}] {m['sender']}: {m['text']}")
        prompt = f"Range={tr[2] if tr else 'ALL'}\nContext:\n" + "\n".join(ctx_lines) + f"\nUser: {combined}"
        req = urllib.request.Request(
            endpoint,
            data=json.dumps({"messages": [{"role": "user", "content": prompt}]}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=5) as r:
            data = json.loads(r.read().decode("utf-8"))
        return {"mode": "MOCK_AI_HTTP", "reply": json.loads(data["choices"][0]["message"]["content"])["replyText"]}

    r_ping = simulate_incoming(["ê."])
    assert r_ping["mode"] == "LOCAL_0_TOKEN" and len(MOCK_CALLS) == 0, "Standalone 'ê.' must NOT call AI!"

    r_burst = simulate_incoming(["ê.", "dạo gần đây khang có nhắn tin gì không"])
    assert r_burst["mode"] == "MOCK_AI_HTTP" and "A Khang Gv MB" in MOCK_CALLS[-1] and "Khang" in r_burst["reply"]

    r_hung = simulate_incoming(["có thông báo gì từ đ/c hùng không"])
    assert r_hung["mode"] == "MOCK_AI_HTTP" and "Chú Hùng HT MB" in MOCK_CALLS[-1] and "200.000" in r_hung["reply"]

    r_last_year = simulate_incoming(["tháng 10 năm ngoái trường làm gì"])
    assert r_last_year["mode"] == "MOCK_AI_HTTP" and "Tháng 10/2025" in MOCK_CALLS[-1] and "2025" in r_last_year["reply"]

    server.shutdown()
    print("ALL 16 CONTEXT + MOCK-SERVER E2E TESTS PASSED (Mock HTTP calls:", len(MOCK_CALLS), ")")


if __name__ == "__main__":
    main()
