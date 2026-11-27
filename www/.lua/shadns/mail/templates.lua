-- Email templates. {{var}} is escaped in HTML bodies; {{{var}}} is raw.
local M = {}

M.layout_html = [[<!doctype html><html><body style="margin:0;background:#f4f5f7;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;color:#1f2430">
<table width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
<table width="560" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:10px;border:1px solid #e3e6ea">
<tr><td style="padding:24px 28px;border-bottom:1px solid #eef0f3;font-weight:700;font-size:18px">{{product}}</td></tr>
<tr><td style="padding:24px 28px;font-size:15px;line-height:1.55">{{{body}}}</td></tr>
<tr><td style="padding:16px 28px;color:#7a8190;font-size:12px;border-top:1px solid #eef0f3">Sent by {{product}} · {{base_url}}</td></tr>
</table></td></tr></table></body></html>]]

local function button(url_var, label)
   return '<p style="margin:24px 0"><a href="{{' .. url_var .. '}}" style="background:#2563eb;color:#fff;text-decoration:none;padding:11px 18px;border-radius:7px;display:inline-block">' .. label .. '</a></p>'
end

M.reset = {
   subject = "Reset your {{product}} password",
   text = "Someone requested a password reset for your {{product}} account.\n\nReset it here (valid for 1 hour):\n{{url}}\n\nIf this wasn't you, ignore this email.\n",
   html = "<p>Someone requested a password reset for your account.</p>" .. button("url", "Reset password")
      .. "<p style='color:#7a8190;font-size:13px'>This link is valid for 1 hour. If this wasn't you, you can ignore this email.</p>",
}

M.verify = {
   subject = "Confirm your email for {{product}}",
   text = "Welcome to {{product}}!\n\nConfirm your email address:\n{{url}}\n",
   html = "<p>Welcome to {{product}}! Please confirm your email address.</p>" .. button("url", "Confirm email"),
}

M.invite = {
   subject = "{{inviter}} invited you to {{org}} on {{product}}",
   text = "{{inviter}} invited you to join {{org}} as {{role}}.\n\nAccept the invitation (valid 7 days):\n{{url}}\n",
   html = "<p><strong>{{inviter}}</strong> invited you to join <strong>{{org}}</strong> as <em>{{role}}</em>.</p>"
      .. button("url", "Accept invitation"),
}

M.report = {
   subject = "{{product}} {{period}} report for {{org}}",
   text = [[{{period}} DNS report for {{org}} ({{range}})

{{#profiles}}Profile {{name}}: {{total}} queries, {{blocked}} blocked ({{pct}}%)
{{/profiles}}
Top blocked categories:
{{#cats}}  {{name}}: {{count}}
{{/cats}}
Manage: {{base_url}}/app/
]],
   html = [[<p>{{period}} DNS report for <strong>{{org}}</strong> ({{range}}).</p>
<table width="100%" cellpadding="6" style="border-collapse:collapse;font-size:14px">
<tr style="background:#f4f5f7"><th align="left">Profile</th><th align="right">Queries</th><th align="right">Blocked</th></tr>
{{#profiles}}<tr><td>{{name}}</td><td align="right">{{total}}</td><td align="right">{{blocked}} ({{pct}}%)</td></tr>{{/profiles}}
</table>
<p style="margin-top:18px"><strong>Top blocked categories</strong></p>
<ul>{{#cats}}<li>{{name}}: {{count}}</li>{{/cats}}</ul>]] .. button("dashboard", "Open dashboard"),
}

M.cert_expiry = {
   subject = "{{product}}: certificate for {{name}} expires {{when}}",
   text = "The TLS certificate for {{name}} expires {{when}} and could not be renewed automatically.\nLast error: {{error}}\n",
   html = "<p>The TLS certificate for <strong>{{name}}</strong> expires {{when}} and could not be renewed automatically.</p><p>Last error: <code>{{error}}</code></p>",
}

M.test = {
   subject = "{{product}} test email",
   text = "This is a test email from {{product}}. Mail delivery works.\n",
   html = "<p>This is a test email from {{product}}. Mail delivery works. ✅</p>",
}

return M
