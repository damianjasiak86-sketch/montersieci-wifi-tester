# MonterSieci: WiFi Tester

Mobilna aplikacja dla monterów: pomiar sieci WiFi u klienta z samego telefonu.
Etap 1 MVP (2026-12-20): szkielet, nawigacja Start / Pomiar / Urządzenia /
Sprzęt / Raport, ekran Start z prawdziwymi danymi bieżącej sieci i kartą
szczegółów oceny wstępnej. Pozostałe zakładki są uczciwymi placeholderami
etapów 2-4.

## Uruchomienie (maszyna Mario, Linux)

Narzędzia leżą w `~/workspace/tools/` (Flutter, JDK 17, Android SDK
command-line tools), żeby przetrwały restart VM:

```bash
export PATH=$HOME/workspace/tools/flutter/bin:$HOME/workspace/tools/jdk17/bin:$PATH
export JAVA_HOME=$HOME/workspace/tools/jdk17
export ANDROID_HOME=$HOME/workspace/tools/android-sdk
cd ~/workspace/goals/aplikacja-wifi-na-ios-i-androida/app
flutter analyze
flutter test
flutter build apk --debug   # wymaga pakietów Android SDK, patrz notatka etapu 1
```

iOS buduje się tylko na Macu z Xcode (podpis, TestFlight/App Store wymaga
konta Apple Developer). Kod iOS jest kompletny: SSID/BSSID przez
NEHotspotNetwork, adres IP z en0, DNS z resolv.conf; RSSI/kanał/generacja/
brama są na iOS niedostępne i aplikacja pokazuje to wprost.
