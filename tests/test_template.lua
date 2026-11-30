local tpl = require "shadns.template"
local templates = require "shadns.mail.templates"
return {
   { "render vars/escape/loops", function()
      T.eq(tpl.render("Hi {{name}}!", { name = "<b>" }, true), "Hi &lt;b&gt;!")
      T.eq(tpl.render("Hi {{{name}}}!", { name = "<b>" }, true), "Hi <b>!")
      T.eq(tpl.render("{{#xs}}[{{n}}:{{p}}]{{/xs}}", { p = "P", xs = { { n = 1 }, { n = 2 } } }), "[1:P][2:P]")
      T.eq(tpl.render("{{a.b}}", { a = { b = "deep" } }), "deep")
      T.eq(tpl.render("{{missing}}x", {}), "x")
      T.eq(tpl.render("{{#on}}yes {{n}}{{/on}}", { on = true, n = 1 }), "yes 1")
      T.eq(tpl.render("{{#on}}yes{{/on}}", { on = false }), "")
      T.eq(tpl.render("{{^on}}no{{/on}}", { on = false }), "no")
      T.eq(tpl.render("{{^on}}no{{/on}}", { on = true }), "")
      T.eq(tpl.render("{{^xs}}empty{{/xs}}", { xs = {} }), "empty")
   end },
   { "all mail templates render", function()
      for name, t in pairs(templates) do
         if type(t) == "table" then
            T.ok(#tpl.render(t.subject, { product = "P" }) > 0, name)
            tpl.render(t.text, {})
         end
      end
   end },
}
