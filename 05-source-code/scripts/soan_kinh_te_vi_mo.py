# Soạn nội dung khóa "Kinh tế học vĩ mô": ghép tập tin Word của giảng viên với phần soạn
# thêm (mục tiêu, câu hỏi), ra noi-dung-cXX.json cho mỗi chương và một trang xem trước.
#
# Mỗi soan-cXX.txt là một chương. Cú pháp từng dòng:
#   # số | tên chương                 == mã | tên bài
#   ~ mục tiêu                        ### tiêu đề nhỏ
#   @a-b            chép khối a..b của file Word (đoạn, bảng, hình theo thứ tự trong file)
#   @a[1-3,5]       chép bảng a, chỉ lấy các hàng đó (hàng 0 là tiêu đề, luôn có)
#   @a-b che n [chữ]     ví dụ: hiện n đoạn đầu, giấu phần còn lại sau nút bấm
#   @a-b giai [chữ]      giấu toàn bộ
#   @BAI 1 2        đề bài toán ở Phần C4 và lời giải (giấu) ở Phần D4
#   !d / !v tiêu đề      khung đỏ / vàng, gồm các dòng chữ ngay sau đó
#   ? [mức][G] câu hỏi   rồi "* đáp án đúng", "- đáp án sai", "> giải thích"
#                        mức: NB nhận biết, TH thông hiểu, VD vận dụng; G: câu gốc trong Word
#   N bài | câu hỏi | đáp số        câu nhập số
#   Dòng khác là một đoạn văn (HTML được giữ nguyên). Y_d, AS_{LR} thành chỉ số dưới.
#
# Chạy từ thư mục gốc dự án, chỉ cần Python: python 05-source-code/scripts/soan_kinh_te_vi_mo.py
import base64
import json
import random
import re
import zipfile
from html import escape
from pathlib import Path
from xml.etree import ElementTree

NGUON = Path(__file__).resolve().parents[2] / '00-input/sources/kinh te vi mo macroeconomics'
WORD = NGUON / 'BaiHoc_AS-AD_v0.1.docx'
W = '{http://schemas.openxmlformats.org/wordprocessingml/2006/main}'
A = '{http://schemas.openxmlformats.org/drawingml/2006/main}'
R = '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}'
MAU = {'FFF6DD': '#D9A400', 'EAF1F9': '#1F5FA8', 'FBECEA': '#C0392B'}  # nền -> viền
MUC = {'NB': 'Nhận biết', 'TH': 'Thông hiểu', 'VD': 'Vận dụng'}
# Chữ sửa lại so với file Word: (cũ, mới)
SUA_CHU = [
    ('Mỗi vòng, hàng dư ít đi: 5; 3,5; 2,5…', 'Mỗi vòng, hàng dư ít đi: 5; 3,5; 2,4…'),
    ('Ví dụ (bài 9)', 'Ví dụ (bài toán 9)'),
    ('Bốn hệ số biên ở công thức 3, 4, 7, 8', 'Bốn hệ số biên ở hàm thuế, tiêu dùng, đầu tư, nhập khẩu'),
]
PHAN_SO = {  # công thức mà file Word dựng bằng bảng
    142: ('U = U<sub>n</sub> +', 'Y<sub>p</sub> − Y', 'Y<sub>p</sub>', '× 50%'),
    171: ('k =', '1', '1 − C<sub>m</sub>(1 − T<sub>m</sub>) − I<sub>m</sub> + M<sub>m</sub>', ''),
}


def chi_so(chu):
    return re.sub(r'_\{(\w+)\}|(?<=[A-Z])_(\w)', lambda m: f'<sub>{m[1] or m[2]}</sub>', chu)


def khung(nen, ruot):
    return (f'<div style="background:{nen};border-left:4px solid {MAU[nen[1:]]};'
            f'padding:8px 14px;margin:12px 0">{ruot}</div>')


def giau(nhan, ruot):
    return (f'<details style="margin:10px 0"><summary style="cursor:pointer;font-weight:bold;color:#1F5FA8">'
            f'{escape(nhan)}</summary>{ruot}</details>')


class Word:
    def __init__(self, duong_dan):
        with zipfile.ZipFile(duong_dan) as goi:
            self.khoi = list(ElementTree.fromstring(goi.read('word/document.xml'))[0])
            quan_he = ElementTree.fromstring(goi.read('word/_rels/document.xml.rels'))
            self.rel = {q.get('Id'): q.get('Target') for q in quan_he}
            self.anh = {Path(n).name: goi.read(n) for n in goi.namelist() if n.startswith('word/media/')}
        self.da_dung = set()

    @staticmethod
    def _co(rpr, ten):
        nut = rpr.find(W + ten) if rpr is not None else None
        return nut is not None and nut.get(W + 'val') not in ('0', 'false')

    def chu(self, i):
        return ''.join(t.text or '' for t in self.khoi[i].iter(W + 't'))

    def kieu(self, p):
        nut = p.find(f'{W}pPr/{W}pStyle')
        return nut.get(W + 'val') if nut is not None else ''

    def nen(self, p):
        nut = p.find(f'{W}pPr/{W}shd')
        return nut.get(W + 'fill') if nut is not None else ''

    def trong_doan(self, p):
        ra = []
        for r in p.iter(W + 'r'):
            rpr = r.find(W + 'rPr')
            chu = ''
            for nut in r:
                if nut.tag == W + 't':
                    chu += escape(nut.text or '', quote=False)
                elif nut.tag == W + 'br':
                    chu += '<br/>'
                elif nut.tag == W + 'tab':
                    chu += ' '
            if not chu:
                continue
            vi_tri = rpr.find(W + 'vertAlign') if rpr is not None else None
            if vi_tri is not None and vi_tri.get(W + 'val') in ('subscript', 'superscript'):
                the = vi_tri.get(W + 'val')[:3]
                chu = f'<{the}>{chu}</{the}>'
            if self._co(rpr, 'b'):
                chu = f'<b>{chu}</b>'
            if self._co(rpr, 'i'):
                chu = f'<i>{chu}</i>'
            ra.append(chu)
        html = ''.join(ra).replace('</b><b>', '').replace('</i><i>', '').strip()
        html = re.sub(r' {4,}', ' &nbsp;&nbsp;&nbsp; ', html)
        for cu, moi in SUA_CHU:
            html = html.replace(cu, moi)
        return html

    def bang(self, i, chon=None):
        if i in PHAN_SO:
            truoc, tu, mau, sau = PHAN_SO[i]
            return ('<table style="margin:14px auto;font-size:1.15em;border-collapse:collapse"><tbody><tr>'
                    f'<td rowspan="2" style="padding:0 8px"><b>{truoc}</b></td>'
                    f'<td style="text-align:center;border-bottom:1.5px solid;padding:2px 10px">{tu}</td>'
                    f'<td rowspan="2" style="padding:0 8px"><b>{sau}</b></td></tr>'
                    f'<tr><td style="text-align:center;padding:2px 10px">{mau}</td></tr></tbody></table>')
        ra = ['<div class="table-responsive"><table class="table table-bordered table-sm">']
        for so, hang in enumerate(self.khoi[i].findall(W + 'tr')):
            if so and chon is not None and so not in chon:
                continue
            o = ['<br/>'.join(filter(None, map(self.trong_doan, c.iter(W + 'p')))) for c in hang.findall(W + 'tc')]
            if chon is not None:  # bảng cắt bớt: bỏ số thứ tự công thức vì không còn liền nhau
                o[0] = re.sub(r'^((?:<b>)?)\d+\. ', r'\1', o[0])
            if so == 0:
                o = [re.sub(r'</?b>', '', c) for c in o]
                ra.append('<thead class="table-light"><tr>' + ''.join(f'<th>{c}</th>' for c in o) + '</tr></thead><tbody>')
            else:
                ra.append('<tr>' + ''.join(f'<td>{c}</td>' for c in o) + '</tr>')
        return ''.join(ra) + '</tbody></table></div>'

    def html(self, dau, cuoi):
        """HTML của các khối dau..cuoi: gom đoạn cùng khung màu và các mục liệt kê liền nhau."""
        self.da_dung.update(range(dau, cuoi + 1))
        ra, gom, loai = [], [], None

        def dong():
            nonlocal gom, loai
            if gom:
                ra.append('<ul>' + ''.join(f'<li>{g}</li>' for g in gom) + '</ul>' if loai == 'ul'
                          else khung('#' + loai, ''.join(f'<p style="margin:0 0 6px">{g}</p>' for g in gom)))
            gom, loai = [], None

        for i in range(dau, cuoi + 1):
            k = self.khoi[i]
            if k.tag == W + 'tbl':
                dong()
                ra.append(self.bang(i))
                continue
            anh = [self.rel[b.get(R + 'embed')] for b in k.iter(A + 'blip')]
            chu, kieu, nen = self.trong_doan(k), self.kieu(k), self.nen(k)
            moi = 'ul' if kieu == 'ListBullet' else nen if nen in MAU else None
            if moi != loai or (moi == 'EAF1F9' and self.chu(i).startswith('Ví dụ')):
                dong()
            if anh:
                chu_thich = escape(self.chu(i + 1)) if self.kieu(self.khoi[i + 1]) == 'Caption' else ''
                ra += [f'<p style="text-align:center"><img class="img-fluid" src="anh:{Path(a).name}" '
                       f'alt="{chu_thich}"/></p>' for a in anh]
            elif not chu:
                continue
            elif moi:
                gom.append(chu)
                loai = moi
            elif kieu == 'Caption':
                ra.append(f'<p style="text-align:center"><small><i>{chu}</i></small></p>')
            elif kieu.startswith('Heading'):
                ra.append('<h3>' + re.sub(r'^[\d.]+ ', '', chu) + '</h3>')
            else:
                can = k.find(f'{W}pPr/{W}jc')
                giua = can is not None and can.get(W + 'val') == 'center'
                ra.append(f'<p style="text-align:center">{chu}</p>' if giua else f'<p>{chu}</p>')
        dong()
        return ''.join(ra)

    def tim_bai_toan(self, so):
        """(đề, lời giải) của bài toán: cặp chỉ số khối đầu, cuối."""
        def den_moc(dau, la_moc):
            i = dau + 1
            while not la_moc(i):
                i += 1
            return i - 1

        heading = lambda i: self.kieu(self.khoi[i]).startswith('Heading')  # noqa: E731
        de = next(i for i, k in enumerate(self.khoi) if k.tag == W + 'p' and self.chu(i).startswith(f'Bài {so} (slide'))
        giai = next(i for i, k in enumerate(self.khoi) if k.tag == W + 'p' and heading(i) and self.chu(i) == f'Bài {so}')
        return ((de, den_moc(de, lambda i: heading(i) or re.match(r'Bài \d+ \(slide', self.chu(i)))),
                (giai, den_moc(giai, heading)))


def khoang(chu):
    ra = set()
    for phan in chu.split(','):
        dau, _, cuoi = phan.partition('-')
        ra |= set(range(int(dau), int(cuoi or dau) + 1))
    return ra


def lenh_word(word, dong):
    if dong.startswith('@BAI'):
        ra = []
        for so in dong.split()[1:]:
            de, giai = word.tim_bai_toan(so)
            ra.append(word.html(*de) + giau(f'Xem lời giải bài {so}', word.html(giai[0] + 1, giai[1])) + '<hr/>')
            word.da_dung.add(giai[0])
        return ''.join(ra)
    m = re.fullmatch(r'@(\d+)(?:-(\d+))?(?:\[([\d,-]+)\])?(?: (che|giai)(?: (\d+))?(?: (.+))?)?', dong)
    assert m, f'không hiểu lệnh: {dong}'
    dau, cuoi = int(m[1]), int(m[2] or m[1])
    if m[3]:
        word.da_dung.add(dau)
        return word.bang(dau, khoang(m[3]))
    if m[4] == 'giai':
        return giau(m[6] or 'Xem lời giải', word.html(dau, cuoi))
    if m[4] == 'che':
        giua = dau + int(m[5])
        return word.html(dau, giua - 1) + giau(m[6] or 'Tự tính trước, rồi bấm xem lời giải', word.html(giua, cuoi))
    return word.html(dau, cuoi)


def doc_chuong(duong_dan, word):
    chuong, bai, cau, hop = None, None, None, None
    for so_dong, dong in enumerate(duong_dan.read_text(encoding='utf-8').splitlines(), 1):
        dong = dong.strip()
        if not dong:
            hop = None
            continue
        noi = dong[2:].strip()
        if hop and not re.match(r'(@|\?|!|==|###|~ |N \d)', dong):
            hop.append(chi_so(dong))
            continue
        if hop:
            hop = None
        if dong.startswith('# '):
            so, ten = (p.strip() for p in noi.split('|'))
            chuong = {'so': int(so), 'ten': ten, 'bai': []}
        elif dong.startswith('== '):
            ma, ten = (p.strip() for p in dong[3:].split('|'))
            bai = {'ma': ma, 'ten': ten, 'muc_tieu': [], '_phan': [], 'cau_hoi': [], 'nhap_so': []}
            chuong['bai'].append(bai)
        elif dong.startswith('### '):
            bai['_phan'].append(f'<h3>{chi_so(dong[4:])}</h3>')
        elif dong.startswith('~ '):
            bai['muc_tieu'].append(chi_so(noi))
        elif dong.startswith('@'):
            bai['_phan'].append(lenh_word(word, dong))
        elif dong[:3] in ('!d ', '!v '):
            hop = [f'<b>{chi_so(dong[3:])}</b>']
            bai['_phan'].append(('#FBECEA' if dong[1] == 'd' else '#FFF6DD', hop))
        elif dong.startswith('? '):
            m = re.fullmatch(r'\[(NB|TH|VD)\](\[G\])? (.+)', noi)
            assert m, f'{duong_dan.name}:{so_dong}: thiếu mức độ'
            cau = {'ma': f'KTVM-C{chuong["so"]:02}-{bai["ma"]}-Q{len(bai["cau_hoi"]) + 1:02}',
                   'muc': m[1], 'goc': bool(m[2]), 'hoi': m[3], 'dap_an': [], 'giai_thich': ''}
            bai['cau_hoi'].append(cau)
        elif dong.startswith('* '):
            assert not cau['dap_an'], f'{duong_dan.name}:{so_dong}: đáp án đúng phải đứng đầu'
            cau['dap_an'].append(noi)
        elif dong.startswith('- '):
            cau['dap_an'].append(noi)
        elif dong.startswith('> '):
            cau['giai_thich'] = noi
        elif re.match(r'N \d+ \|', dong):
            so, hoi, dap = (p.strip() for p in noi.split('|'))
            bai['nhap_so'].append({'ma': f'KTVM-C{chuong["so"]:02}-{bai["ma"]}-N{len(bai["nhap_so"]) + 1:02}',
                                   'bai_toan': int(so), 'hoi': hoi, 'dap_so': float(dap.replace(',', '.'))})
        elif dong.startswith('<') and not dong.startswith('<b>'):
            bai['_phan'].append(chi_so(dong))
        else:
            bai['_phan'].append(f'<p>{chi_so(dong)}</p>')
    for bai in chuong['bai']:
        bai['html'] = ''.join(
            p if isinstance(p, str) else khung(p[0], ''.join(f'<p style="margin:0 0 6px">{d}</p>' for d in p[1]))
            for p in bai.pop('_phan'))
        xep_dap_an(chuong, bai)
    return chuong


def xep_dap_an(chuong, bai):
    """Rải đều vị trí đáp án đúng trong bài, cố định theo mã bài. Câu đúng/sai giữ thứ tự Đúng, Sai."""
    rd = random.Random(f'KTVM-{chuong["so"]}-{bai["ma"]}')
    nhieu = [c for c in bai['cau_hoi'] if len(c['dap_an']) > 2]
    vi_tri = [k % 4 for k in range(len(nhieu))]
    rd.shuffle(vi_tri)
    for cau in bai['cau_hoi']:
        assert cau['giai_thich'] and len(cau['dap_an']) in (2, 4), cau['ma']
        assert len(set(cau['dap_an'])) == len(cau['dap_an']), cau['ma']
        dung, *sai = cau['dap_an']
        if not sai[1:]:
            assert {dung, *sai} == {'Đúng', 'Sai'}, cau['ma']
            cau['dap_an'] = ['Đúng', 'Sai']
        else:
            rd.shuffle(sai)
            sai.insert(vi_tri[nhieu.index(cau)], dung)
            cau['dap_an'] = sai
        cau['dung'] = cau['dap_an'].index(dung)


def trang_xem_truoc(cac_chuong, word):
    def nhung_anh(html):
        return re.sub(r'src="anh:([^"]+)"', lambda m: 'src="data:image/png;base64,'
                      + base64.b64encode(word.anh[m[1]]).decode() + '"', html)

    muc_luc, than, trang = [], [], 0
    for ch in cac_chuong:
        ten_chuong = f'Chương {ch["so"]}: {ch["ten"]}' if ch['so'] else ch['ten']
        muc_luc.append(f'<h4>{escape(ten_chuong)}</h4>')
        for bai in ch['bai']:
            trang += 1
            muc_luc.append(f'<a href="#b{trang}">{escape(bai["ten"])}</a>')
            p = [f'<article id="b{trang}"><div class="nho">{escape(ten_chuong)}</div><h2>{escape(bai["ten"])}</h2>']
            if bai['muc_tieu']:
                p.append('<div class="mt"><b>Học xong bài này, bạn có thể:</b><ul>'
                         + ''.join(f'<li>{m}</li>' for m in bai['muc_tieu']) + '</ul></div>')
            p.append(nhung_anh(bai['html']))
            if bai['cau_hoi']:
                p.append(f'<h3>Trắc nghiệm ({len(bai["cau_hoi"])} câu)</h3>')
            for so, c in enumerate(bai['cau_hoi'], 1):
                p.append(f'<div class="cau"><div class="nho">{c["ma"]} · {MUC[c["muc"]]} · '
                         f'{"từ tài liệu gốc" if c["goc"] else "<b>AI soạn, cần duyệt</b>"}</div>'
                         f'<p><b>Câu {so}. {escape(c["hoi"])}</b></p><ol type="A">'
                         + ''.join(f'<li{" class=dung" if i == c["dung"] else ""}>{escape(d)}</li>'
                                   for i, d in enumerate(c['dap_an']))
                         + f'</ol><p class="gt">{escape(c["giai_thich"])}</p></div>')
            if bai['nhap_so']:
                p.append(f'<h3>Nhập đáp số ({len(bai["nhap_so"])} câu)</h3><table class="table"><thead><tr><th>Mã</th>'
                         '<th>Câu hỏi</th><th>Đáp số</th></tr></thead><tbody>'
                         + ''.join(f'<tr><td class="nho">{n["ma"]}</td><td>{escape(n["hoi"])}</td>'
                                   f'<td><b>{f"{n["dap_so"]:.10g}".replace(".", ",")}</b></td></tr>' for n in bai['nhap_so'])
                         + '</tbody></table>')
            than.append(''.join(p) + '</article>')
    muc_luc.append('<h4>Cho người duyệt</h4><a href="#hoi-gv">Điểm cần hỏi giảng viên</a>')
    than.append('<article id="hoi-gv"><h2>Điểm cần hỏi giảng viên</h2>' + word.html(452, 453) + '</article>')
    return f'''<!DOCTYPE html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Bản duyệt nội dung: Kinh tế học vĩ mô</title><style>
body{{margin:0;font:16px/1.6 "Segoe UI",Arial,sans-serif;color:#222;background:#f4f5f7}}
nav{{position:fixed;inset:0 auto 0 0;width:290px;overflow:auto;background:#fff;border-right:1px solid #ddd;padding:14px;box-sizing:border-box;font-size:14px}}
nav a{{display:block;padding:4px 6px;color:#1F5FA8;text-decoration:none}}nav a:hover{{background:#eef3fa}}nav h4{{margin:14px 0 4px}}
main{{margin-left:290px;padding:24px}}article{{background:#fff;max-width:860px;margin:0 auto 28px;padding:24px 32px;border:1px solid #e2e4e8;border-radius:8px}}
h2{{margin-top:4px;color:#1F3A5F}}h3{{color:#1F3A5F;margin-top:26px}}img{{max-width:100%;height:auto}}
.table{{border-collapse:collapse;width:100%;margin:12px 0;font-size:15px}}.table td,.table th{{border:1px solid #d5d8dd;padding:5px 9px;text-align:left;vertical-align:top}}.table th{{background:#eef1f5}}
.table-responsive{{overflow-x:auto}}.nho{{font-size:13px;color:#666}}.mt{{border:1px solid #cfd8e3;border-radius:6px;padding:10px 16px}}.mt ul{{margin:4px 0}}
.cau{{border-top:1px solid #e2e4e8;padding:12px 0}}.cau p{{margin:4px 0}}.cau ol{{margin:6px 0}}.dung{{color:#13743a;font-weight:bold}}.dung::after{{content:"  ✓ đúng"}}.gt{{color:#444;background:#f3f7f4;padding:6px 10px}}
@media(max-width:800px){{nav{{position:static;width:auto}}main{{margin:0;padding:8px}}article{{padding:16px}}}}@media print{{nav{{display:none}}main{{margin:0}}}}
</style></head><body><nav><b>Bản duyệt nội dung</b><br>Kinh tế học vĩ mô{''.join(muc_luc)}</nav><main>{''.join(than)}</main></body></html>'''


def main():
    word = Word(WORD)
    cac_chuong = [doc_chuong(p, word) for p in sorted(NGUON.glob('soan-c*.txt'))]
    thu_muc_anh = NGUON / 'anh'
    thu_muc_anh.mkdir(exist_ok=True)
    for ch in cac_chuong:
        for ten in re.findall(r'src="anh:([^"]+)"', ''.join(b['html'] for b in ch['bai'])):
            (thu_muc_anh / ten).write_bytes(word.anh[ten])
        (NGUON / f'noi-dung-c{ch["so"]:02}.json').write_text(
            json.dumps(ch, ensure_ascii=False, indent=1), encoding='utf-8')
        cau = [c for b in ch['bai'] for c in b['cau_hoi']]
        print(f'Chương {ch["so"]}: {len(ch["bai"])} bài, {len(cau)} câu trắc nghiệm '
              f'({sum(c["goc"] for c in cau)} câu gốc), {sum(len(b["nhap_so"]) for b in ch["bai"])} câu nhập số')
    (NGUON / 'xem-truoc.html').write_text(trang_xem_truoc(cac_chuong, word), encoding='utf-8')
    sot = [i for i, k in enumerate(word.khoi) if i not in word.da_dung and (k.tag == W + 'tbl' or word.chu(i).strip())]
    print('Khối trong Word chưa dùng:', '; '.join(f'{i} {word.chu(i)[:28]}' for i in sot))


if __name__ == '__main__':
    main()
