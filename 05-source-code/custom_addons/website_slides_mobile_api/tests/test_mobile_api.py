from odoo.fields import Command
from odoo.tests import HttpCase, new_test_user, tagged
from odoo.tools import mute_logger

DEVICE = 'device-0001'


@tagged('post_install', '-at_install')
class TestMobileApi(HttpCase):

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.learner = new_test_user(cls.env, 'mobile_learner', groups='base.group_portal')
        cls.stranger = new_test_user(cls.env, 'mobile_stranger', groups='base.group_portal')
        cls.channel = cls.env['slide.channel'].create({
            'name': 'English',
            'channel_type': 'training',
            'enroll': 'invite',
            'visibility': 'members',
            'is_published': True,
        })
        cls.unit, cls.quiz_unit, cls.draft = cls.env['slide.slide'].create([{
            'name': 'Unit 1',
            'channel_id': cls.channel.id,
            'slide_category': 'article',
            'html_content': '<p>Hello</p>',
            'is_published': True,
        }, {
            'name': 'Unit 2',
            'channel_id': cls.channel.id,
            'slide_category': 'article',
            'html_content': '<p>Good morning</p>',
            'is_published': True,
            'question_ids': [Command.create({
                'question': 'Are you a student?',
                'answer_ids': [
                    Command.create({'text_value': 'Yes, I am.', 'is_correct': True}),
                    Command.create({'text_value': "Yes, I amn't."}),
                ],
            })],
        }, {
            'name': 'Draft',
            'channel_id': cls.channel.id,
            'slide_category': 'article',
            'html_content': '<p>Not ready</p>',
        }])
        cls.right, cls.wrong = cls.quiz_unit.question_ids.answer_ids
        cls.channel._action_add_members(cls.learner.partner_id)

    def _post(self, path, token=None, status=200, **params):
        headers = {'Authorization': f'Bearer {token}'} if token else {}
        # A request refused for its token is answered before its body is read; on Windows the
        # connection may then be reset under the client. Without a body there is nothing left unread.
        body = None if status == 401 else params
        response = self.url_open(f'/slides_mobile/v1{path}', json=body, headers=headers, method='POST')
        self.assertEqual(response.status_code, status, response.text)
        return response.json()

    def _login(self, user=None):
        user = user or self.learner
        return self._post('/login', login=user.login, password=user.login, device_id=DEVICE)['token']

    def _progress(self, slide):
        self.env.invalidate_all()
        return self.env['slide.slide.partner'].search([
            ('slide_id', '=', slide.id), ('partner_id', '=', self.learner.partner_id.id)])

    def _quiz_event(self, uuid, answer):
        return {'uuid': uuid, 'type': 'quiz', 'lesson_id': self.quiz_unit.id, 'answer_ids': answer.ids}

    @mute_logger('odoo.http', 'odoo.addons.base.models.res_users')
    def test_login_and_token(self):
        self._post('/login', login=self.learner.login, password='wrong', device_id=DEVICE, status=403)
        self._post('/courses', status=401)
        token = self._login()
        # the token does not open the generic RPC API
        response = self.url_open('/json/2/res.users/context_get', json={}, method='POST',
                                 headers={'Authorization': f'Bearer {token}'})
        self.assertEqual(response.status_code, 401)
        new_token = self._login()
        self._post('/courses', token=token, status=401)
        self._post('/logout', token=new_token, device_id=DEVICE)
        self._post('/courses', token=new_token, status=401)

    @mute_logger('odoo.http')
    def test_only_own_courses(self):
        token = self._login()
        self.assertEqual([c['id'] for c in self._post('/courses', token=token)['courses']], self.channel.ids)
        course = self._post(f'/courses/{self.channel.id}', token=token)
        self.assertEqual([lesson['id'] for lesson in course['lessons']], (self.unit + self.quiz_unit).ids)
        self._post(f'/lessons/{self.draft.id}', token=token, status=404)

        stranger = self._login(self.stranger)
        self.assertEqual(self._post('/courses', token=stranger)['courses'], [])
        self._post(f'/courses/{self.channel.id}', token=stranger, status=404)
        self._post(f'/lessons/{self.unit.id}', token=stranger, status=404)
        result = self._post('/sync', token=stranger, events=[
            {'uuid': 'event-stranger', 'type': 'completed', 'lesson_id': self.unit.id}])
        self.assertEqual(result['results'][0]['status'], 'rejected')

    def test_lesson_assets(self):
        own, other = self.env['ir.attachment'].create([
            {'name': 'own.txt', 'raw': b'own', 'res_model': 'slide.slide', 'res_id': self.unit.id},
            {'name': 'other.txt', 'raw': b'other', 'res_model': 'slide.slide', 'res_id': self.draft.id},
        ])
        self.unit.html_content = (
            f'<p><img src="/web/image/{own.id}"/><img src="/web/image/{other.id}"/>'
            '<img src="https://example.com/a.png"/></p>')
        token = self._login()
        assets = {a['src']: a['url'] for a in self._post(f'/lessons/{self.unit.id}', token=token)['assets']}
        self.assertEqual(set(assets), {f'/web/image/{own.id}', f'/web/image/{other.id}'})
        self.assertNotIn('access_token', assets[f'/web/image/{other.id}'])
        self.assertEqual(self.url_open(assets[f'/web/image/{own.id}']).content, b'own')

    def test_revision_follows_content(self):
        token = self._login()
        before = self._post(f'/lessons/{self.quiz_unit.id}', token=token)
        self.assertEqual([a['is_correct'] for a in before['questions'][0]['answers']], [True, False])
        self.wrong.text_value = 'No, I amn\'t.'
        self.assertNotEqual(self._post(f'/lessons/{self.quiz_unit.id}', token=token)['revision'], before['revision'])

    def test_sync_is_idempotent(self):
        token = self._login()
        events = [
            {'uuid': 'event-0001', 'type': 'completed', 'lesson_id': self.unit.id},
            self._quiz_event('event-0002', self.wrong),
        ]
        for _attempt in range(2):
            result = self._post('/sync', token=token, events=events)
            self.assertEqual([r['status'] for r in result['results']], ['applied', 'applied'])
            self.assertEqual(result['courses'][0]['completion'], 50)
        self.assertTrue(self._progress(self.unit).completed)
        self.assertFalse(self._progress(self.quiz_unit).completed)
        self.assertEqual(self._progress(self.quiz_unit).quiz_attempts_count, 1)

        result = self._post('/sync', token=token, events=[
            self._quiz_event('event-0003', self.right), self._quiz_event('event-0004', self.right)])
        self.assertEqual([r['status'] for r in result['results']], ['applied', 'already'])
        self.assertEqual(self._progress(self.quiz_unit).quiz_attempts_count, 2)
        self.assertEqual(result['courses'][0]['completion'], 100)

    def test_sync_cannot_cheat(self):
        token = self._login()
        result = self._post('/sync', token=token, events=[
            {'uuid': 'event-0001', 'type': 'completed', 'lesson_id': self.quiz_unit.id},
            self._quiz_event('event-0002', self.right + self.wrong),
            {'uuid': 'event-0003', 'type': 'quiz', 'lesson_id': self.quiz_unit.id, 'answer_ids': []},
        ])
        self.assertEqual([(r['status'], r['reason']) for r in result['results']], [
            ('rejected', 'quiz_required'), ('rejected', 'quiz_changed'), ('rejected', 'quiz_changed')])
        self.assertFalse(self._progress(self.quiz_unit).completed)

    @mute_logger('odoo.http')
    def test_password_change_signs_the_app_out(self):
        token, other = self._login(), self._login(self.stranger)
        rpc_key = self.env['res.users.apikeys'].with_user(self.learner).sudo()._generate('rpc', 'Other key', None)
        self.learner.password = 'a new password'
        self._post('/courses', token=token, status=401)
        self._post('/courses', token=other)
        self.assertEqual(
            self.env['res.users.apikeys']._check_credentials(scope='rpc', key=rpc_key), self.learner.id,
            'keys of other tools are not ours to remove')

    @mute_logger('odoo.http')
    def test_messages_in_vietnamese(self):
        self.env.ref('base.lang_vi_VN').active = True
        self.env['website'].search([]).write({
            'language_ids': [Command.link(self.env.ref('base.lang_vi_VN').id)],
            'default_lang_id': self.env.ref('base.lang_vi_VN').id,
        })
        video = self.env['slide.slide'].create({
            'name': 'Video', 'channel_id': self.channel.id, 'slide_category': 'video', 'is_published': True})
        answer = self._post(f'/lessons/{video.id}', token=self._login(), status=422)
        self.assertEqual(answer['message'], 'Bài này chỉ học được trên website.')

    def test_event_log(self):
        token = self._login()
        self._post('/sync', token=token, events=[
            {'uuid': 'event-0001', 'type': 'completed', 'lesson_id': self.quiz_unit.id}])
        manager = new_test_user(self.env, 'mobile_manager', groups='website_slides.group_website_slides_manager')
        officer = new_test_user(self.env, 'mobile_officer', groups='website_slides.group_website_slides_officer')
        menu = self.env.ref('website_slides_mobile_api.slide_mobile_event_menu')
        self.assertIn(menu.id, self.env['ir.ui.menu'].with_user(manager)._visible_menu_ids())
        self.assertNotIn(menu.id, self.env['ir.ui.menu'].with_user(officer)._visible_menu_ids())
        event = self.env['slide.mobile.event'].with_user(manager).with_context(lang='en_US').search(
            [('user_id', '=', self.learner.id)])
        self.assertEqual((event.slide_id, event.status), (self.quiz_unit, 'rejected'))
        self.assertEqual(event.reason_message, 'This content is completed by its quiz only')
