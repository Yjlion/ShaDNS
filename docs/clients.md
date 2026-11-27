# Client setup

Every profile page has a **Setup** tab with its exact URLs. The forms are:

* `https://dns.example.com/dns-query/<profile-id>` (works with any certificate)
* `https://<profile-id>.dns.example.com/dns-query` (needs subdomain profiles and a wildcard certificate)
* `https://dns.example.com/dns-query` (open domains only: the default policy)

## Browsers

* **Firefox:** Settings → Privacy & Security → DNS over HTTPS → *Max Protection* → *Custom*.
* **Chrome / Edge / Brave:** Settings → Privacy and security → Security → *Use secure DNS* → *Custom*.

## Apple (iOS, iPadOS, macOS)

Download the `.mobileconfig` from the profile's Setup tab and install it
(Settings → General → VPN & Device Management on iOS).

## Windows 11

```powershell
Add-DnsClientDohServerAddress -ServerAddress <server-ip> -DohTemplate https://dns.example.com/dns-query/<id> -AllowFallbackToUdp $false -AutoUpgrade $true
```
Then set the adapter's DNS server to `<server-ip>` with *Encrypted only*.

## Android

Android's *Private DNS* setting uses DNS-over-TLS, which ShaDNS does not
provide. Use a browser's secure DNS setting or a DoH client app such as
Intra or Nebulo.

## Testing

```sh
curl -s -H 'accept: application/dns-json' 'https://dns.example.com/dns-query/<id>?name=example.com&type=A'
kdig @dns.example.com +https=/dns-query/<id> example.com
```
Blocked answers carry an Extended DNS Error (code 15, *Blocked*) with the reason.
