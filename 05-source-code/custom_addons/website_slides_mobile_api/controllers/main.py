import hashlib
import json
import logging
import re
from datetime import timedelta

from lxml import html
from werkzeug.exceptions import BadRequest, NotFound

from odoo import _, fields, http
from odoo.exceptions import AccessDenied, UserError
from odoo.fields import Domain
from odoo.http import request

from odoo.addons.website_slides.controllers.main import WebsiteSlides
from odoo.addons.website_slides_mobile_api.models.res_users import MOBILE_TOKEN_SCOPE

_logger = logging.getLogger(__name__)

API_VERSION = 1
TOKEN_DAYS = 90
MAX_EVENTS = 200
# documents (PDF) are left out: the app has no viewer for them yet
OFFLINE_CATEGORIES = ('article', 'infographic', 'quiz')
ATTACHMENT_URL = re.compile(r'^/web/(?:content|image)/(\d+)(?:[-/?]|$)')
DEVICE_ID = re.compile(r'^[\w-]{8,64}$')
EVENT_UUID = re.compile(r'^[\w-]{8,64}$')


def mobile_route(path, **kwargs):
    # The token scope is specific: it opens these routes only, not the whole RPC API.
    return http.route(
        f'/slides_mobile/v{API_VERSION}{path}', **{
            'type': 'json2', 'auth': 'bearer', 'bearer_scope': MOBILE_TOKEN_SCOPE, 'methods': ['POST'],
            'website': True, 'multilang': False, 'sitemap': False, 'save_session': False,
            **kwargs,
        })


class WebsiteSlidesMobile(WebsiteSlides):

    # AUTHENTICATION
    # --------------------------------------------------

    def _mobile_token_name(self, device_id):
        if not isinstance(device_id, str) or not DEVICE_ID.match(device_id):
            raise BadRequest("invalid device_id")
        return f'Mobile app {device_id}'

    def _mobile_remove_tokens(self, user, device_id):
        # sudo: learners cannot read the API keys model; limited to their own device
        request.env['res.users.apikeys'].sudo().search([
            ('user_id', '=', user.id),
            ('scope', '=', MOBILE_TOKEN_SCOPE),
            ('name', '=', self._mobile_token_name(device_id)),
        ])._remove()

    @http.route(f'/slides_mobile/v{API_VERSION}/login', type='json2', auth='public', methods=['POST'],
                website=True, multilang=False, sitemap=False, save_session=False)
    def mobile_login(self, login, password, device_id):
        token_name = self._mobile_token_name(device_id)
        if not all(isinstance(value, str) and value for value in (login, password)):
            raise AccessDenied()
        environ = request.httprequest.environ
        auth_info = request.env(user=None, su=False)['res.users'].authenticate(
            {'type': 'password', 'login': login, 'password': password},
            {'interactive': True, 'HTTP_HOST': environ['HTTP_HOST'], 'REMOTE_ADDR': environ['REMOTE_ADDR']},
        )
        user = request.env(user=auth_info['uid'])['res.users'].browse(auth_info['uid'])
        if auth_info.get('mfa') != 'skip' and user._mfa_url():
            raise UserError(_("Accounts with two-factor authentication cannot sign in to the app yet."))
        self._mobile_remove_tokens(user, device_id)
        expiration_date = fields.Datetime.now() + timedelta(days=TOKEN_DAYS)
        # sudo: portal users may only create keys that last one day
        token = request.env['res.users.apikeys'].with_user(user).sudo()._generate(
            MOBILE_TOKEN_SCOPE, token_name, expiration_date)
        return {
            'token': token,
            'expires_at': fields.Datetime.to_string(expiration_date),
            'user': {'id': user.id, 'name': user.name},
        }

    @mobile_route('/logout')
    def mobile_logout(self, device_id):
        self._mobile_remove_tokens(request.env.user, device_id)
        return {'ok': True}

    # COURSES AND LESSONS
    # --------------------------------------------------

    def _mobile_member_channels(self):
        return request.env['slide.channel'].search(
            request.env.website.website_domain() & Domain('is_member', '=', True)
            & Domain('website_published', '=', True))

    def _mobile_get_channel(self, channel_id):
        channel = self._mobile_member_channels().filtered(lambda channel: channel.id == channel_id)
        if not channel:
            raise NotFound("course not found")
        return channel

    def _mobile_get_slides(self, channel):
        # Same helper as the course page, so that modules narrowing it (tracks) apply here too
        return request.env['slide.slide'].search(
            self._get_channel_slides_base_domain(channel), order='sequence, id')

    def _mobile_get_slide(self, slide_id):
        slide = request.env['slide.slide'].search([
            ('id', '=', slide_id), ('is_category', '=', False), ('website_published', '=', True),
            ('channel_id', 'in', self._mobile_member_channels().ids),
        ]) if isinstance(slide_id, int) else None
        if not slide:
            raise NotFound("lesson not found")
        return slide

    def _mobile_channel_values(self, channel):
        return {
            'id': channel.id,
            'name': channel.name,
            'completion': channel.completion,
            'completed': channel.completed,
            'image_url': f'/web/image/slide.channel/{channel.id}/image_512',
            'website_url': channel.website_url,
        }

    def _mobile_is_offline(self, slide):
        return (
            slide.slide_category in OFFLINE_CATEGORIES
            and (slide.slide_category in ('article', 'quiz') or bool(slide.binary_content))
        )

    def _mobile_questions(self, slide):
        # sudo: learners cannot read answers. The correct ones are sent on purpose, so
        # that the app can mark this practice quiz offline (POL-17 of the BRD).
        return [{
            'id': question.id,
            'question': question.question,
            'answers': [{
                'id': answer.id,
                'text': answer.text_value,
                'is_correct': answer.is_correct,
                'comment': answer.comment or '',
            } for answer in question.answer_ids],
        } for question in slide.sudo().question_ids]

    def _mobile_revision(self, slide):
        """Changes whenever what the app downloads for `slide` changes."""
        content = json.dumps([
            slide.name, slide.html_content or '', self._mobile_questions(slide),
            slide.binary_content.checksum if slide.binary_content else '',
        ])
        return hashlib.sha256(content.encode()).hexdigest()[:16]

    @mobile_route('/courses')
    def mobile_courses(self):
        return {'courses': [self._mobile_channel_values(channel) for channel in self._mobile_member_channels()]}

    @mobile_route('/courses/<int:channel_id>')
    def mobile_course(self, channel_id):
        channel = self._mobile_get_channel(channel_id)
        return {
            **self._mobile_channel_values(channel),
            'lessons': [{
                'id': slide.id,
                'name': slide.name,
                'section': slide.category_id.name or '',
                'category': slide.slide_category,
                'offline': self._mobile_is_offline(slide),
                'completed': slide.user_has_completed,
                'question_count': slide.questions_count,
                'revision': self._mobile_revision(slide),
                'website_url': slide.website_url,
            } for slide in self._mobile_get_slides(channel)],
        }

    def _mobile_html_and_assets(self, slide):
        """HTML of the lesson, and the files of this website it needs.

        `src` is the value found in the HTML, `url` the address to download it from.
        """
        content = str(request.env['ir.qweb.field.html'].record_to_html(
            slide, 'html_content', {'template_options': {}}) or '')
        if not content.strip():
            return '', []
        assets = {}
        for node in html.fragment_fromstring(content, create_parent='div').iter('img', 'audio', 'source', 'video'):
            src = node.get('src') or ''
            if not src.startswith('/') or src.startswith('//'):
                continue
            assets[src] = src
            if 'access_token=' not in src and (match := ATTACHMENT_URL.match(src)):
                # sudo: the learner may read the lesson, hence the files attached to it, and no other
                attachment_sudo = request.env['ir.attachment'].sudo().search([
                    ('id', '=', int(match[1])), ('res_model', '=', 'slide.slide'), ('res_id', '=', slide.id)])
                if attachment_sudo:
                    assets[src] = (f'/web/content/{attachment_sudo.id}'
                                   f'?access_token={attachment_sudo._get_raw_access_token()}')
        return content, [{'src': src, 'url': url} for src, url in assets.items()]

    @mobile_route('/lessons/<int:slide_id>')
    def mobile_lesson(self, slide_id):
        slide = self._mobile_get_slide(slide_id)
        if not self._mobile_is_offline(slide):
            raise UserError(_("This content is available online only."))
        content, assets = self._mobile_html_and_assets(slide)
        has_file = slide.slide_category == 'infographic'
        return {
            'id': slide.id,
            'channel_id': slide.channel_id.id,
            'name': slide.name,
            'category': slide.slide_category,
            'revision': self._mobile_revision(slide),
            'html': content,
            'assets': assets,
            'file_url': f'/slides_mobile/v{API_VERSION}/lessons/{slide.id}/file' if has_file else False,
            'questions': self._mobile_questions(slide),
        }

    @mobile_route('/lessons/<int:slide_id>/file', type='http', methods=['GET'], readonly=True)
    def mobile_lesson_file(self, slide_id):
        slide = self._mobile_get_slide(slide_id)
        if slide.slide_category != 'infographic' or not slide.binary_content:
            raise NotFound()
        return request.env['ir.binary']._get_stream_from(slide, 'binary_content').get_response(as_attachment=True)

    # SYNC
    # --------------------------------------------------

    def _mobile_apply_event(self, event):
        """Apply one event with the rules of the website.

        :return: (slide, status, rejection reason)
        """
        no_slide = request.env['slide.slide']
        try:
            slide = self._mobile_get_slide(event.get('lesson_id'))
        except NotFound:
            return no_slide, 'rejected', 'lesson_unavailable'
        if slide.user_has_completed:
            return slide, 'already', False
        if event['type'] == 'completed':
            if not slide.can_self_mark_completed:
                return slide, 'rejected', 'quiz_required'
            slide.action_mark_completed()
            return slide, 'applied', False
        answer_ids = event.get('answer_ids')
        if (not slide.question_ids or not isinstance(answer_ids, list)
                or not all(isinstance(answer_id, int) for answer_id in answer_ids)):
            return slide, 'rejected', 'quiz_changed'
        # sudo: learners cannot read answers
        answers_sudo = request.env['slide.answer'].sudo().search([('id', 'in', answer_ids)])
        if len(answers_sudo) != len(slide.question_ids) or answers_sudo.question_id != slide.sudo().question_ids:
            return slide, 'rejected', 'quiz_changed'
        # the website marks the answers itself, whatever the app told the learner
        result = self.slide_quiz_submit(slide.id, answer_ids)
        if result.get('error'):
            return slide, 'rejected', result['error']
        return slide, 'applied', False

    @mobile_route('/sync')
    def mobile_sync(self, events):
        if not isinstance(events, list) or len(events) > MAX_EVENTS:
            raise BadRequest("events must be a list of at most %s items" % MAX_EVENTS)
        for event in events:
            if (not isinstance(event, dict) or event.get('type') not in ('completed', 'quiz')
                    or not isinstance(event.get('uuid'), str) or not EVENT_UUID.match(event['uuid'])):
                raise BadRequest("invalid event")

        # sudo: the log is not readable by learners; limited to their own events
        EventSudo = request.env['slide.mobile.event'].sudo()
        user = request.env.user
        known = {event.uuid: event for event in EventSudo.search([
            ('user_id', '=', user.id), ('uuid', 'in', [event['uuid'] for event in events])])}
        results = []
        for event in events:
            record = known.get(event['uuid'])
            if not record:
                slide, status, reason = self._mobile_apply_event(event)
                record = known[event['uuid']] = EventSudo.create({
                    'uuid': event['uuid'],
                    'user_id': user.id,
                    'slide_id': slide.id,
                    'event_type': event['type'],
                    'status': status,
                    'reason': reason,
                })
            results.append({
                'uuid': record.uuid,
                'status': record.status,
                'reason': record.reason or False,
            })
        request.env.flush_all()
        request.env.invalidate_all()
        return {
            'results': results,
            'courses': [self._mobile_channel_values(channel) for channel in self._mobile_member_channels()],
        }
