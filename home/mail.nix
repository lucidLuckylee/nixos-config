# Newest inbox messages for the Quickshell mail menu, over IMAP. The
# credentials come from pass; mailbox.org has one login for mail and CalDAV.
{ pkgs }:

let
  pass = "${pkgs.pass}/bin/pass";
in pkgs.writeShellScript "mail-inbox" ''
  set -euo pipefail
  export PATH="${pkgs.gnupg}/bin:$PATH"
  export MAIL_HOST="imap.mailbox.org"
  export MAIL_USERNAME="$(${pass} show mailbox.org/caldav/username)"
  export MAIL_PASSWORD="$(${pass} show mailbox.org/caldav/password)"
  exec ${pkgs.python3}/bin/python3 ${./mail.py} "$@"
''
