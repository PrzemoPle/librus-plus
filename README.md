# Dzienniczek

Nieoficjalna aplikacja na iPhone'a (SwiftUI) dla rodziców, których dzieci chodzą do szkół
z dziennikiem **Librus Synergia**. Logujesz się raz, swoim Kontem LIBRUS, i widzisz
wszystkie dzieci połączone z tym kontem.

**Bez serwera pośredniczącego, bez reklam, bez telemetrii.** Aplikacja łączy się
wprost z `*.librus.pl`, a dane zostają na telefonie. Szczegóły:
[polityka prywatności](PRIVACY.md). Aplikacja **nie jest powiązana z firmą Librus**.

Projekt wyrósł z aplikacji [Librus Plus](https://github.com/WebMasterPL/librus-PP)
(WebMasterPL, licencja MIT). Plany i historia zmian: [ROADMAP.md](ROADMAP.md).

> **Wymaga Konta LIBRUS** (e-mail i hasło z [konto.librus.pl](https://konto.librus.pl),
> połączone z Synergią). Sam login szkolny (`1234567u`) nie zadziała. Bez konta można
> obejrzeć aplikację przyciskiem **„Zobacz przykładowe dane”** na ekranie logowania.

## Co potrafi

| Ekran | Źródło danych |
|---|---|
| **Pulpit** — wszystkie dzieci naraz: godziny, zmiany w planie, sprawdziany, a po lekcjach plan na następny dzień szkolny; niżej „Do przeczytania”, nowe oceny i najbliższe wpisy | pozostałe ekrany |
| **Plan** — tydzień, zastępstwa, odwołania, zmiany sali | `api.librus.pl/2.0/Timetables`, `Classrooms`, `Schools` |
| **Oceny** — średnie ważone, filtr semestru, symulator „co jeśli” | `…/Grades` |
| **Frekwencja** — procent i lista nieobecności, wg przedmiotów i semestrów | `…/Attendances` |
| **Terminarz** — sprawdziany i kartkówki, opcjonalnie w systemowym Kalendarzu | `…/HomeWorks` |
| **Ogłoszenia**, **Uwagi** | `…/SchoolNotices`, `…/Notes` |
| **Wiadomości** — odebrane i wysłane, załączniki, odpowiedzi, szkice; raz otwarte czytają się bez internetu | strona `synergia.librus.pl/wiadomosci`, pliki z `sandbox.librus.pl` |
| **Widżety** — plan dziecka wybranego w aplikacji albo wskazanego w ustawieniach widżetu; drugi działa też na ekranie blokady | dane z aplikacji |
| **Powiadomienia** — oceny, zmiany w planie, wiadomości; stuknięcie otwiera właściwe dziecko i ekran | odświeżanie w tle, kiedy pozwoli na nie iOS |

Pulpit pokazuje wszystkie dzieci razem. Na pozostałych ekranach dziecko zmienia się menu
w lewym górnym rogu, a na większości z nich także przesunięciem w bok. Każde ma osobne
dane, plakietki „nowe” i powiadomienia. Gdy Librus chwilowo nie odpowiada, na ekranie
zostają ostatnie pobrane dane z informacją, czego nie udało się odświeżyć.

## Problemy

- **Coś nie działa?** Ustawienia → **Diagnostyka połączenia** → *Uruchom test* →
  *Kopiuj raport*. Raport nie zawiera hasła ani tokenów.
- **Captcha przy logowaniu.** Zaloguj się raz w przeglądarce na `portal.librus.pl`,
  odczekaj chwilę i spróbuj ponownie w aplikacji.
- **„Portal nie zwrócił żadnego konta Synergia”.** Konto trzeba połączyć na
  `portal.librus.pl` (*Twoje konta*).
- **Pusty plan lekcji.** Sprawdź w Librusie, czy plan klasy jest opublikowany.

## Budowanie

Nie potrzeba Maca z Xcode, robi to GitHub Actions. Pliku `.xcodeproj` nie ma w repo,
tworzy go [XcodeGen](https://github.com/yonaskolb/XcodeGen) z `project.yml`. Runner:
`xcode-27` (Xcode 27.2, iOS 27 SDK).

| Workflow | Kiedy | Co robi |
|---|---|---|
| `build.yml` | push na `main`, ręcznie | testy z obrazami ekranów na przykładowych danych (artefakt `pictures`), niepodpisany build |
| `testflight.yml` | tag `v*`, ręcznie | podpisany build wysłany do TestFlight |
| `renew.yml` | co poniedziałek | odnawia build, zanim wygaśnie |

Ikonę rysuje `swift scripts/icon.swift Resources/Assets.xcassets/AppIcon.appiconset`.

```
Sources/
  App/        start, stan aplikacji, odświeżanie w tle
  Auth/       Keychain, logowanie przez portal, sesja (actor: token i odnawianie)
  Api/        adresy, błędy, jedna metoda na endpoint
  Models/     Raw/ (1:1 z JSON-em) i View/ (połączone)
  Store/      DataRepository (@Observable, jedno na dziecko), cache, średnie
  Messages/   skrzynka czytana ze strony Synergii
  Features/   ekrany
  Demo/       zmyślona szkoła do podglądu bez konta
  Shared/     dane i widoki wspólne dla aplikacji i widżetów
  Widget/     widżety
Tests/        testy uruchamiane w CI
```

## TestFlight: jednorazowa konfiguracja

Nazwa wyświetlana: **Dzienniczek**, bundle id `pl.plewinscy.dzienniczek`, Team
`94MSU24AZ7`. Podpisywanie konfigurujesz samodzielnie na Macu: klucz API i certyfikat
nie przechodzą przez nikogo poza Tobą i GitHubem.

1. **Klucz API.** [App Store Connect](https://appstoreconnect.apple.com) → *Użytkownicy
   i dostęp* → *Integracje* → *Klucze zespołu* → „+”. Nazwa `GitHub CI`, rola
   **Admin** (albo *App Manager* z zaznaczonym dostępem do certyfikatów). Pobierz
   plik `AuthKey_XXXXXXXXXX.p8` (Apple daje go tylko raz) i zapisz *Key ID* oraz
   *Issuer ID* z tej samej strony.
2. **Skrypt.** W Terminalu, w katalogu repo:
   ```bash
   python3 scripts/setup_signing.py --key ~/Downloads/AuthKey_XXXXXXXXXX.p8 --key-id XXXXXXXXXX --issuer-id <Issuer ID>
   ```
   Zakłada certyfikat *Apple Distribution*, App ID aplikacji i widżetu, włącza na nich
   App Groups, zatrzymuje się na jeden ręczny krok (założenie grupy
   `group.pl.plewinscy.dzienniczek` i przypisanie jej do obu App ID w portalu
   deweloperskim, bo API Apple tego nie umie), po Enterze zakłada oba profile App Store
   i wgrywa siedem sekretów do repo (`gh secret set`). Klucz i `.p12` zostają w
   `~/Library/Application Support/dzienniczek-signing/`. Gdy grupa jest już
   przypisana, `--no-pause` pomija czekanie.
3. **Rekord aplikacji** (raz, ręcznie): App Store Connect → *Moje aplikacje* → „+” →
   *Nowa aplikacja*: iOS, nazwa unikalna w App Store, język polski, Bundle ID
   `pl.plewinscy.dzienniczek`, SKU `dzienniczek`. Nic więcej nie wypełniaj.
4. **Build.** `git tag v1.0.0 && git push origin v1.0.0`. Po 10–15 min build jest
   w App Store Connect → *TestFlight*; przetwarzanie trwa kolejne kilka minut.
5. **Testerzy.** *TestFlight* → *Testy wewnętrzne* → „+” → grupa „Rodzina”. Drugą osobę
   najpierw zaproś w *Użytkownicy i dostęp* → „+” (rola *Developer* wystarczy), a gdy
   przyjmie zaproszenie, dodaj ją do grupy. Na telefonach: aplikacja **TestFlight**
   z App Store → zaproszenie z maila → *Zainstaluj*. Testy wewnętrzne nie przechodzą
   przez Beta App Review.
6. **Odnawianie.** Build TestFlight wygasa po 90 dniach. Po 60 dniach `renew.yml` sam
   wysyła najnowszy tag jeszcze raz (ta sama wersja, nowy numer buildu). Ręcznie:
   *Actions* → *renew* → *Run workflow* z zaznaczonym „Odnów teraz” albo nowy tag. Gdy
   odnowienie się nie uda, GitHub wyśle maila; najczęstsze powody to nowa umowa do
   zaakceptowania na koncie Apple Developer albo certyfikat i profile po terminie
   (ważne rok, wtedy ponownie `scripts/setup_signing.py`).

## Uwaga prawna

Nieoficjalny klient. Odtwarza API aplikacji mobilnej Librus (te same stałe klienta
OAuth, których używają inne projekty open source, m.in. szkolny.eu). Wyłącznie do użytku
własnego i edukacyjnego, z własnym kontem, **na własną odpowiedzialność**. Nie jest
powiązany z firmą Librus sp. z o.o. ani przez nią wspierany. „Librus” i „Synergia” to
znaki towarowe ich właścicieli. Autorzy nie ponoszą odpowiedzialności za ewentualne
skutki użycia.

## Licencja

[MIT](LICENSE). Prawa do kodu wyjściowego: WebMasterPL i współautorzy.
