#!/usr/bin/env python3
"""
Sunrise Press home server.

A small server for the Sunrise Press iPhone app. It runs on your own computer
and handles the parts that need to be shared between readers:

  * sign-in with email and password, with a name and a profile picture
  * "From the people" stories that publishers write, in chapters, with a photo
  * a review step before a story is published (you check it by hand for now;
    a Claude fact check switches on later if you add an API key)
  * public like counts for daily news stories and people stories
  * a report button: a story is hidden after several reports

It only uses what comes with Python 3 (no installs), and keeps everything in
the "data" folder next to this file. It listens only on this computer
(127.0.0.1); a web server in front of it (Caddy) adds https and lets the app reach it.

Start it with:   python3 server.py
"""

import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
PHOTOS = os.path.join(DATA, "photos")
CONFIG_PATH = os.path.join(HERE, "config.json")

DEFAULT_CONFIG = {
    # The port the server listens on (only on this computer).
    "port": 8787,
    # False: only you (the editor) can write stories.
    # True: any signed-in reader can switch to publisher mode and write.
    "anyone_can_publish": False,
    # How many stories one publisher may send in for review in 24 hours.
    "stories_per_day": 3,
    # A published story is hidden after this many different readers report it.
    "reports_to_hide": 3,
    # Claude fact checks. They only run if ANTHROPIC_API_KEY is set when you
    # start the server. Without it, stories wait for you to review them.
    "claude_model": "claude-opus-5-5",
}

MAX_BODY = 6 * 1024 * 1024          # biggest request we accept (photos)
MAX_PHOTO = 5 * 1024 * 1024
MAX_TITLE = 200
MAX_CHAPTERS = 30
MAX_CHAPTER_TEXT = 40000
MAX_NAME = 60
TOKEN_DAYS = 90
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
ITEM_RE = re.compile(r"^(news|people):[A-Za-z0-9._:/-]{1,200}$")


def load_config():
    config = dict(DEFAULT_CONFIG)
    if os.path.exists(CONFIG_PATH):
        with open(CONFIG_PATH) as f:
            config.update(json.load(f))
    else:
        with open(CONFIG_PATH, "w") as f:
            json.dump(DEFAULT_CONFIG, f, indent=2)
    return config


CONFIG = load_config()
API_KEY = os.environ.get("ANTHROPIC_API_KEY", "").strip()


# ---------------------------------------------------------------- database

SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY,
    email TEXT UNIQUE NOT NULL,
    name TEXT NOT NULL,
    pw_salt TEXT NOT NULL,
    pw_hash TEXT NOT NULL,
    is_editor INTEGER NOT NULL DEFAULT 0,
    is_publisher INTEGER NOT NULL DEFAULT 0,
    has_photo INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS stories (
    id INTEGER PRIMARY KEY,
    author_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title TEXT NOT NULL DEFAULT '',
    chapters TEXT NOT NULL DEFAULT '[]',
    has_photo INTEGER NOT NULL DEFAULT 0,
    -- draft, waiting, published, rejected, hidden
    status TEXT NOT NULL DEFAULT 'draft',
    review_note TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    submitted_at INTEGER,
    published_at INTEGER
);
CREATE TABLE IF NOT EXISTS likes (
    item TEXT NOT NULL,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (item, user_id)
);
CREATE TABLE IF NOT EXISTS reports (
    story_id INTEGER NOT NULL REFERENCES stories(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reason TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL,
    PRIMARY KEY (story_id, user_id)
);
CREATE INDEX IF NOT EXISTS stories_status ON stories(status, published_at);
"""


class DB:
    """One shared SQLite connection, used by one request at a time."""

    def __init__(self, path):
        self.conn = sqlite3.connect(path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA foreign_keys = ON")
        self.conn.execute("PRAGMA journal_mode = WAL")
        self.conn.executescript(SCHEMA)
        self.lock = threading.RLock()

    def one(self, sql, args=()):
        with self.lock:
            return self.conn.execute(sql, args).fetchone()

    def all(self, sql, args=()):
        with self.lock:
            return self.conn.execute(sql, args).fetchall()

    def run(self, sql, args=()):
        with self.lock:
            cur = self.conn.execute(sql, args)
            self.conn.commit()
            return cur


# ---------------------------------------------------------------- helpers

def now():
    return int(time.time())


def hash_password(password, salt=None):
    salt = salt or secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), 200_000)
    return salt, digest.hex()


def token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


def photo_kind(data):
    if data[:3] == b"\xff\xd8\xff":
        return "jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "png"
    return None


def clean_text(value, limit):
    if not isinstance(value, str):
        return ""
    return value.replace("\x00", "").strip()[:limit]


def user_json(row, private=False):
    out = {
        "id": row["id"],
        "name": row["name"],
        "has_photo": bool(row["has_photo"]),
        "is_editor": bool(row["is_editor"]),
        "is_publisher": bool(row["is_publisher"] or row["is_editor"]),
    }
    if private:
        out["email"] = row["email"]
    return out


def story_json(row, full=True):
    out = {
        "id": row["id"],
        "item": "people:%d" % row["id"],
        "title": row["title"],
        "author_id": row["author_id"],
        "author_name": row["author_name"],
        "author_has_photo": bool(row["author_has_photo"]),
        "has_photo": bool(row["has_photo"]),
        "status": row["status"],
        "review_note": row["review_note"],
        "updated_at": row["updated_at"],
        "published_at": row["published_at"],
    }
    chapters = json.loads(row["chapters"] or "[]")
    out["chapter_count"] = len(chapters)
    words = sum(len(c.get("text", "").split()) for c in chapters)
    out["reading_minutes"] = max(1, round(words / 220))
    if full:
        out["chapters"] = chapters
    else:
        first = next((c.get("text", "") for c in chapters if c.get("text")), "")
        out["preview"] = first[:240]
    return out


STORY_SELECT = """
SELECT s.*, u.name AS author_name, u.has_photo AS author_has_photo
FROM stories s JOIN users u ON u.id = s.author_id
"""


# ---------------------------------------------------------------- fact check

def claude_check(title, chapters):
    """Ask Claude to fact check a story.

    Returns ("pass" | "fail", note), or ("manual", note) when there is no API
    key or the check could not run, so the story waits for the editor.
    """
    if not API_KEY:
        return "manual", "Waiting for the editor to review."
    text = "# " + title + "\n\n" + "\n\n".join(
        "## " + c.get("title", "") + "\n" + c.get("text", "") for c in chapters
    )
    prompt = (
        "You are the fact checker for a small news app where readers write "
        "their own news stories. Check the story below. Fail it if it states "
        "things that are clearly false, is hateful or harassing, targets a "
        "private person, or is spam. Opinions are fine if they are clearly "
        "opinions. Answer with only a JSON object: "
        '{"pass": true or false, "reason": "one short sentence for the writer"}'
        "\n\n<story>\n" + text[:60000] + "\n</story>"
    )
    body = json.dumps({
        "model": CONFIG["claude_model"],
        "max_tokens": 300,
        "messages": [{"role": "user", "content": prompt}],
    }).encode()
    request = urllib.request.Request(
        "https://api.anthropic.com/v1/messages",
        data=body,
        headers={
            "x-api-key": API_KEY,
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=90) as response:
            reply = json.load(response)
        answer = "".join(b.get("text", "") for b in reply.get("content", []))
        match = re.search(r"\{.*\}", answer, re.S)
        verdict = json.loads(match.group(0)) if match else {}
        reason = clean_text(verdict.get("reason", ""), 300)
        if verdict.get("pass") is True:
            return "pass", reason
        if verdict.get("pass") is False:
            return "fail", reason or "The fact check did not pass."
    except (urllib.error.URLError, ValueError, KeyError, TimeoutError) as error:
        log("Claude fact check failed: %s" % error)
    return "manual", "The automatic check could not run, so the editor will review it."


def log(message):
    print(time.strftime("%Y-%m-%d %H:%M:%S"), message, flush=True)


# ---------------------------------------------------------------- rate limit

class RateLimit:
    """Stops someone guessing passwords: a few tries per minute per address."""

    def __init__(self, per_minute):
        self.per_minute = per_minute
        self.hits = {}
        self.lock = threading.Lock()

    def allow(self, key):
        with self.lock:
            cutoff = time.time() - 60
            hits = [t for t in self.hits.get(key, []) if t > cutoff]
            if len(hits) >= self.per_minute:
                self.hits[key] = hits
                return False
            hits.append(time.time())
            self.hits[key] = hits
            return True


LOGIN_LIMIT = RateLimit(8)


# ---------------------------------------------------------------- handler

class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


class Handler(BaseHTTPRequestHandler):
    server_version = "SunrisePress/1.0"
    protocol_version = "HTTP/1.1"

    # Routes: (method, regex) -> method name
    ROUTES = [
        ("GET", r"/api/health", "health"),
        ("POST", r"/api/signup", "signup"),
        ("POST", r"/api/login", "login"),
        ("POST", r"/api/logout", "logout"),
        ("GET", r"/api/me", "me"),
        ("PATCH", r"/api/me", "update_me"),
        ("PUT", r"/api/me/photo", "put_my_photo"),
        ("DELETE", r"/api/me", "delete_me"),
        ("GET", r"/api/users/(\d+)/photo", "get_user_photo"),
        ("GET", r"/api/people", "people_feed"),
        ("GET", r"/api/my/stories", "my_stories"),
        ("POST", r"/api/stories", "create_story"),
        ("GET", r"/api/stories/(\d+)", "get_story"),
        ("PUT", r"/api/stories/(\d+)", "update_story"),
        ("DELETE", r"/api/stories/(\d+)", "delete_story"),
        ("PUT", r"/api/stories/(\d+)/photo", "put_story_photo"),
        ("GET", r"/api/stories/(\d+)/photo", "get_story_photo"),
        ("POST", r"/api/stories/(\d+)/submit", "submit_story"),
        ("POST", r"/api/stories/(\d+)/report", "report_story"),
        ("GET", r"/api/review", "review_queue"),
        ("POST", r"/api/review/(\d+)", "review_decide"),
        ("GET", r"/api/likes", "get_likes"),
        ("POST", r"/api/likes", "like"),
        ("DELETE", r"/api/likes", "unlike"),
    ]

    # ---- plumbing

    def log_message(self, fmt, *args):
        log("%s %s" % (self.command, self.path.split("?")[0]))

    def do_GET(self):
        self.dispatch()

    def do_POST(self):
        self.dispatch()

    def do_PUT(self):
        self.dispatch()

    def do_PATCH(self):
        self.dispatch()

    def do_DELETE(self):
        self.dispatch()

    def dispatch(self):
        parsed = urlparse(self.path)
        self.query = parse_qs(parsed.query)
        self._body = None
        try:
            for method, pattern, name in self.ROUTES:
                match = re.fullmatch(pattern, parsed.path)
                if match and method == self.command:
                    result = getattr(self, name)(*match.groups())
                    if result is not None:
                        self.send_json(200, result)
                    return
            raise ApiError(404, "Not found.")
        except ApiError as error:
            self.send_json(error.status, {"error": error.message})
        except Exception as error:  # keep the server running whatever happens
            log("Error: %r" % error)
            self.send_json(500, {"error": "Something went wrong on the server."})

    def raw_body(self, limit=MAX_BODY):
        if self._body is None:
            length = int(self.headers.get("Content-Length") or 0)
            if length > limit:
                raise ApiError(413, "That is too big.")
            self._body = self.rfile.read(length) if length else b""
        return self._body

    def json_body(self):
        raw = self.raw_body(limit=512 * 1024)
        if not raw:
            return {}
        try:
            data = json.loads(raw)
        except ValueError:
            raise ApiError(400, "The request was not valid JSON.")
        if not isinstance(data, dict):
            raise ApiError(400, "The request was not valid JSON.")
        return data

    def send_json(self, status, data):
        payload = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)

    def send_file(self, path):
        if not os.path.exists(path):
            raise ApiError(404, "No picture.")
        with open(path, "rb") as f:
            data = f.read()
        self.send_response(200)
        self.send_header("Content-Type", "image/png" if data[:4] == b"\x89PNG" else "image/jpeg")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "public, max-age=300")
        self.end_headers()
        self.wfile.write(data)

    def client_address_key(self):
        # Behind the web server (Caddy) every request comes from this computer,
        # so use the visitor's address that Caddy passes along in X-Real-IP.
        # Only trust it when the request really came from this computer.
        if self.client_address[0] == "127.0.0.1" and self.headers.get("X-Real-IP"):
            return self.headers.get("X-Real-IP")
        return self.client_address[0]

    def current_user(self, required=True):
        header = self.headers.get("Authorization", "")
        token = header[7:].strip() if header.startswith("Bearer ") else ""
        if token:
            row = DBASE.one(
                "SELECT u.* FROM sessions s JOIN users u ON u.id = s.user_id "
                "WHERE s.token_hash = ? AND s.expires_at > ?",
                (token_hash(token), now()),
            )
            if row:
                return row
        if required:
            raise ApiError(401, "Please sign in.")
        return None

    def require_editor(self):
        user = self.current_user()
        if not user["is_editor"]:
            raise ApiError(403, "Only the editor can do that.")
        return user

    def load_story(self, story_id):
        row = DBASE.one(STORY_SELECT + " WHERE s.id = ?", (int(story_id),))
        if not row:
            raise ApiError(404, "That story doesn't exist.")
        return row

    def own_story(self, story_id):
        user = self.current_user()
        row = self.load_story(story_id)
        if row["author_id"] != user["id"]:
            raise ApiError(403, "That isn't your story.")
        return user, row

    def new_session(self, user_id):
        token = secrets.token_urlsafe(32)
        DBASE.run(
            "INSERT INTO sessions (token_hash, user_id, expires_at) VALUES (?, ?, ?)",
            (token_hash(token), user_id, now() + TOKEN_DAYS * 86400),
        )
        DBASE.run("DELETE FROM sessions WHERE expires_at < ?", (now(),))
        return token

    def save_photo(self, filename):
        data = self.raw_body()
        if len(data) > MAX_PHOTO:
            raise ApiError(413, "That picture is too big (5 MB at most).")
        if not photo_kind(data):
            raise ApiError(400, "Please send a JPEG or PNG picture.")
        path = os.path.join(PHOTOS, filename)
        with open(path + ".tmp", "wb") as f:
            f.write(data)
        os.replace(path + ".tmp", path)

    # ---- general

    def health(self):
        return {
            "ok": True,
            "anyone_can_publish": bool(CONFIG["anyone_can_publish"]),
            "stories_per_day": CONFIG["stories_per_day"],
            "fact_check": "claude" if API_KEY else "editor",
        }

    # ---- accounts

    def signup(self):
        if not LOGIN_LIMIT.allow("signup:" + self.client_address_key()):
            raise ApiError(429, "Too many tries. Please wait a minute.")
        data = self.json_body()
        email = clean_text(data.get("email"), 200).lower()
        password = data.get("password") if isinstance(data.get("password"), str) else ""
        name = clean_text(data.get("name"), MAX_NAME)
        if not EMAIL_RE.match(email):
            raise ApiError(400, "Please enter a valid email address.")
        if len(password) < 8:
            raise ApiError(400, "Your password needs at least 8 characters.")
        if not name:
            raise ApiError(400, "Please enter your name.")
        if DBASE.one("SELECT id FROM users WHERE email = ?", (email,)):
            raise ApiError(409, "There is already an account with that email.")
        salt, digest = hash_password(password)
        # The very first account is the editor (that's you).
        first = DBASE.one("SELECT COUNT(*) AS n FROM users")["n"] == 0
        cur = DBASE.run(
            "INSERT INTO users (email, name, pw_salt, pw_hash, is_editor, created_at) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (email, name, salt, digest, 1 if first else 0, now()),
        )
        user = DBASE.one("SELECT * FROM users WHERE id = ?", (cur.lastrowid,))
        log("New account %d%s" % (user["id"], " (editor)" if first else ""))
        return {"token": self.new_session(user["id"]), "user": user_json(user, private=True)}

    def login(self):
        if not LOGIN_LIMIT.allow("login:" + self.client_address_key()):
            raise ApiError(429, "Too many tries. Please wait a minute.")
        data = self.json_body()
        email = clean_text(data.get("email"), 200).lower()
        password = data.get("password") if isinstance(data.get("password"), str) else ""
        user = DBASE.one("SELECT * FROM users WHERE email = ?", (email,))
        if user:
            _, digest = hash_password(password, user["pw_salt"])
            if hmac.compare_digest(digest, user["pw_hash"]):
                return {"token": self.new_session(user["id"]), "user": user_json(user, private=True)}
        raise ApiError(401, "That email and password don't match.")

    def logout(self):
        header = self.headers.get("Authorization", "")
        if header.startswith("Bearer "):
            DBASE.run("DELETE FROM sessions WHERE token_hash = ?", (token_hash(header[7:].strip()),))
        return {"ok": True}

    def me(self):
        return {"user": user_json(self.current_user(), private=True)}

    def update_me(self):
        user = self.current_user()
        data = self.json_body()
        if "name" in data:
            name = clean_text(data.get("name"), MAX_NAME)
            if not name:
                raise ApiError(400, "Please enter your name.")
            DBASE.run("UPDATE users SET name = ? WHERE id = ?", (name, user["id"]))
        if "is_publisher" in data:
            wants = bool(data.get("is_publisher"))
            if wants and not (CONFIG["anyone_can_publish"] or user["is_editor"]):
                raise ApiError(403, "Publishing isn't open to everyone yet.")
            DBASE.run("UPDATE users SET is_publisher = ? WHERE id = ?", (1 if wants else 0, user["id"]))
        if "new_password" in data:
            current = data.get("password") if isinstance(data.get("password"), str) else ""
            new = data.get("new_password") if isinstance(data.get("new_password"), str) else ""
            _, digest = hash_password(current, user["pw_salt"])
            if not hmac.compare_digest(digest, user["pw_hash"]):
                raise ApiError(401, "Your current password isn't right.")
            if len(new) < 8:
                raise ApiError(400, "Your new password needs at least 8 characters.")
            salt, digest = hash_password(new)
            DBASE.run("UPDATE users SET pw_salt = ?, pw_hash = ? WHERE id = ?", (salt, digest, user["id"]))
        return {"user": user_json(DBASE.one("SELECT * FROM users WHERE id = ?", (user["id"],)), private=True)}

    def put_my_photo(self):
        user = self.current_user()
        self.save_photo("user-%d" % user["id"])
        DBASE.run("UPDATE users SET has_photo = 1 WHERE id = ?", (user["id"],))
        return {"ok": True}

    def delete_me(self):
        user = self.current_user()
        if user["is_editor"]:
            raise ApiError(400, "The editor account can't be deleted from the app.")
        for row in DBASE.all("SELECT id FROM stories WHERE author_id = ?", (user["id"],)):
            remove_file(os.path.join(PHOTOS, "story-%d" % row["id"]))
        remove_file(os.path.join(PHOTOS, "user-%d" % user["id"]))
        DBASE.run("DELETE FROM users WHERE id = ?", (user["id"],))
        return {"ok": True}

    def get_user_photo(self, user_id):
        self.send_file(os.path.join(PHOTOS, "user-%d" % int(user_id)))

    # ---- stories

    def people_feed(self):
        limit = min(int((self.query.get("limit") or ["50"])[0] or 50), 100)
        before = int((self.query.get("before") or ["0"])[0] or 0) or now() + 1
        rows = DBASE.all(
            STORY_SELECT + " WHERE s.status = 'published' AND s.published_at < ? "
            "ORDER BY s.published_at DESC LIMIT ?",
            (before, limit),
        )
        return {"stories": [story_json(r, full=False) for r in rows]}

    def my_stories(self):
        user = self.current_user()
        rows = DBASE.all(STORY_SELECT + " WHERE s.author_id = ? ORDER BY s.updated_at DESC", (user["id"],))
        return {"stories": [story_json(r, full=False) for r in rows]}

    def check_can_write(self, user):
        if not user["is_editor"] and not (CONFIG["anyone_can_publish"] and user["is_publisher"]):
            raise ApiError(403, "Switch on publisher mode to write stories.")

    def create_story(self):
        user = self.current_user()
        self.check_can_write(user)
        data = self.json_body()
        title, chapters = self.read_story_fields(data)
        cur = DBASE.run(
            "INSERT INTO stories (author_id, title, chapters, created_at, updated_at) VALUES (?, ?, ?, ?, ?)",
            (user["id"], title, json.dumps(chapters), now(), now()),
        )
        return {"story": story_json(self.load_story(cur.lastrowid))}

    def read_story_fields(self, data):
        title = clean_text(data.get("title"), MAX_TITLE)
        chapters = []
        raw = data.get("chapters") if isinstance(data.get("chapters"), list) else []
        for item in raw[:MAX_CHAPTERS]:
            if isinstance(item, dict):
                chapters.append({
                    "title": clean_text(item.get("title"), MAX_TITLE),
                    "text": clean_text(item.get("text"), MAX_CHAPTER_TEXT),
                })
        return title, chapters

    def get_story(self, story_id):
        row = self.load_story(story_id)
        if row["status"] != "published":
            user = self.current_user(required=False)
            if not user or (user["id"] != row["author_id"] and not user["is_editor"]):
                raise ApiError(404, "That story doesn't exist.")
        return {"story": story_json(row)}

    def update_story(self, story_id):
        user, row = self.own_story(story_id)
        if row["status"] not in ("draft", "rejected"):
            raise ApiError(409, "This story has been sent in, so it can't be changed now.")
        title, chapters = self.read_story_fields(self.json_body())
        DBASE.run(
            "UPDATE stories SET title = ?, chapters = ?, status = 'draft', updated_at = ? WHERE id = ?",
            (title, json.dumps(chapters), now(), row["id"]),
        )
        return {"story": story_json(self.load_story(row["id"]))}

    def delete_story(self, story_id):
        user = self.current_user()
        row = self.load_story(story_id)
        if row["author_id"] != user["id"] and not user["is_editor"]:
            raise ApiError(403, "That isn't your story.")
        remove_file(os.path.join(PHOTOS, "story-%d" % row["id"]))
        DBASE.run("DELETE FROM stories WHERE id = ?", (row["id"],))
        return {"ok": True}

    def put_story_photo(self, story_id):
        user, row = self.own_story(story_id)
        if row["status"] not in ("draft", "rejected"):
            raise ApiError(409, "This story has been sent in, so it can't be changed now.")
        self.save_photo("story-%d" % row["id"])
        DBASE.run("UPDATE stories SET has_photo = 1, updated_at = ? WHERE id = ?", (now(), row["id"]))
        return {"ok": True}

    def get_story_photo(self, story_id):
        row = self.load_story(story_id)
        if row["status"] != "published":
            user = self.current_user(required=False)
            if not user or (user["id"] != row["author_id"] and not user["is_editor"]):
                raise ApiError(404, "No picture.")
        self.send_file(os.path.join(PHOTOS, "story-%d" % row["id"]))

    def submit_story(self, story_id):
        user, row = self.own_story(story_id)
        self.check_can_write(user)
        if row["status"] not in ("draft", "rejected"):
            raise ApiError(409, "This story has already been sent in.")
        chapters = json.loads(row["chapters"])
        if not row["title"] or not any(c.get("text") for c in chapters):
            raise ApiError(400, "A story needs a title and some text.")
        if not user["is_editor"]:
            sent = DBASE.one(
                "SELECT COUNT(*) AS n FROM stories WHERE author_id = ? AND submitted_at > ?",
                (user["id"], now() - 86400),
            )["n"]
            if sent >= CONFIG["stories_per_day"]:
                raise ApiError(429, "You can send in %d stories a day. Please try again tomorrow." % CONFIG["stories_per_day"])
        result, note = claude_check(row["title"], chapters)
        if result == "pass":
            status, published = "published", now()
        elif result == "fail":
            status, published = "rejected", None
        elif user["is_editor"] and not API_KEY:
            # You are the editor, so your own stories don't wait for you.
            status, published, note = "published", now(), ""
        else:
            status, published = "waiting", None
        DBASE.run(
            "UPDATE stories SET status = ?, review_note = ?, submitted_at = ?, published_at = ?, updated_at = ? WHERE id = ?",
            (status, note, now(), published, now(), row["id"]),
        )
        log("Story %d sent in: %s" % (row["id"], status))
        return {"story": story_json(self.load_story(row["id"]))}

    def report_story(self, story_id):
        user = self.current_user()
        row = self.load_story(story_id)
        if row["status"] != "published":
            raise ApiError(404, "That story doesn't exist.")
        reason = clean_text(self.json_body().get("reason"), 300)
        DBASE.run(
            "INSERT OR IGNORE INTO reports (story_id, user_id, reason, created_at) VALUES (?, ?, ?, ?)",
            (row["id"], user["id"], reason, now()),
        )
        count = DBASE.one("SELECT COUNT(*) AS n FROM reports WHERE story_id = ?", (row["id"],))["n"]
        hide = count >= CONFIG["reports_to_hide"]
        note = "Hidden after %d reports. Waiting for the editor." % count
        if API_KEY and not hide:
            # Claude takes a second look when a story is reported.
            result, reason_text = claude_check(row["title"], json.loads(row["chapters"]))
            if result == "fail":
                hide, note = True, "Hidden after a report and a second fact check: " + reason_text
        if hide:
            DBASE.run("UPDATE stories SET status = 'hidden', review_note = ? WHERE id = ?", (note, row["id"]))
            log("Story %d hidden after reports" % row["id"])
        return {"ok": True, "message": "Thanks. We'll take a look."}

    # ---- editor review

    def review_queue(self):
        self.require_editor()
        rows = DBASE.all(
            STORY_SELECT + " WHERE s.status IN ('waiting', 'hidden') ORDER BY s.submitted_at",
        )
        stories = []
        for r in rows:
            item = story_json(r)
            item["reports"] = [
                {"reason": x["reason"], "at": x["created_at"]}
                for x in DBASE.all("SELECT reason, created_at FROM reports WHERE story_id = ?", (r["id"],))
            ]
            stories.append(item)
        return {"stories": stories}

    def review_decide(self, story_id):
        self.require_editor()
        row = self.load_story(story_id)
        data = self.json_body()
        decision = data.get("decision")
        note = clean_text(data.get("note"), 300)
        if decision == "publish":
            DBASE.run(
                "UPDATE stories SET status = 'published', review_note = ?, published_at = COALESCE(published_at, ?) WHERE id = ?",
                (note, now(), row["id"]),
            )
            DBASE.run("DELETE FROM reports WHERE story_id = ?", (row["id"],))
        elif decision == "reject":
            DBASE.run(
                "UPDATE stories SET status = 'rejected', review_note = ? WHERE id = ?",
                (note or "This story didn't pass the fact check.", row["id"]),
            )
        elif decision == "hide":
            DBASE.run("UPDATE stories SET status = 'hidden', review_note = ? WHERE id = ?", (note, row["id"]))
        else:
            raise ApiError(400, "Decision must be publish, reject or hide.")
        return {"story": story_json(self.load_story(row["id"]))}

    # ---- likes

    def item_from_request(self):
        item = (self.query.get("item") or [""])[0]
        if not ITEM_RE.match(item):
            raise ApiError(400, "Unknown item.")
        return item

    def get_likes(self):
        items = [i for i in ",".join(self.query.get("items") or []).split(",") if ITEM_RE.match(i)][:200]
        user = self.current_user(required=False)
        counts, mine = {}, []
        for item in items:
            counts[item] = DBASE.one("SELECT COUNT(*) AS n FROM likes WHERE item = ?", (item,))["n"]
            if user and DBASE.one("SELECT 1 FROM likes WHERE item = ? AND user_id = ?", (item, user["id"])):
                mine.append(item)
        return {"counts": counts, "liked": mine}

    def like(self):
        user = self.current_user()
        item = self.item_from_request()
        DBASE.run("INSERT OR IGNORE INTO likes (item, user_id, created_at) VALUES (?, ?, ?)", (item, user["id"], now()))
        return {"count": DBASE.one("SELECT COUNT(*) AS n FROM likes WHERE item = ?", (item,))["n"], "liked": True}

    def unlike(self):
        user = self.current_user()
        item = self.item_from_request()
        DBASE.run("DELETE FROM likes WHERE item = ? AND user_id = ?", (item, user["id"]))
        return {"count": DBASE.one("SELECT COUNT(*) AS n FROM likes WHERE item = ?", (item,))["n"], "liked": False}


def remove_file(path):
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def main():
    global DBASE
    os.makedirs(PHOTOS, exist_ok=True)
    DBASE = DB(os.path.join(DATA, "sunrise.db"))
    port = int(CONFIG["port"])
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    log("Sunrise Press server is running on http://127.0.0.1:%d" % port)
    log("Fact checks: %s" % ("Claude (%s)" % CONFIG["claude_model"] if API_KEY else "you review stories in the app"))
    log("Press Control-C to stop it.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        log("Stopped.")


DBASE = None

if __name__ == "__main__":
    if sys.version_info < (3, 8):
        sys.exit("Please use Python 3.8 or newer.")
    main()
