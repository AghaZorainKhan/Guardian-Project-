import json
import tempfile
import threading
import unittest
from urllib.request import Request, urlopen
from urllib.error import HTTPError

import app


class RelayTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        app.DB = tmp.name + '/test.sqlite'
        self.time = 1000
        app.CLOCK = lambda: self.time
        app.init()
        server = app.ThreadingHTTPServer(('127.0.0.1', 0), app.Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.url = 'http://127.0.0.1:%d/' % server.server_port

    def send(self, route, **data):
        req = Request(self.url+route, json.dumps(data).encode(),
                      {'Content-Type':'application/json'})
        with urlopen(req, timeout=3) as response:
            return json.load(response)

    def test_journey(self):
        with urlopen(self.url) as response:
            self.assertIn(b'/watch', response.read())
        keys = self.send('start', destination='Campus', minutes=5)
        view = {'token':keys['token']}
        with self.assertRaises(HTTPError):
            self.send('update', **view, writer='wrong', lat=1, lon=2)
        self.send('update', **keys, lat=25.4, lon=68.2)
        state = self.send('watch', **view)
        self.assertNotIn('writer', state)
        self.assertEqual(state['lat'],25.4)
        self.send('finish', **keys, status='arrived')
        state = self.send('watch', **view)
        self.assertIsNone(state['lat'])
        self.assertEqual(state['status'],'arrived')
        with self.assertRaises(HTTPError):
            self.send('update', **keys, lat=1, lon=2)
        self.time += 901
        with self.assertRaises(HTTPError):
            self.send('watch', **view)

    def test_expiry_and_input(self):
        keys = self.send('start', destination='Library', minutes=1)
        with self.assertRaises(HTTPError):
            self.send('update', **keys, lat=91, lon=1)
        self.time += 1861
        with self.assertRaises(HTTPError):
            self.send('watch', **keys)

    def test_reports(self):
        self.send('report', category='Poor lighting', area='Gate')
        self.assertEqual(self.send('feed')['items'][0]['area'],'Gate')
        self.time += 86401
        self.assertEqual(self.send('feed')['items'],[])
