from odoo import models

MOBILE_TOKEN_SCOPE = 'slides_mobile'


class ResUsers(models.Model):
    _inherit = 'res.users'

    def _set_password(self):
        # Odoo keeps the API keys of a user whose password changes. A learner who
        # lost a phone changes the password to lock it out: sign the app out too.
        super()._set_password()
        # sudo: users cannot search the keys of others, nor portal users their own
        self.env['res.users.apikeys'].sudo().search([
            ('user_id', 'in', self.ids),
            ('scope', '=', MOBILE_TOKEN_SCOPE),
        ])._remove()
