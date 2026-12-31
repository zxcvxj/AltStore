# AltStore Classic 2.3.5 — Personal Hotspot V3 (experimental)

Unofficial test branch based on classic commit bc46c15220672b0ea437326ce7f6b63b9fbe162c.
This is an independent implementation of local, authenticated Classic Lockdown
transport using AltStore's existing idevice C interface and RSD services.
Research reference: https://github.com/zhosix/ldprobe and AltStore issue #1917.
AltLoad 3.2.0 is an independent existing implementation; no AltLoad source,
branding or binary is reused here.

Default: original RP + LocalDevVPN. Already configured users can open Settings >
Remote AltServer, import a Classic Lockdown pairing file from their own computer,
then explicitly select Personal Hotspot (Experimental). The record is saved
in a separate non-synchronizing keychain entry. It is never sent to a server or
printed. The original RP record remains intact when selecting either mode.
Only addresses assigned to the phone's own Wi-Fi/hotspot interface are eligible.

First test: turn off other VPNs; switch off Wi-Fi and enable Personal Hotspot with
Allow Others to Join. Tap Test Hotspot Connection. This tests authenticated
Lockdown and RSD without changing apps or profiles or asking for an Apple ID.
Only after it succeeds, switch on the experimental mode and refresh one app.
Then verify profile expiry, and test with a third-party VPN separately.
Switch off the mode to return to the original transport.

A supported computer-generated Classic pairing file is required; RP-only files
will be rejected. File import is added to the already configured Remote AltServer
settings page; an initial Remote AltServer setup is still needed on fresh installs.
Existing certificates and app container data should be preserved by installing
with the same signing identity and bundle ID. Never revoke a certificate just to
try this build. No actual iOS device runtime testing has been done.

The GitHub Actions build produces a re-signable IPA; its ad-hoc signatures just
retain entitlements for the sideloading tool. No signing credentials or pairing
records belong in the repository.
