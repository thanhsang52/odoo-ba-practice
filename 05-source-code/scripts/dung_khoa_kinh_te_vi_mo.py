# Dựng khóa "Kinh tế học vĩ mô" từ các file noi-dung-cXX.json do soan_kinh_te_vi_mo.py tạo ra.
#
# Mỗi chương thành hai phần: "Chương N: ..." (bảng ký hiệu và các bài học, có trắc nghiệm của
# eLearning) và "Ôn tập chương N" (bảng ghi nhớ, bài toán nhập đáp số, luyện tập tổng hợp, ôn
# câu sai, kiểm tra). Chương 0 là phần "Bắt đầu tại đây".
#
# Chỉ dùng nội bộ: nội dung viết lại từ slide của giảng viên UEH. Khóa chỉ hiện với học viên
# được mời (tài khoản HOC_VIEN_THU).
#
# Chạy từ thư mục "OdooCE20" (xem 05-source-code/scripts/README.md), chỉ trên DB_CHO_PHEP.
# Chạy lại thì chỉ thêm chương chưa có, xếp theo số chương, và cập nhật phần "Bắt đầu tại đây".
# Chương đã có không bị đụng tới, nên tiến độ của học viên được giữ.
import json
import re
from html import escape
from pathlib import Path

DB_CHO_PHEP = 'streamline_elearning'
NGUON = Path('../00-input/sources/kinh te vi mo macroeconomics')
TEN_KHOA = 'Kinh tế học vĩ mô (bản thử nội bộ)'
MO_TA_KHOA = ('<p>Khóa học theo từng chương: bảng ký hiệu, bài học có hình và ví dụ, trắc nghiệm, bài toán, '
              'ôn tập và kiểm tra. Nội dung viết lại từ slide của giảng viên UEH, chỉ dùng nội bộ. '
              'Phần lớn câu hỏi do AI soạn.</p>')
HOC_VIEN_THU = 'hocvien'
MUC_DAT = 70.0
# Đề luyện tập và đề kiểm tra: số câu rút ở mỗi bài học (theo thứ tự bài) và số phút kiểm tra
DE_THI = {
    20: ([2] * 10, 30),
    21: ([4, 3, 3], 15),
}


def ten_phan(ch):
    return f'Chương {ch["so"]}: {ch["ten"]}' if ch['so'] else ch['ten']


def la_bai_hoc(bai):
    return bai['ma'].startswith('bai-') and not bai['ma'].startswith('bai-toan')


def la_on_tap(bai):
    return bai['ma'] == 'ghi-nho' or bai['ma'].startswith('bai-toan')


def html_co_anh(env, html, bai):
    """Thay "anh:tên" bằng file đính kèm của bài. Học viên portal cần access token để xem;
    file không public, nên chỉ ai xem được bài mới có đường dẫn."""
    def nap(m):
        tep = NGUON / 'anh' / m[1]
        dinh_kem = env['ir.attachment'].create({
            'name': tep.name, 'raw': tep.read_bytes(), 'res_model': 'slide.slide', 'res_id': bai.id})
        return f'src="/web/image/{dinh_kem.id}?access_token={dinh_kem.generate_access_token()[0]}"'
    return re.sub(r'src="anh:([^"]+)"', nap, html)


def nut(tieu_de, mo_ta, nhan, dia_chi, tab_moi=False):
    dich = ' target="_blank"' if tab_moi else ''
    return ('<div class="alert alert-warning text-center mt-4">'
            f'<p class="mb-2"><b>{escape(tieu_de)}</b> {escape(mo_ta)}</p>'
            f'<a class="btn btn-primary btn-lg"{dich} href="{escape(dia_chi)}">{escape(nhan)}</a></div>')


def html_bai(env, noi_dung, bai, bai_nhap_so=None):
    phan = [f'<section class="container py-3"><h2>{escape(noi_dung["ten"])}</h2>']
    if noi_dung['muc_tieu']:
        phan.append('<div class="border rounded p-3 mb-3"><b>Học xong bài này, bạn có thể:</b><ul class="mb-0">'
                    + ''.join(f'<li>{m}</li>' for m in noi_dung['muc_tieu']) + '</ul></div>')
    phan.append(html_co_anh(env, noi_dung['html'], bai))
    if noi_dung['cau_hoi']:
        # Khóa "training" mở toàn màn hình và để trắc nghiệm thành mục riêng, học viên dễ bỏ sót
        phan.append(nut(f'Trắc nghiệm ({len(noi_dung["cau_hoi"])} câu).',
                        'Bài được tính là đã học khi bạn trả lời đúng tất cả các câu.',
                        'Làm trắc nghiệm', f'{bai.website_url}?fullscreen=1&quiz=1'))
    if bai_nhap_so:
        phan.append(nut(f'Nhập đáp số ({len(noi_dung["nhap_so"])} câu).',
                        'Làm tròn đúng như câu hỏi yêu cầu. Nếu không gõ được dấu phẩy thập phân, hãy dùng dấu chấm.',
                        'Nhập đáp số', f'/survey/start/{bai_nhap_so.access_token}', tab_moi=True))
    return ''.join(phan) + '</section>'


def cau_trac_nghiem(bai):
    return [{
        'slide_id': bai['id'], 'sequence': i, 'question': c['hoi'],
        'answer_ids': [(0, 0, {'text_value': chu, 'is_correct': j == c['dung'], 'comment': c['giai_thich'],
                               'sequence': j + 1}) for j, chu in enumerate(c['dap_an'])],
    } for i, c in enumerate(bai['cau_hoi'], start=1)]


def giai_thich_dap_so(n):
    """Khi trả lời sai câu nhập số, Odoo chỉ tô đỏ chứ không hiện đáp số, nên ghi vào lời giải thích."""
    dap_so = f'{n["dap_so"]:.10g}'.replace('.', ',')
    return f'Đáp số: {dap_so}\nCách giải: mở "Xem lời giải bài {n["bai_toan"]}" trong bài học.'


def tao_nhap_so(env, ch, noi_dung, chung):
    """Bài Khảo sát nhập đáp số cho một bài "Bài toán". Odoo chỉ nhận số khớp tuyệt đối."""
    de = dict(re.findall(r'<p>(?:<b>)?Bài (\d+)\b(.*?)<details', noi_dung['html'], re.S))
    khao_sat = env['survey.survey'].create({
        **chung,
        'title': f'Kinh tế vĩ mô, chương {ch["so"]}: {noi_dung["ten"]}',
        'questions_selection': 'all',
        'description': '<p>Giải ra giấy rồi nhập đáp số. Đáp số đúng hiện ngay sau từng câu. '
                       'Làm lại bao nhiêu lần cũng được.</p>',
        'scoring_type': 'scoring_with_answers_after_page',
        'users_can_go_back': False,
    })
    env['survey.question'].create([{
        'survey_id': khao_sat.id,
        'sequence': i,
        'title': n['hoi'],
        'description': f'<p><b>Bài {n["bai_toan"]}{de[str(n["bai_toan"])]}',
        'question_type': 'numerical_box',
        'answer_numerical_box': n['dap_so'],
        'answer_score': 1,
        'reference': n['ma'],
        'explanation': giai_thich_dap_so(n),
    } for i, n in enumerate(noi_dung['nhap_so'], start=1)])
    return khao_sat


def tao_de_thi(env, ch, chung):
    so_cau_moi_bai, phut = DE_THI[ch['so']]
    bai_hoc = [b for b in ch['bai'] if la_bai_hoc(b)]
    assert len(bai_hoc) == len(so_cau_moi_bai), f'chương {ch["so"]}: DE_THI không khớp số bài'
    tong = sum(so_cau_moi_bai)
    chung = {**chung, 'questions_selection': 'random'}
    luyen_tap = env['survey.survey'].create({
        **chung,
        'title': f'Kinh tế vĩ mô, chương {ch["so"]}: luyện tập tổng hợp',
        'description': f'<p>Mỗi lượt gồm {tong} câu rút ngẫu nhiên từ các bài của chương, không giới hạn thời gian. '
                       'Đáp án đúng và lời giải thích hiện ngay sau từng câu.</p>',
        'scoring_type': 'scoring_with_answers_after_page',
        'users_can_go_back': False,
    })
    kiem_tra = env['survey.survey'].create({
        **chung,
        'title': f'Kinh tế vĩ mô, chương {ch["so"]}: kiểm tra',
        'description': f'<p>Đề gồm <b>{tong} câu</b>, làm trong <b>{phut} phút</b>. Đạt khi đúng từ {MUC_DAT:.0f}%.</p>'
                       '<p>Bạn có thể quay lại câu trước để sửa. Câu bỏ trống tính là sai.</p>',
        'scoring_type': 'scoring_with_answers',
        'scoring_success_min': MUC_DAT,
        'users_can_go_back': True,
        'is_time_limited': True,
        'time_limit': phut,
        'certification': True,
        'certification_mail_template_id': False,
    })
    for de in (luyen_tap, kiem_tra):
        vals = []
        for bai, so_cau in zip(bai_hoc, so_cau_moi_bai):
            assert len(bai['cau_hoi']) > so_cau, bai['ma']
            vals.append({'survey_id': de.id, 'title': bai['ten'], 'is_page': True, 'question_type': False,
                         'random_questions_count': so_cau, 'sequence': len(vals) + 1})
            for c in bai['cau_hoi']:
                vals.append({
                    'survey_id': de.id, 'title': c['hoi'], 'question_type': 'simple_choice',
                    'sequence': len(vals) + 1, 'reference': c['ma'], 'explanation': c['giai_thich'],
                    'suggested_answer_ids': [(0, 0, {
                        'value': chu, 'is_correct': j == c['dung'], 'answer_score': int(j == c['dung']),
                        'sequence': j + 1}) for j, chu in enumerate(c['dap_an'])],
                })
        env['survey.question'].create(vals)
    luyen_tap.review_survey_id = luyen_tap
    kiem_tra.review_survey_id = luyen_tap
    return luyen_tap, kiem_tra, tong


def them_chuong(env, khoa, ch):
    """Tạo các bài của chương và trả về theo đúng thứ tự; xep_thu_tu() đánh số sau."""
    Bai = env['slide.slide']
    chung = {'questions_layout': 'page_per_question', 'progression_mode': 'number',
             'access_mode': 'public', 'users_login_required': True}
    cac_bai = Bai
    so = ch['so']

    def tao(**vals):
        nonlocal cac_bai
        bai = Bai.create({'channel_id': khoa.id, 'is_published': True, **vals})
        cac_bai += bai
        return bai

    def tao_bai_viet(noi_dung):
        nhap_so = tao_nhap_so(env, ch, noi_dung, chung) if noi_dung['nhap_so'] else None
        bai = tao(name=noi_dung['ten'], slide_category='article')
        bai.html_content = html_bai(env, noi_dung, bai, nhap_so)
        env['slide.question'].create(cau_trac_nghiem({**noi_dung, 'id': bai.id}))

    tao(name=ten_phan(ch), is_category=True)
    for noi_dung in ch['bai']:
        if not la_on_tap(noi_dung):
            tao_bai_viet(noi_dung)
    if not so:
        return cac_bai

    luyen_tap, kiem_tra, tong = tao_de_thi(env, ch, chung)
    tao(name=f'Ôn tập chương {so}', is_category=True)
    for noi_dung in ch['bai']:
        if la_on_tap(noi_dung):
            tao_bai_viet(noi_dung)
    for ten, mo_ta, nhan, dia_chi in (
        (f'Luyện tập tổng hợp chương {so}',
         f'Mỗi lượt là {tong} câu rút ngẫu nhiên. Bạn biết ngay đáp án đúng sau từng câu và làm lại bao nhiêu lần cũng được.',
         'Bắt đầu luyện tập', f'/survey/start/{luyen_tap.access_token}'),
        (f'Ôn lại câu sai chương {so}',
         'Gồm mọi câu bạn làm sai ở phần Luyện tập tổng hợp và Kiểm tra. Trả lời đúng câu nào thì câu đó được bỏ khỏi '
         'danh sách, sai lại thì câu đó quay lại.',
         'Ôn câu sai của tôi', f'/survey/review/{luyen_tap.access_token}'),
    ):
        tao(name=ten, slide_category='article', html_content=(
            f'<section class="container py-4 text-center"><h2>{ten}</h2><p>{mo_ta}</p>'
            f'<p><a class="btn btn-primary btn-lg" target="_blank" href="{dia_chi}">{nhan}</a></p></section>'))
    tao(name=f'Kiểm tra chương {so}', slide_category='certification', survey_id=kiem_tra.id)
    return cac_bai


def cap_nhat_mo_dau(env, khoa, ch):
    """Phần "Bắt đầu tại đây" không có câu hỏi, nên chạy lại thì thay nội dung (bản đồ thêm chương mới)."""
    for noi_dung in ch['bai']:
        bai = env['slide.slide'].search([('channel_id', '=', khoa.id), ('name', '=', noi_dung['ten'])])
        bai.ensure_one()
        env['ir.attachment'].search([('res_model', '=', 'slide.slide'), ('res_id', '=', bai.id),
                                     ('res_field', '=', False), ('name', 'like', 'image%')]).unlink()
        bai.html_content = html_bai(env, noi_dung, bai)


def cac_phan(bai_theo_thu_tu):
    """Chia các bài (đã đúng thứ tự) thành phần: [(khóa sắp xếp, [bài])]."""
    phan = []
    for bai in bai_theo_thu_tu:
        if bai.is_category:
            m = re.match(r'(Ôn tập c|C)hương (\d+)', bai.name)
            phan.append(((int(m[2]), m[1] != 'C') if m else (0, False), []))
        phan[-1][1].append(bai)
    return phan


def xep_thu_tu(phan):
    """Xếp các phần theo số chương, giữ thứ tự bài trong từng phần."""
    phan = sorted(phan, key=lambda p: p[0])
    for i, bai in enumerate((b for _khoa, cac_bai in phan for b in cac_bai), start=1):
        bai.sequence = i


def chay(env):
    if env.cr.dbname != DB_CHO_PHEP:
        raise SystemExit(f'Dừng lại: script chỉ chạy trên {DB_CHO_PHEP}, không phải {env.cr.dbname}.')
    if 'review_survey_id' not in env['survey.survey']._fields:
        raise SystemExit('Dừng lại: chưa cài module survey_answer_review.')
    env = env(context=dict(env.context, lang='vi_VN', tracking_disable=True))
    hoc_vien = env['res.users'].search([('login', '=', HOC_VIEN_THU)])
    if not hoc_vien:
        raise SystemExit(f'Dừng lại: không có tài khoản học viên thử "{HOC_VIEN_THU}".')
    cac_chuong = [json.loads(p.read_text(encoding='utf-8')) for p in sorted(NGUON.glob('noi-dung-c*.json'))]
    assert cac_chuong and cac_chuong[0]['so'] == 0, 'thiếu noi-dung-c00.json'

    khoa = env['slide.channel'].with_context(active_test=False).search([('name', '=', TEN_KHOA)])
    if len(khoa) > 1:
        raise SystemExit(f'Dừng lại: có {len(khoa)} khóa trùng tên.')
    khoa = khoa or khoa.create({
        'name': TEN_KHOA, 'channel_type': 'training', 'enroll': 'invite', 'visibility': 'members',
        'is_published': True, 'description': MO_TA_KHOA})
    # Odoo tự đánh số lại các bài mỗi khi tạo bài mới, nên ghi nhớ thứ tự trước rồi xếp một lần ở cuối
    bai_da_co = env['slide.slide'].with_context(active_test=False).search(
        [('channel_id', '=', khoa.id)], order='sequence, id')
    phan = cac_phan(bai_da_co)
    da_co = set(bai_da_co.filtered('is_category').mapped('name'))
    da_them = []
    for ch in cac_chuong:
        if ten_phan(ch) not in da_co:
            phan += cac_phan(them_chuong(env, khoa, ch))
            da_them.append(ten_phan(ch))
        elif not ch['so']:
            cap_nhat_mo_dau(env, khoa, ch)
    xep_thu_tu(phan)
    # Quản trị viên mở được mọi khóa, nhưng phải là thành viên thì trắc nghiệm mới có nút kiểm tra câu trả lời
    khoa._action_add_members((hoc_vien | env.ref('base.user_admin')).partner_id - khoa.partner_ids)

    print(f'Khóa "{khoa.name}" (id {khoa.id}): ' + ('đã thêm ' + '; '.join(da_them) if da_them else 'không có chương mới.'))
    for bai in env['slide.slide'].search([('channel_id', '=', khoa.id)], order='sequence, id'):
        print(f'{bai.sequence:3} {"##" if bai.is_category else "  "} {bai.name} [{len(bai.question_ids)}]')
    env.cr.commit()


chay(env)  # noqa: F821  (env do odoo-bin shell cung cấp)
