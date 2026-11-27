<?lsp
local W = require "shadns.web"
local service = require "shadns.service"
local c = W.page(_ENV, { auth = true, title = "New organization" })
if not c then return end
if c.method == "POST" then
   local id, err = service.create_org(request:data("name"), c.user.id)
   if id then
      service.create_profile(id, "Default")
      W.redirect(c, "/app/?org=" .. id, "Organization created.")
   else W.redirect(c, "/app/org-new.lsp", nil, err) end
   return
end
W.header(c)
?>
<div class="narrow card"><h1>New organization</h1>
<?lsp if not c.org then ?><p class="sub">You are not a member of any organization yet. Create one to start.</p><?lsp end ?>
<form method="post"><?lsp=W.csrf(c)?><label for="name">Name</label><input id="name" type="text" name="name" required>
<div class="row" style="margin-top:16px"><button type="submit">Create</button></div></form></div>
<?lsp W.footer(c) ?>
