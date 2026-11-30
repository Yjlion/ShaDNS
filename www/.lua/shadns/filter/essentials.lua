-- Domains an allowlist-only profile resolves when "essentials" is on, so
-- devices don't report "no internet", keep the right time, can check
-- certificates and receive OS updates. Suffix-matched (covers subdomains).
-- Keep this list short: anything here bypasses an allowlist-only profile.
local M = {}

M.list = {
   -- Connectivity and captive-portal checks
   "connectivitycheck.gstatic.com", "connectivitycheck.android.com", "clients3.google.com",
   "captive.apple.com", "msftconnecttest.com", "msftncsi.com",
   "detectportal.firefox.com", "nmcheck.gnome.org", "network-test.debian.org",
   -- Time
   "time.apple.com", "time.windows.com", "time.google.com", "pool.ntp.org",
   -- Certificate status (OCSP / CRL)
   "ocsp.apple.com", "ocsp.digicert.com", "crl3.digicert.com", "crl4.digicert.com",
   "lencr.org", "pki.goog", "ocsp.sectigo.com", "ocsp.globalsign.com",
   -- OS and update services
   "windowsupdate.com", "update.microsoft.com", "mesu.apple.com", "gs.apple.com",
   "android.googleapis.com",
}

M.set = {}
for _, d in ipairs(M.list) do M.set[d] = true end

return M
