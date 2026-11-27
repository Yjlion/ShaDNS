# Email

Configured under **Admin → Email**. Mail is queued in the database and sent by
a background worker, which retries with exponential backoff for up to 8
attempts.

| Provider | Settings |
|---|---|
| SMTP | host, port, security (`starttls` on 587, `tls` on 465, `none`), username, password |
| Amazon SES | region, access key ID, secret access key (SES v2 API, SigV4) |
| SendGrid | API key |
| Mailgun | API key, domain, region (`us` / `eu`) |
| Postmark | server token, optional message stream |
| Log | development only: writes messages to the server log |

Messages sent: email confirmation, password reset (1-hour link), organization
invitations (7 days), weekly reports (Mondays, to owners and admins, opt-out
per organization) and certificate-expiry warnings. Use **Send test email**
to check delivery.
