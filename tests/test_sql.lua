local S = require "shadns.db.sql"
return {
   { "ddl tokens", function()
      T.eq(S.ddl("id {{PK}}, t {{TEXT}}{{ENGINE}}", "sqlite"), "id INTEGER PRIMARY KEY AUTOINCREMENT, t TEXT")
      T.ok(S.ddl("x {{KEYSTR}}{{ENGINE}}", "mysql"):find("VARCHAR%(191%) ENGINE=InnoDB"))
      T.ok(not pcall(S.ddl, "{{NOPE}}", "sqlite"))
   end },
   { "interpolate", function()
      local q = S.interpolate("SELECT * FROM t WHERE a=? AND b='?' AND c=? AND d=?", { n = 3, "x'y", 5, nil }, "sqlite")
      T.eq(q, "SELECT * FROM t WHERE a='x''y' AND b='?' AND c=5 AND d=NULL")
      T.eq(S.interpolate("v=?", { "a\\'b" }, "mysql"), "v='a\\\\\\'b'")
      T.eq(S.interpolate("v=?", { 1.5 }, "sqlite"), "v=1.5")
      T.eq(S.interpolate("v=?", { true }, "sqlite"), "v=1")
      T.ok(not pcall(S.interpolate, "a=? b=?", { 1 }, "sqlite"))
      T.ok(not pcall(S.interpolate, "a=?", { n = 2, 1, 2 }, "sqlite"))
   end },
   { "upsert", function()
      T.eq(S.upsert("sqlite", "s", { "k", "v" }, { "k" }, { "v" }),
         "INSERT INTO s(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v")
      T.eq(S.upsert("mysql", "s", { "k", "v" }, { "k" }, { "v" }),
         "INSERT INTO s(k,v) VALUES(?,?) ON DUPLICATE KEY UPDATE v=VALUES(v)")
      T.eq(S.upsert("mysql", "s", { "k" }, { "k" }, {}), "INSERT IGNORE INTO s(k) VALUES(?)")
   end },
}
