# Pre-Release Manual Smoke Checklist (~2 Minutes)

Automated E2E suites intentionally mock OS-native dialogs and physical hardware (`TestModePlatformIO`, `TestQrPayloadInjector`, loopback `127.0.0.1`). Before cutting a release (`dev -> master`), run this 2-minute real-device smoke check on standard release builds (without `AI_TEST_BRIDGE`).

## 1. Real Camera QR Scan (Android / iOS) — ~30s
- [ ] Start **LAN Sync** host on Windows so the pairing QR code is displayed.
- [ ] On a real Android or iOS device, open **LAN Sync** -> tap Scan QR (`lan_sync_scan_qr_button`).
- [ ] Confirm camera permission prompt appears cleanly on first run, live preview renders without distortion or crash, and scanning the Windows QR code populates host/port/pairing code immediately.

## 2. OS-Native File Picker & Share Sheet — ~45s
- [ ] **Windows**: Export `.xlsx` and verify Windows Save File dialog opens, saves to chosen folder, and the exported file opens in Excel / WPS cleanly. Export `.jmbak` and test picking it back in Restore.
- [ ] **Android / iOS**: Export `.xlsx` and verify the native OS share sheet opens with the workbook attached. Export `.jmbak` via share/SAF and verify the native file picker can select the `.jmbak` file for restore.

## 3. Real Cross-Device Wi-Fi LAN Sync (局域网同步) — ~45s
- [ ] Connect Windows and Android/iOS to the same local Wi-Fi subnet.
- [ ] Make one **On-Hand Quantity** adjustment on Windows and one **Style**/**SKU** creation on mobile.
- [ ] Pair via QR code (or 6-digit pairing code) and complete **LAN Sync**.
- [ ] Confirm both devices converge to identical **Styles**, **SKUs**, and **On-Hand Quantities**, and verify one-tap reconnect works on a second sync without re-scanning.
