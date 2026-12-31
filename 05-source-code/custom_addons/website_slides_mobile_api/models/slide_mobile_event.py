from odoo import _, api, fields, models


class SlideMobileEvent(models.Model):
    _name = 'slide.mobile.event'
    _description = 'Learning Event Sent by the Mobile App'
    _order = 'id desc'
    _rec_name = 'uuid'

    uuid = fields.Char('Identifier', required=True, readonly=True)
    user_id = fields.Many2one('res.users', 'Learner', required=True, readonly=True, ondelete='cascade')
    slide_id = fields.Many2one('slide.slide', 'Content', readonly=True, index='btree_not_null', ondelete='set null')
    event_type = fields.Selection([
        ('completed', 'Content Completed'),
        ('quiz', 'Quiz Submitted'),
    ], 'Type', required=True, readonly=True)
    status = fields.Selection([
        ('applied', 'Applied'),
        ('already', 'Already Completed'),
        ('rejected', 'Rejected'),
    ], 'Result', required=True, readonly=True)
    reason = fields.Char('Rejection Code', readonly=True)
    reason_message = fields.Char('Rejection Reason', compute='_compute_reason_message')

    _user_uuid_uniq = models.Constraint(
        'UNIQUE(user_id, uuid)',
        'An event of the mobile app can be processed only once.',
    )

    @api.depends('reason')
    @api.depends_context('lang')
    def _compute_reason_message(self):
        messages = {
            'lesson_unavailable': _("The learner can no longer open this content"),
            'quiz_changed': _("The quiz changed after the learner downloaded it"),
            'quiz_required': _("This content is completed by its quiz only"),
        }
        for event in self:
            event.reason_message = messages.get(event.reason, event.reason)
