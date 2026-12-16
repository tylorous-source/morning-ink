"""Morning Ink: the code side of the daily news job.

The work is split in three, so no Claude API key is needed:

  1. fetch   (GitHub Actions, early morning)
     Gets today's articles: full text from The Guardian, headlines and short
     excerpts from BBC News. Saves them to raw/<date>.json.

  2. Claude  (a scheduled Claude task on your subscription, see NIGHTLY.md)
     Reads raw/<date>.json and writes analysis/<date>.json: the core idea,
     summary, blue words and yellow parts for each article.

  3. build + email   (GitHub Actions, runs when analysis/<date>.json arrives)
     Combines the two, checks every highlight really appears in the article,
     writes docs/news/<date>.json, latest.json and index.json (published by
     GitHub Pages for the app), then emails subscribers through Resend.

Commands:
  python news_job.py fetch
  python news_job.py build [--date 2026-12-13]
  python news_job.py email

Keys come from environment variables (GitHub secrets), never from the code:
  GUARDIAN_API_KEY    for fetch (Guardian articles are skipped without it)
  RESEND_API_KEY      for email (email is skipped without it)
  EMAIL_FROM          e.g. "Morning Ink <onboarding@resend.dev>"
  SUBSCRIBERS         comma-separated email addresses
  SITE_URL            the GitHub Pages address, used for links in the email
"""

from __future__ import annotations

import argparse
import datetime as dt
import email.utils
import html
import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path

import requests

SCHEMA_VERSION = 1
RAW_DIR = Path("raw")
ANALYSIS_DIR = Path("analysis")
OUTPUT_DIR = Path(os.environ.get("OUTPUT_DIR", "docs/news"))
GUARDIAN_COUNT = int(os.environ.get("GUARDIAN_COUNT", "6"))
BBC_COUNT = int(os.environ.get("BBC_COUNT", "4"))
GUARDIAN_SECTIONS = os.environ.get(
    "GUARDIAN_SECTIONS", "world|uk-news|science|technology|environment"
)
BBC_FEED = os.environ.get("BBC_FEED", "https://feeds.bbci.co.uk/news/rss.xml")
WORDS_PER_MINUTE = 230

# The categories readers can filter by and get alerts for.
CATEGORIES = [
    "World", "UK", "US", "Politics", "Business", "Technology",
    "Science", "Environment", "Health", "Sport", "Culture",
]
# Used when the notes don't give a category: the source's own section name.
SECTION_TO_CATEGORY = {
    "world news": "World", "australia news": "World", "uk news": "UK",
    "us news": "US", "politics": "Politics", "business": "Business",
    "money": "Business", "technology": "Technology", "science": "Science",
    "environment": "Environment", "society": "Health", "sport": "Sport",
    "football": "Sport", "culture": "Culture", "film": "Culture",
    "music": "Culture", "books": "Culture", "television & radio": "Culture",
}
HTTP_HEADERS = {"User-Agent": "morning-ink/1.0"}

# ---------------------------------------------------------------- fetching


class _ParagraphParser(HTMLParser):
    """Collects the plain text of each <p> in an HTML body."""

    def __init__(self) -> None:
        super().__init__()
        self.paragraphs: list[str] = []
        self._depth = 0
        self._buf: list[str] = []

    def handle_starttag(self, tag, attrs):
        if tag == "p":
            self._depth += 1
        elif tag == "br" and self._depth:
            self._buf.append(" ")

    def handle_endtag(self, tag):
        if tag == "p" and self._depth:
            self._depth -= 1
            if not self._depth:
                text = re.sub(r"\s+", " ", "".join(self._buf)).strip()
                if text:
                    self.paragraphs.append(text)
                self._buf = []

    def handle_data(self, data):
        if self._depth:
            self._buf.append(data)


def html_to_paragraphs(body_html: str) -> list[str]:
    parser = _ParagraphParser()
    parser.feed(body_html or "")
    return parser.paragraphs


FETCH_NOTES: list[str] = []  # saved into raw/<date>.json to explain gaps


def fetch_guardian(api_key: str, count: int) -> list[dict]:
    since = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=1)).date().isoformat()
    params = {
        "api-key": api_key,
        "section": GUARDIAN_SECTIONS,
        "type": "article",
        "from-date": since,
        "order-by": "newest",
        "page-size": count * 2,  # extra, because some turn out empty
        "show-fields": "body,byline,thumbnail,wordcount",
    }
    return fetch_guardian_with(params, count)


def fetch_guardian_with(params: dict, count: int) -> list[dict]:
    resp = requests.get(
        "https://content.guardianapis.com/search",
        params=params,
        headers=HTTP_HEADERS,
        timeout=30,
    )
    if not resp.ok:
        # Only the status code: the URL holds the API key and this note is public.
        FETCH_NOTES.append(f"Guardian answered HTTP {resp.status_code}")
        if resp.status_code != 414 or "section" not in params:
            return []
        # 414 means the request address was too long: retry with fewer options.
        params.pop("section")
        return fetch_guardian_with(params, count)
    results = resp.json()["response"]["results"]
    FETCH_NOTES.append(f"Guardian returned {len(results)} results")
    articles = []
    for item in results:
        fields = item.get("fields", {})
        paragraphs = html_to_paragraphs(fields.get("body", ""))
        if len(paragraphs) < 3:
            continue  # live blogs, galleries and the like
        articles.append(
            {
                "id": f"guardian:{item['id']}",
                "source": "guardian",
                "source_name": "The Guardian",
                "section": item.get("sectionName"),
                "title": item["webTitle"],
                "byline": fields.get("byline"),
                "url": item["webUrl"],
                "image_url": fields.get("thumbnail"),
                "published_at": item["webPublicationDate"],
                "full_text": True,
                "paragraphs": paragraphs,
            }
        )
        if len(articles) == count:
            break
    return articles


def fetch_bbc(count: int) -> list[dict]:
    resp = requests.get(BBC_FEED, headers=HTTP_HEADERS, timeout=30)
    resp.raise_for_status()
    root = ET.fromstring(resp.content)
    media = "{http://search.yahoo.com/mrss/}"
    articles = []
    for item in root.iter("item"):
        link = (item.findtext("link") or "").strip()
        title = (item.findtext("title") or "").strip()
        excerpt = html.unescape((item.findtext("description") or "").strip())
        if not link or not title or not excerpt:
            continue
        if any(part in link for part in ("/live/", "/videos/", "/sounds/", "/av/")):
            continue  # not readable articles
        thumb = item.find(f"{media}thumbnail")
        published = item.findtext("pubDate")
        published_at = (
            email.utils.parsedate_to_datetime(published).astimezone(dt.timezone.utc)
            if published
            else dt.datetime.now(dt.timezone.utc)
        )
        articles.append(
            {
                "id": "bbc:" + link.split("?")[0].rstrip("/").rsplit("/", 1)[-1],
                "source": "bbc",
                "source_name": "BBC News",
                "section": None,
                "title": title,
                "byline": None,
                "url": link.split("?")[0],
                "image_url": thumb.get("url") if thumb is not None else None,
                "published_at": published_at.isoformat().replace("+00:00", "Z"),
                "full_text": False,
                "paragraphs": [excerpt],
            }
        )
        if len(articles) == count:
            break
    return articles




# ---------------------------------------------------------------- assembling


def build_article(raw: dict, analysis: dict) -> dict:
    """Combine fetched article + Claude's analysis, and check the highlights.

    Blue words and yellow parts that cannot be found in the text are dropped,
    so the app never has to deal with a highlight that does not match.
    """
    paragraphs = raw["paragraphs"]
    summary = analysis["summary"].strip()
    searchable = "\n".join(paragraphs + [summary]).lower()

    blue_words, seen = [], set()
    for item in analysis["blue_words"]:
        word = item["word"].strip()
        if word and word.lower() in searchable and word.lower() not in seen:
            seen.add(word.lower())
            blue_words.append({"word": word, "definition": item["definition"].strip()})

    yellow_parts = []
    for part in analysis["yellow_parts"]:
        part = part.strip()
        if part and any(part in p for p in paragraphs) and part not in yellow_parts:
            yellow_parts.append(part)

    dropped = (len(analysis["blue_words"]) - len(blue_words)) + (
        len(analysis["yellow_parts"]) - len(yellow_parts)
    )
    if dropped:
        print(f"  dropped {dropped} highlight(s) that did not match the text")

    category = analysis.get("category")
    if category not in CATEGORIES:
        category = SECTION_TO_CATEGORY.get((raw.get("section") or "").lower())

    importance = analysis.get("importance")
    if isinstance(importance, (int, float)) and not isinstance(importance, bool):
        importance = max(1, min(10, round(importance)))
    else:
        importance = None

    words = sum(len(p.split()) for p in paragraphs)
    return {
        **raw,
        "category": category,
        "importance": importance,
        "core_idea": analysis["core_idea"].strip(),
        "summary": summary,
        "reading_minutes": max(1, round(words / WORDS_PER_MINUTE)),
        "summary_minutes": max(1, round(len(summary.split()) / WORDS_PER_MINUTE)),
        "blue_words": blue_words,
        "yellow_parts": yellow_parts,
    }


def build_edition(articles: list[dict], date: str) -> dict:
    # Most important first. Stories without a score count as 5 (middle) and
    # otherwise keep the order they were fetched in.
    articles = sorted(articles, key=lambda a: -(a.get("importance") or 5))
    return {
        "schema_version": SCHEMA_VERSION,
        "date": date,
        "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "model": "Claude (Morning Ink nightly task)",
        "articles": articles,
    }


def write_edition(edition: dict, out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    body = json.dumps(edition, ensure_ascii=False, indent=2) + "\n"
    (out_dir / f"{edition['date']}.json").write_text(body, encoding="utf-8")
    (out_dir / "latest.json").write_text(body, encoding="utf-8")

    dates = sorted(
        (p.stem for p in out_dir.glob("????-??-??.json")), reverse=True
    )
    index = {"schema_version": SCHEMA_VERSION, "dates": dates}
    (out_dir / "index.json").write_text(json.dumps(index, indent=2) + "\n", encoding="utf-8")


# ---------------------------------------------------------------- email


def build_email_html(edition: dict, site_url: str) -> str:
    parts = [
        '<div style="font-family:-apple-system,Helvetica,Arial,sans-serif;max-width:600px;margin:auto;color:#222">',
        f"<h1 style=\"font-size:22px\">Morning Ink · {html.escape(edition['date'])}</h1>",
    ]
    for a in edition["articles"]:
        link = a["url"]
        if site_url:
            link = f"{site_url.rstrip('/')}/?date={edition['date']}#{a['id']}"
        parts.append(
            f'<div style="margin:24px 0;padding-bottom:16px;border-bottom:1px solid #eee">'
            f'<div style="font-size:12px;color:#888">{html.escape(a["source_name"])}'
            f" · {a['reading_minutes']} min read</div>"
            f'<h2 style="font-size:18px;margin:6px 0"><a href="{html.escape(link)}" style="color:#111">'
            f"{html.escape(a['title'])}</a></h2>"
            f'<p style="margin:6px 0"><b>{html.escape(a["core_idea"])}</b></p>'
            f'<p style="margin:6px 0">{html.escape(a["summary"])}</p>'
            f'<p style="margin:6px 0;font-size:13px"><a href="{html.escape(a["url"])}">Read the original</a></p>'
            "</div>"
        )
    parts.append(
        '<p style="font-size:12px;color:#888">Summaries are written by AI (Claude) and can contain mistakes. '
        "Articles belong to The Guardian and BBC News.</p></div>"
    )
    return "".join(parts)


def send_emails(edition: dict) -> None:
    api_key = os.environ.get("RESEND_API_KEY")
    recipients = [a.strip() for a in os.environ.get("SUBSCRIBERS", "").split(",") if a.strip()]
    if not api_key or not recipients:
        print("Email skipped: RESEND_API_KEY or SUBSCRIBERS is not set.")
        return
    sender = os.environ.get("EMAIL_FROM", "Morning Ink <onboarding@resend.dev>")
    body = build_email_html(edition, os.environ.get("SITE_URL", ""))
    failures = 0
    for to in recipients:  # one email each, so subscribers don't see each other's address
        resp = requests.post(
            "https://api.resend.com/emails",
            headers={
                "Authorization": f"Bearer {api_key}",
                # Stops a double send if the job is re-run the same day.
                "Idempotency-Key": f"daily-news-{edition['date']}-{to}",
            },
            json={
                "from": sender,
                "to": [to],
                "subject": f"Morning Ink · {edition['date']}",
                "html": body,
            },
            timeout=30,
        )
        if resp.ok:
            print(f"Emailed {to}")
        else:
            failures += 1
            print(f"Email to {to} failed: {resp.status_code} {resp.text}", file=sys.stderr)
    if failures:
        raise SystemExit(f"{failures} email(s) failed")



# ---------------------------------------------------------------- commands


def today() -> str:
    return dt.datetime.now(dt.timezone.utc).date().isoformat()


def cmd_fetch(date: str) -> None:
    raw_articles: list[dict] = []
    guardian_key = (os.environ.get("GUARDIAN_API_KEY") or "").strip()
    if guardian_key:
        # Length only, never the key: a Guardian key is normally 36 characters.
        FETCH_NOTES.append(f"Guardian key is {len(guardian_key)} characters long")
    if guardian_key:
        try:
            raw_articles += fetch_guardian(guardian_key, GUARDIAN_COUNT)
        except requests.RequestException as e:
            print(f"Guardian fetch failed: {e}", file=sys.stderr)
            FETCH_NOTES.append(f"Guardian fetch failed: {type(e).__name__}")
    else:
        print("Guardian skipped: GUARDIAN_API_KEY is not set.")
        FETCH_NOTES.append("Guardian skipped: GUARDIAN_API_KEY is not set")
    try:
        raw_articles += fetch_bbc(BBC_COUNT)
    except (requests.RequestException, ET.ParseError) as e:
        print(f"BBC fetch failed: {e}", file=sys.stderr)
    if not raw_articles:
        raise SystemExit("No articles fetched, nothing to do.")

    RAW_DIR.mkdir(exist_ok=True)
    path = RAW_DIR / f"{date}.json"
    path.write_text(
        json.dumps({"date": date, "fetch_notes": FETCH_NOTES, "articles": raw_articles}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Saved {len(raw_articles)} articles to {path}")


def cmd_build(date: str) -> None:
    raw = json.loads((RAW_DIR / f"{date}.json").read_text(encoding="utf-8"))
    analysis_path = ANALYSIS_DIR / f"{date}.json"
    analyses = json.loads(analysis_path.read_text(encoding="utf-8"))

    articles = []
    for item in raw["articles"]:
        a = analyses.get(item["id"])
        if not a:
            print(f"No analysis for {item['id']}, left out")
            continue
        missing = {"core_idea", "summary", "blue_words", "yellow_parts"} - a.keys()
        if missing:
            print(f"Analysis for {item['id']} is missing {sorted(missing)}, left out")
            continue
        print(f"Checking: {item['title']}")
        articles.append(build_article(item, a))
    if not articles:
        raise SystemExit(f"No usable analyses in {analysis_path}, nothing written.")

    edition = build_edition(articles, date)
    write_edition(edition, OUTPUT_DIR)
    print(f"Wrote {len(articles)} articles to {OUTPUT_DIR}/{date}.json")


def cmd_email() -> None:
    send_emails(json.loads((OUTPUT_DIR / "latest.json").read_text(encoding="utf-8")))


def main() -> None:
    parser = argparse.ArgumentParser(description="Morning Ink daily news job.")
    parser.add_argument("command", choices=["fetch", "build", "email"])
    parser.add_argument("--date", default=today(), help="YYYY-MM-DD, default today (UTC)")
    args = parser.parse_args()
    if args.command == "fetch":
        cmd_fetch(args.date)
    elif args.command == "build":
        cmd_build(args.date)
    else:
        cmd_email()


if __name__ == "__main__":
    main()
