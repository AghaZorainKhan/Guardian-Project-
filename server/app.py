"""Small private classroom relay. Put behind TLS for real devices."""
import json
import os
import secrets
import sqlite3
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from contextlib import closing

DB = os.getenv('GUARDIAN_DB', 'guardian.sqlite')
def CLOCK():
    return int(time.time())


def init():
    with closing(sqlite3.connect(DB)) as db:
        db.executescript("""
        CREATE TABLE IF NOT EXISTS trips(
            token TEXT PRIMARY KEY, writer TEXT, destination TEXT, due INTEGER,
            expires INTEGER, lat REAL, lon REAL, seen INTEGER, status TEXT);
        CREATE TABLE IF NOT EXISTS reports(
            area TEXT, category TEXT, created INTEGER);
        """)


def field(data, key, limit=64):
    value = data[key]
    if not isinstance(value, str) or not 1 <= len(value.strip()) <= limit:
        raise ValueError
    return value.strip()


def api(db, route, data):
    now = CLOCK()
    if route == '/start':
        minutes = data['minutes']
        if type(minutes) is not int or not 1 <= minutes <= 360:
            raise ValueError
        token, writer = (secrets.token_urlsafe(24) for _ in range(2))
        due = now + 60 * minutes
        db.execute("INSERT INTO trips VALUES(?,?,?,?,?,NULL,NULL,NULL,'active')",
                   (token, writer, field(data, 'destination'), due, due+1800))
        return dict(token=token, writer=writer, due=due)
    if route == '/report':
        category = field(data, 'category')
        if category not in ('Poor lighting', 'Road hazard', 'Harassment', 'Flooding'):
            raise ValueError
        db.execute('INSERT INTO reports VALUES(?,?,?)',
                   (field(data, 'area'), category, now))
        return {}
    if route == '/feed':
        return dict(items=[dict(r) for r in db.execute(
            'SELECT * FROM reports ORDER BY created DESC,rowid DESC LIMIT 50')])
    token = field(data, 'token')
    trip = db.execute('SELECT * FROM trips WHERE token=?', (token,)).fetchone()
    if not trip:
        raise LookupError
    if route == '/watch':
        return {k: trip[k] for k in ('destination','due','lat','lon','seen','status')}
    if trip['status'] != 'active' or not secrets.compare_digest(
            trip['writer'].encode(), field(data, 'writer').encode()):
        raise LookupError
    if route == '/update':
        lat, lon = data['lat'], data['lon']
        if type(lat) not in (int, float) or type(lon) not in (int, float):
            raise ValueError
        if not (-90 <= lat <= 90 and -180 <= lon <= 180):
            raise ValueError
        db.execute('UPDATE trips SET lat=?,lon=?,seen=? WHERE token=?',
                   (lat,lon,now,token))
    elif route == '/finish':
        status = data['status']
        if status not in ('arrived', 'stopped'):
            raise ValueError
        db.execute("""UPDATE trips SET status=?,lat=NULL,lon=NULL,seen=NULL,
                   expires=? WHERE token=?""", (status, now+900, token))
    else:
        raise LookupError
    return {}


def dispatch(route, data):
    with closing(sqlite3.connect(DB)) as db, db:
        db.row_factory = sqlite3.Row
        db.execute('DELETE FROM trips WHERE expires<=?', (CLOCK(),))
        db.execute('DELETE FROM reports WHERE created<=?', (CLOCK()-86400,))
        db.commit()
        db.execute('BEGIN IMMEDIATE')
        return api(db, route, data)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body, kind='application/json'):
        self.send_response(code)
        self.send_header('Content-Type', kind+'; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Referrer-Policy', 'no-referrer')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == '/':
            self.reply(200, Path(__file__).with_name('watch.html').read_bytes(), 'text/html')
        else:
            self.reply(404, b'{}')

    def do_POST(self):
        try:
            size = int(self.headers.get('Content-Length', 0))
            if not 0 < size <= 2048 or self.headers.get_content_type() != 'application/json':
                raise ValueError
            data = json.loads(self.rfile.read(size))
            if not isinstance(data, dict):
                raise ValueError
            self.reply(200, json.dumps(dispatch(self.path, data)).encode())
        except LookupError as error:
            self.reply(400 if isinstance(error, KeyError) else 404, b'{}')
        except (ValueError, TypeError, OverflowError, RecursionError):
            self.reply(400, b'{}')


if __name__ == '__main__':
    init()
    ThreadingHTTPServer((os.getenv('HOST','127.0.0.1'),int(os.getenv('PORT','8080'))), Handler).serve_forever()
