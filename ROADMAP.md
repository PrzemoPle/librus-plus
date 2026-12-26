# Roadmapa Dzienniczka

Uzgodniony backlog usprawnień. Robimy od góry; punkt skreślamy, gdy trafi do TestFlight.

Punkty 1–4 są w TestFlight od buildu 1.1.0 (1005), punkt 5 od 1.2.0 (1007), 15.09.2026.

## Kolejność

1. ~~**Data i pozycja świeżej wiadomości**~~ — zrobione 15.09.2026, błąd. Parser brał datę z piątej komórki wiersza; wiersz nowej wiadomości ma dodatkową komórkę, więc data nie parsowała się i wiadomość spadała na dół. Parser szuka teraz komórki z datą, przyjmuje też `15.09.2026 07:45`, a wiadomość bez daty ląduje na górze. W Diagnostyce jest przycisk „Kopiuj surowy HTML skrzynki” na wypadek kolejnego układu.
2. ~~**Jasny / ciemny / systemowy**~~ — zrobione 15.09.2026; przełącznik w Ustawieniach, `preferredColorScheme` na korzeniu aplikacji, wybór w `AppStorage`. Mała zmiana.
3. ~~**Kolory przedmiotów**~~ — zrobione 15.09.2026; opcjonalne: domyślnie nic się nie zmienia, kolor ma tylko przedmiot, któremu użytkownik go nadał. Ekran w Ustawieniach z listą przedmiotów (z planu i ocen) i paletą kilkunastu kolorów. Kolor widoczny w planie (pasek przy lekcji), na pulpicie i w ocenach. Zapis lokalny, wspólny dla obojga dzieci po nazwie przedmiotu. Średnia zmiana.
4. ~~**Własny układ zakładek**~~ — zrobione 15.09.2026; Ustawienia → Wygląd → Zakładki: wybór trzech ekranów między Pulpitem a Więcej (np. Terminarz zamiast Frekwencji); reszta zostaje w „Więcej”. Zapis lokalny, per telefon. Średnia zmiana. Przeciąganie ikon palcem jak na ekranie głównym iOS nie jest dostępne dla pasków zakładek na iPhonie, stąd lista wyboru.
5. ~~**Widżety**~~ — w TestFlight 15.09.2026 (1.2.0). Kod: cel `MojLibrusWidget` w `project.yml` (bundle id `pl.plewinscy.dzienniczek.widget`, grupa `group.pl.plewinscy.dzienniczek`), widżet planu (mały, średni, duży) z imieniem wybranego dziecka w nagłówku, workflow podpisuje dwa cele dwoma profilami, skrypt rejestruje App ID widżetu i włącza App Groups. Grupa App Group założona i przypisana ręcznie w portalu (API tego nie umie); profile odnowione skryptem z `--no-pause`. Wybór dziecka per widżet (konfiguracja w edycji widżetu) — później, na razie widżet pokazuje dziecko wybrane w aplikacji.
6. **Otwarte testy** — publiczny link TestFlight dla innych rodziców z klasy. Wymaga Beta App Review pierwszego buildu (zwykle 1–2 dni) i uzupełnienia opisu testów. Ryzyko: Apple może dopytać o nieoficjalnego klienta Librusa i użycie nazwy „Librus” w opisie. To proces w App Store Connect, nie kod; robimy na końcu, gdy reszta będzie stabilna.

## Runda 2 — spostrzeżenia z 18.09.2026 (w TestFlight od 1.3.0)

7. ~~**Data na Pulpicie**~~ — w prawym górnym rogu, obok przełącznika dziecka: „piątek, 18 wrz”. Odświeża się sama o północy. Ucinanie daty poprawione w 1.3.1.
8. ~~**Karta „Plan na dziś” jest przyciskiem**~~ — przenosi do zakładki Plan na bieżący tydzień (w weekend na następny). Gdy Plan nie jest w pasku zakładek, otwiera się jako ekran z Pulpitu.
9. ~~**Karta „Najbliższy wpis w terminarzu” jest przyciskiem**~~ — przenosi do Terminarza, przewija do tego wpisu i podświetla go na dwie sekundy.
10. ~~**Przesuwanie między dziećmi**~~ — poziome przesunięcie po treści ekranu pokazuje następne lub poprzednie dziecko, z przesunięciem ekranu w stronę gestu. Działa na Pulpicie, w Planie (na liście lekcji; nagłówek tygodnia nadal przewija tygodnie), Ocenach, Frekwencji, Terminarzu i Uwagach. Wiadomości i Ogłoszenia są wyłączone, bo ich wiersze mają własny gest przesunięcia. Oglądany tydzień planu zostaje ten sam po zmianie dziecka.

## Runda 3 — po przeglądzie z 25.12.2026

Kolejność ustalona 25.12.2026. Robimy wersja po wersji; każda trafia do TestFlight osobno.

### 1.3.3 — aplikacja nie może pokazywać nieprawdy (w TestFlight od 25.12.2026, build 1012)

11. ~~**Plan zawsze świeży**~~ — pobierany przy starcie, po zmianie dziecka i przy wejściu w Plan. Dopóki plan nie jest sprawdzony, Pulpit pisze „Sprawdzam plan”, a nie „Dziś nie ma lekcji”.
12. ~~**Dwie lekcje o tej samej godzinie**~~ — obie widoczne z właściwą nazwą (np. Religia i Etyka).
13. ~~**Wiadomości od startu**~~ — skrzynka pobierana przy uruchomieniu; „Brak wiadomości” dopiero po sprawdzeniu.
14. ~~**Awarie Librusa nie psują danych i nie są ukrywane**~~ — nazwy przedmiotów i wagi ocen zapisane na telefonie, komunikat, czego nie udało się odświeżyć.
15. ~~**Zapis danych po wylogowaniu i ponownym zalogowaniu.**~~
16. ~~**Plakietka „NOWE”**~~ znika po otwarciu ocen, a nie po wysłaniu powiadomienia.
17. ~~**Powiadomienie o zmianie sali.**~~
18. ~~**Hasło tylko wtedy, gdy trzeba**~~ — błąd sieci nie uruchamia pełnego logowania; limit czasu na odpowiedź Librusa.
19. ~~**Drobne**~~ — ekran logowania przewija się na małym telefonie, „sala gimn.” bez podwójnego słowa, stała kolejność przedmiotów we Frekwencji.
20. ~~**Odwołane lekcje i zastępstwa na Pulpicie**~~, wszystkie pozostałe lekcje zamiast czterech.
21. ~~**Czytelność**~~ — ciemniejsze tła ocen w jasnym motywie, ciemne cyfry w ciemnym; liczby po polsku („3,57”, „waga 5”).

### 1.4.0 — Pulpit rodzinny (w TestFlight od 25.12.2026, build 1013)

22. ~~**Oboje dzieci na jednym ekranie**~~ — godziny, pierwsza lekcja i zmiany. Na samym Pulpicie nie ma już przełącznika ani przesuwania między dziećmi, bo widać oboje; na pozostałych ekranach bez zmian.
23. ~~**Po lekcjach i w weekend plan na następny dzień szkolny**~~, ze sprawdzianami z Terminarza przy właściwej lekcji.
24. ~~**„Do przeczytania”**~~ — nieprzeczytane wiadomości i ogłoszenia z tytułami, nad ocenami. To samo ogłoszenie wysłane do obojga dzieci to jeden wiersz.
25. ~~**Wiadomości w dolnym pasku**~~ dla nowych użytkowników; dotychczasowi zachowują swój układ.

### 1.5.0 — wiadomości (w TestFlight od 26.12.2026, build 1014)

26. ~~**Załączniki**~~ — lista pod treścią, pobranie po stuknięciu, podgląd w aplikacji. Budowa strony wzięta z projektów open source, do potwierdzenia na prawdziwym koncie; gdy aplikacja nie rozpozna załącznika, mówi o tym i odsyła na stronę Librusa.
27. ~~**Pisanie odpowiedzi**~~ — szkic zapisuje się sam, po „Anuluj” pytanie, czy go zachować; oryginał pod polem tekstu.
28. ~~**Czytanie**~~ — linki, telefony i adresy do stuknięcia (także w ogłoszeniach), „Spróbuj ponownie” przy nieudanej treści, raz otwarte wiadomości bez internetu, „Pokaż starsze” (dalsze strony też do potwierdzenia na prawdziwym koncie).
29. ~~**Stuknięcie w powiadomienie**~~ otwiera właściwe dziecko i ekran, a przy jednej nowej wiadomości od razu ją.

### 1.6.0 — czytelność (w TestFlight od 26.12.2026, build 1015)

30. ~~**Czytelność, część druga**~~:
    - ~~**Szarość i wielkość tekstu**~~ — daty, nauczyciele i sale ciemniejsze (kontrast co najmniej 4,5) i o stopień większe na wszystkich ekranach.
    - ~~**Plan**~~ — zastępstwo w dwóch liniach: co się dzieje i co było w planie („było: Historia, Ewa Kamińska”), zmiana sali słowami.
    - ~~**Terminarz**~~ — „Dziś”, „Jutro” i „Wczoraj” przy dniach.
    - ~~**Frekwencja**~~ — słowa i ikony zamiast „nb/u/sp”, usprawiedliwione nie wyglądają jak ostrzeżenie, liczba nieobecności zgodna z listą; spóźnienia liczą się tylko do procentu. Długa lista rysuje się przy przewijaniu.
    - ~~**Oceny**~~ — przycisk „Symulator” zamiast „f(x)”.
    - ~~**Duża czcionka systemowa i VoiceOver**~~ — układ się przestawia zamiast ucinać; wiersze mają pełne opisy. VoiceOver do sprawdzenia na telefonie.

### 1.7.0 — technika (w TestFlight od 26.12.2026, build 1016)

31. ~~**Technika**~~:
    - ~~**Przykładowe dane**~~ — „Zobacz przykładowe dane” na ekranie logowania: dwoje wymyślonych dzieci, bez konta i bez połączenia z Librusem.
    - ~~**Widżet**~~ — „Plan wybranego dziecka”, także na ekran blokady, odświeżany w tle; stuknięcie otwiera plan tego dziecka. Dotychczasowy widżet działa dalej, nowy trzeba dodać ręcznie z galerii. Do sprawdzenia na telefonie.
    - ~~**Testy**~~ — pobieranie, zapis i ekrany: każdy ma po chwili przestać używać procesora i zostawia obraz na przykładowych danych.
    - ~~**Porządki**~~ — własna ikona, plik prywatności Apple, raport diagnostyczny bez śladu tokenu, karta średniej w Ocenach.

## Utrzymanie (18.12.2026)

- **Xcode 27.** Buildy powstają na runnerze `xcode-27` (Xcode 27.2, iOS 27 SDK). Apple od kwietnia 2027 nie przyjmuje buildów ze starszego SDK (ostrzeżenie ITMS-90725 przy buildzie 1010).
- **Automatyczne odnawianie.** Build TestFlight żyje 90 dni; `renew.yml` co poniedziałek sprawdza wiek ostatniego buildu i po 60 dniach wysyła najnowszy tag ponownie. Pierwszy build wygasł 17.12.2026, bo nikt nie pilnował daty.

## Ustalenia

- Kontakt w Ustawieniach i adres do opinii z TestFlight: przemyslaw@plewinski.pl.
- Jeśli Beta App Review odrzuci otwarte testy, plan B: rodzice jako testerzy wewnętrzni (użytkownicy App Store Connect z rolą Customer Support ograniczoną do tej aplikacji, do 100 osób, bez przeglądu Apple).

## Poza listą, do rozważenia

- Powiadomienia push zamiast odświeżania w tle (wymaga serwera, więc raczej nie).
