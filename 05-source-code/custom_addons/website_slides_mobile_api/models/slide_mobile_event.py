from odoo import fields, models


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
    reason = fields.Char('Rejection Reason', readonly=True)

    _user_uuid_uniq = models.Constraint(
        'UNIQUE(user_id, uuid)',
        'An event of the mobile app can be processed only once.',
    )
