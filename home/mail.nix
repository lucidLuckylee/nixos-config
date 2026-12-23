# Newest inbox messages for the Quickshell mail menu, over IMAP, and their
# calendar invitations into the CalDAV calendar. The credentials come from
# pass; mailbox.org has one login for mail and CalDAV.
{ pkgs }:

let
  python = pkgs.python3.withPackages (p: [ p.caldav ]);
  pass = "${pkgs.pass}/bin/pass";
in pkgs.writeShellScript "mail-inbox" ''
  set -euo pipefail
  export PATH="${pkgs.gnupg}/bin:$PATH"
  export MAIL_HOST="imap.mailbox.org"
  export MAIL_CALDAV_URL="https://dav.mailbox.org/caldav/"
  export MAIL_CALENDAR="Calendar"
  export MAIL_USERNAME="$(${pass} show mailbox.org/caldav/username)"
  export MAIL_PASSWORD="$(${pass} show mailbox.org/caldav/password)"
  exec ${python}/bin/python3 ${./mail.py} "$@"
''
