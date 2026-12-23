"""Fetch the newest inbox messages and write them as JSON for the Quickshell bar.

Usage: mail.py OUTPUT_JSON
       mail.py --apply INVITATION.ics
MAIL_HOST, MAIL_USERNAME and MAIL_PASSWORD name the IMAP account. Messages
are only peeked at, so nothing is marked as read. Each row carries its text,
the link a confirmation mail wants clicked, if it has one, and the calendar
invitation it brings, which is kept beside the output as an .ics file. A
failure keeps the previous output, and the exit status reports it so the
bar can flag it.

--apply puts such an invitation into the calendar MAIL_CALENDAR at
MAIL_CALDAV_URL: a request adds the event or replaces the one with its UID,
a cancellation removes it. No answer is sent to the organiser.
"""

import email
import email.policy
import imaplib
import json
import os
import re
import sys
import tempfile
from datetime import datetime, timezone
from email.utils import parseaddr, parsedate_to_datetime
from html.parser import HTMLParser
from urllib.parse import urlsplit

import icalendar

COUNT = 12
BODY_LIMIT = 6000
LOCAL_TZ = datetime.now().astimezone().tzinfo
# Enough of a message for its text; attachments are cut off.
PEEK_BYTES = 262144

URL = re.compile(r"""https?://[^\s<>"']+""")
WANTED = re.compile(
    r"confirm|verif|activat|validat|best(ä|ae)tig|aktivier|anmeld|log-?in|sign-?in"
    r"|magic|token|reset|passwor[dt]|registr|opt-?in|einloggen|freischalt", re.I)
UNWANTED = re.compile(
    r"unsubscribe|abmelden|abbestellen|preferences|einstellungen|view.{0,12}browser|im browser"
    r"|privacy|datenschutz|impressum|help|hilfe|support|\.(png|jpe?g|gif|svg|css)(\?|$)", re.I)


class Anchors(HTMLParser):
    """Collects (href, text) of every link in an HTML part."""

    def __init__(self):
        super().__init__()
        self.links = []
        self.href = None
        self.text = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.href = dict(attrs).get("href")
            self.text = []

    def handle_data(self, data):
        if self.href:
            self.text.append(data)

    def handle_endtag(self, tag):
        if tag == "a" and self.href:
            self.links.append((self.href, " ".join(self.text)))
            self.href = None


class Prose(HTMLParser):
    """The text of an HTML part, a line per block."""

    BLOCKS = {"p", "div", "br", "tr", "li", "h1", "h2", "h3", "h4", "table", "blockquote"}
    SKIPPED = {"script", "style", "head", "title"}

    def __init__(self):
        super().__init__()
        self.parts = []
        self.skipping = 0

    def handle_starttag(self, tag, attrs):
        if tag in self.SKIPPED:
            self.skipping += 1
        elif tag in self.BLOCKS:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in self.SKIPPED:
            self.skipping = max(0, self.skipping - 1)
        elif tag in self.BLOCKS:
            self.parts.append("\n")

    def handle_data(self, data):
        if not self.skipping:
            self.parts.append(" ".join(data.split()) + " " if data.strip() else "")


def shorten(match):
    """A long address is noise in a text that is read: its host stands for it."""
    url = match.group(0)
    return url if len(url) <= 70 else "%s://%s/…" % (urlsplit(url).scheme, urlsplit(url).hostname)


def body(message):
    plain, html = None, None
    for part in message.walk():
        if part.get_content_disposition() == "attachment":
            continue
        kind = part.get_content_type()
        if kind not in ("text/plain", "text/html"):
            continue
        try:
            content = part.get_content()
        except Exception:
            continue
        if kind == "text/plain" and plain is None:
            plain = content
        elif kind == "text/html" and html is None:
            html = content
    text = plain if plain and plain.strip() else ""
    if not text and html:
        prose = Prose()
        prose.feed(html)
        text = "".join(prose.parts)
    lines = [line.strip() for line in URL.sub(shorten, text).splitlines()]
    text = re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()
    return text if len(text) <= BODY_LIMIT else text[:BODY_LIMIT].rstrip() + "\n…"


def moment(value):
    """An invitation's start or end for the bar: local time, or a plain date."""
    if not isinstance(value, datetime):
        return value.isoformat()
    return (value.replace(tzinfo=LOCAL_TZ) if value.tzinfo is None else value.astimezone(LOCAL_TZ)).isoformat()


def invitation(message, directory, uid):
    """The event a mail invites to or cancels; its calendar data goes into a file."""
    for part in message.walk():
        if part.get_content_type() != "text/calendar":
            continue
        try:
            raw = part.get_payload(decode=True)
            calendar = icalendar.Calendar.from_ical(raw)
            event = calendar.walk("VEVENT")[0]
            start = event.decoded("DTSTART")
        except Exception:
            continue
        path = os.path.join(directory, "%d.ics" % uid)
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as file:
            file.write(raw)
        return {
            "uid": str(event.get("UID", "")),
            "summary": str(event.get("SUMMARY", "")) or "(untitled)",
            "start": moment(start),
            "allDay": not isinstance(start, datetime),
            "method": str(calendar.get("METHOD", "REQUEST")).upper(),
            "file": path,
        }
    return None


def links(message):
    found = []
    for part in message.walk():
        kind = part.get_content_type()
        if kind not in ("text/plain", "text/html"):
            continue
        try:
            body = part.get_content()
        except Exception:
            continue
        if kind == "text/html":
            parser = Anchors()
            parser.feed(body)
            found += parser.links
        else:
            found += [(url.rstrip(".,;:)>]}'\""), "") for url in URL.findall(body)]
    return [(url, text) for url, text in found if url.startswith(("http://", "https://"))]


def confirmation_link(message):
    """The link that asks to be clicked: the one that talks most about confirming."""
    best, best_score = None, 0
    for url, text in links(message):
        if UNWANTED.search(url) or UNWANTED.search(text):
            continue
        score = 2 * len(WANTED.findall(text)) + len(WANTED.findall(url))
        if score > best_score:
            best, best_score = url, score
    return best


def describe(uid, flags, raw, invitations):
    message = email.message_from_bytes(raw, policy=email.policy.default)
    name, address = parseaddr(str(message.get("From", "")))
    try:
        date = parsedate_to_datetime(str(message.get("Date"))).astimezone(timezone.utc)
    except Exception:
        date = datetime.now(timezone.utc)
    link = confirmation_link(message)
    return {
        "uid": uid,
        "from": name or address,
        "subject": " ".join(str(message.get("Subject", "")).split()) or "(no subject)",
        "date": date.isoformat(),
        "unseen": b"\\Seen" not in flags,
        "link": link,
        "host": urlsplit(link).hostname if link else None,
        "body": body(message),
        "invite": invitation(message, invitations, uid),
    }


def fetch(invitations):
    box = imaplib.IMAP4_SSL(os.environ["MAIL_HOST"], timeout=20)
    try:
        box.login(os.environ["MAIL_USERNAME"], os.environ["MAIL_PASSWORD"])
        box.select("INBOX", readonly=True)
        _, data = box.uid("search", None, "ALL")
        uids = data[0].split()[-COUNT:]
        _, unseen = box.uid("search", None, "UNSEEN")
        rows = []
        if uids:
            _, data = box.uid("fetch", b",".join(uids), "(FLAGS BODY.PEEK[]<0.%d>)" % PEEK_BYTES)
            for item in data:
                if not isinstance(item, tuple):
                    continue
                uid = re.search(rb"UID (\d+)", item[0])
                flags = re.search(rb"FLAGS \(([^)]*)\)", item[0])
                rows.append(describe(int(uid.group(1)), flags.group(1) if flags else b"", item[1], invitations))
        rows.sort(key=lambda row: row["uid"], reverse=True)
        return rows, len(unseen[0].split())
    finally:
        try:
            box.logout()
        except Exception:
            pass


def apply(path):
    import caldav

    with open(path, "rb") as file:
        calendar = icalendar.Calendar.from_ical(file.read())
    method = str(calendar.get("METHOD", "REQUEST")).upper()
    # A stored calendar object must not carry the scheduling method.
    if "METHOD" in calendar:
        del calendar["METHOD"]
    uid = str(calendar.walk("VEVENT")[0]["UID"])

    with caldav.DAVClient(url=os.environ["MAIL_CALDAV_URL"], username=os.environ["MAIL_USERNAME"],
                          password=os.environ["MAIL_PASSWORD"]) as client:
        wanted = os.environ["MAIL_CALENDAR"]
        target = next(c for c in client.principal().calendars() if str(c.get_display_name()) == wanted)
        try:
            existing = target.event_by_uid(uid)
        except Exception as error:
            if type(error).__name__ != "NotFoundError":
                raise
            existing = None
        if method == "CANCEL":
            if existing:
                existing.delete()
        elif existing:
            existing.data = calendar.to_ical().decode()
            existing.save()
        else:
            target.save_event(calendar.to_ical().decode())


def main():
    if sys.argv[1] == "--apply":
        try:
            apply(sys.argv[2])
        except Exception as error:
            print("mail: %s" % error, file=sys.stderr)
            return 1
        return 0

    output = sys.argv[1]
    invitations = os.path.join(os.path.dirname(output), "mail-invitations")
    os.makedirs(invitations, mode=0o700, exist_ok=True)
    try:
        rows, unseen = fetch(invitations)
    except Exception as error:
        print("mail: %s" % error, file=sys.stderr)
        return 1
    # Invitations of mails that have left the list.
    kept = {os.path.basename(row["invite"]["file"]) for row in rows if row["invite"]}
    for name in os.listdir(invitations):
        if name not in kept:
            os.remove(os.path.join(invitations, name))
    # The subjects are private: the file is the user's alone, and replaced whole.
    handle, temporary = tempfile.mkstemp(dir=os.path.dirname(output))
    with os.fdopen(handle, "w") as file:
        json.dump({"synced": datetime.now(timezone.utc).isoformat(), "unseen": unseen, "messages": rows}, file)
    os.replace(temporary, output)
    return 0


if __name__ == "__main__":
    sys.exit(main())
