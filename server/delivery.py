"""The only production code that talks to SMTP. Accept no user-provided headers or links."""

from email.message import EmailMessage
import json
import os
from pathlib import Path
import smtplib
import ssl


class Mailer:
    def __init__(self):
        # systemd provides only the outgoing mail credential to this service.
        item = Path(os.environ["CREDENTIALS_DIRECTORY"]) / "mail.json"
        config = json.loads(item.read_text(encoding="utf-8"))
        self._sender = config["address"]
        self._secret = config["password"]
        if not self._sender or not self._secret:
            raise RuntimeError("Mail configuration missing")

    def _connect(self):
        return smtplib.SMTP_SSL("smtp.163.com", 465, timeout=10, context=ssl.create_default_context())

    def check(self):
        """A deployment can verify SMTP authentication without delivering an email."""
        with self._connect() as smtp:
            smtp.login(self._sender, self._secret)
            if smtp.noop()[0] != 250:
                raise RuntimeError("SMTP not available")

    def __call__(self, address, pin, purpose, lang):
        msg = build_message(address, pin, purpose, lang)
        msg["From"] = self._sender
        with self._connect() as smtp:
            smtp.login(self._sender, self._secret)
            smtp.send_message(msg)


def build_message(address, pin, purpose, lang):
    if purpose not in ("bind", "reset") or not pin.isascii() or not pin.isdigit() or len(pin) != 6:
        raise ValueError("Invalid code purpose")
    if lang == "en":
        title = "Link your email" if purpose == "bind" else "Reset your password"
        intro = "Enter this code in Railweft. It expires in 5 minutes and can be used once."
        caution = "Never share this code. If you did not request it, ignore this email."
    else:
        title = "绑定邮箱" if purpose == "bind" else "重置密码"
        intro = "请在《织轨》内输入此验证码。5 分钟内有效，只能使用一次。"
        caution = "请勿把验证码告诉任何人。如果并非你本人操作，请忽略本邮件。"
    msg = EmailMessage()
    msg["To"] = address
    msg["Subject"] = "织轨 Railweft · " + title
    msg.set_content(f"{title}\n\n{pin}\n\n{intro}\n{caution}")
    msg.add_alternative(f"""<div style="padding:24px;background:#f9ecd6;font-family:sans-serif;color:#0b303b">
    <div style="max-width:464px;margin:auto;background:#fffdf5;border-radius:16px;overflow:hidden">
    <div style="padding:22px 26px;background:#0b303b;color:#63e3c5;letter-spacing:3px;font-weight:bold">
    织轨 &nbsp; RAILWEFT</div><div style="padding:24px 26px"><strong style="font-size:23px">{title}</strong>
    <p style="line-height:1.6">{intro}</p>
    <p style="text-align:center;color:#006c64;font-size:34px;letter-spacing:6px"><b>{pin}</b></p>
    <p style="border-top:2px dashed #c6d6cf;padding-top:18px;color:#50696d;line-height:1.6">{caution}</p>
    </div></div></div>""", subtype="html")
    return msg
