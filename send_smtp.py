import json
import mimetypes
import os
import smtplib
import sys
from email.header import Header
from email.message import EmailMessage
from email.utils import formataddr


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: send_smtp.py <payload.json>", file=sys.stderr)
        return 1

    with open(sys.argv[1], "r", encoding="utf-8-sig") as f:
        data = json.load(f)

    msg = EmailMessage()
    msg["From"] = formataddr((data["sender_name"], data["sender_email"]))
    msg["To"] = data["to_email"]
    msg["Subject"] = str(Header(data["subject"], "utf-8"))
    msg.set_content(data["body"], subtype="plain", charset="utf-8")

    attach_path = data.get("attach_path") or ""
    if attach_path and os.path.isfile(attach_path):
        ctype, encoding = mimetypes.guess_type(attach_path)
        if ctype is None or encoding is not None:
            ctype = "application/octet-stream"
        maintype, subtype = ctype.split("/", 1)
        with open(attach_path, "rb") as af:
            msg.add_attachment(
                af.read(),
                maintype=maintype,
                subtype=subtype,
                filename=os.path.basename(attach_path),
            )

    with smtplib.SMTP(data["smtp_server"], int(data["smtp_port"]), timeout=30) as server:
        server.ehlo()
        server.starttls()
        server.ehlo()
        server.login(data["sender_email"], data["app_password"])
        server.send_message(msg)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
