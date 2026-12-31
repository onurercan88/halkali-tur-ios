# halkali-tur-ios

HALKALI TUR adlı oyunun iPhone derlemesi. Burada yalnızca derleme betikleri vardır. Oyunun kendisi açık kaynak değildir: "release"
olarak yüklenen paketler (`xcode.enc`) ve günlükler (`logs.enc`) şifrelidir.

`iOS` iş akışı elle başlatılır ve paketi GitHub'ın Mac'inde derler:

- **check**: yalnızca derler. Apple hesabı gerekmez.
- **simulate**: oyunu Mac'teki sanal iPhone'da kendi kendine sürdürür, görüntüleri şifreli günlüğe koyar. Apple hesabı gerekmez.
- **testflight**: derler, imzalar, App Store Connect'e yollar. `test-` ile başlayan paketler "yalnızca iç test" olarak gider.
  Gereken sırlar: `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `TEAM_ID`, `BUNDLE_ID`.

Oyundaki harita verisi: © OpenStreetMap katkıda bulunanlar, [ODbL](https://www.openstreetmap.org/copyright).
