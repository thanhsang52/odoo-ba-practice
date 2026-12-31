{
    'name': 'eLearning Mobile API',
    'version': '1.1.0',
    'author': 'Streamline Store',
    'category': 'Website/eLearning',
    'summary': 'JSON API for a mobile app: download lessons, learn offline, sync progress',
    'description': """
Endpoints used by the Android learner app: sign in, list the courses a learner is
enrolled in, download lessons with their quiz, and send back what was done offline.
Timed certifications stay online.
""",
    'depends': ['website_slides'],
    'data': [
        'security/ir.access.csv',
        'views/slide_mobile_event_views.xml',
    ],
    'license': 'LGPL-3',
}
