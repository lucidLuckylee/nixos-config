"""Fetch the newest inbox messages and write them as JSON for the Quickshell bar.

Usage: mail.py OUTPUT_JSON
MAIL_HOST, MAIL_USERNAME and MAIL_PASSWORD name the IMAP account. Messages
are only peeked at, so nothing is marked as read. Each row carries the link
a confirmation mail wants clicked, if it has one. A failure keeps the
previous output, and the exit status reports it so the bar can flag it.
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

COUNT = 12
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


def describe(uid, flags, raw):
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
    }


def fetch():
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
                rows.append(describe(int(uid.group(1)), flags.group(1) if flags else b"", item[1]))
        rows.sort(key=lambda row: row["uid"], reverse=True)
        return rows, len(unseen[0].split())
    finally:
        try:
            box.logout()
        except Exception:
            pass


def main():
    output = sys.argv[1]
    try:
        rows, unseen = fetch()
    except Exception as error:
        print("mail: %s" % error, file=sys.stderr)
        return 1
    os.makedirs(os.path.dirname(output), exist_ok=True)
    # The subjects are private: the file is the user's alone, and replaced whole.
    handle, temporary = tempfile.mkstemp(dir=os.path.dirname(output))
    with os.fdopen(handle, "w") as file:
        json.dump({"synced": datetime.now(timezone.utc).isoformat(), "unseen": unseen, "messages": rows}, file)
    os.replace(temporary, output)
    return 0


if __name__ == "__main__":
    sys.exit(main())
