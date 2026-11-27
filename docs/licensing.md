# Licensing

* **ShaDNS:** the project's own license has not been chosen yet. Add a
  `LICENSE` file before the first public release.
* **Mako Server / Barracuda App Server:** GPLv2
  ([BAS on GitHub](https://github.com/RealTimeLogic/BAS)). Release packages
  bundle a Mako binary built from these sources. The exact source commits are
  in `/usr/lib/shadns/MAKO_SOURCE.txt` and the license text is in
  `LICENSE.BAS`, which satisfies the GPL's source-availability requirement.
  ShaDNS runs as a separate application (Lua scripts) loaded by that server.
* **IPFire DBL category data:** [CC BY-SA 4.0](https://www.ipfire.org/dbl).
  Lists are downloaded at runtime and never redistributed in packages. The
  portal footer shows the attribution.
* **htmx** (vendored in `www/assets/vendor`): BSD 0-Clause.
* **Public Suffix List** (downloaded at runtime): MPL 2.0.
