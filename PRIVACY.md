# Polityka prywatności aplikacji Dzienniczek

Ostatnia aktualizacja: 26 grudnia 2026

Dzienniczek to nieoficjalna, prywatna aplikacja dla rodziców, która pokazuje dane
z dziennika elektronicznego Librus Synergia: plan lekcji, oceny, frekwencję,
ogłoszenia i wiadomości. Aplikacja nie jest powiązana z firmą Librus sp. z o.o.

## Jakie dane przetwarza aplikacja

- **Dane logowania** do Konta LIBRUS (e-mail i hasło) oraz tokeny sesji. Są
  zapisane wyłącznie w Keychainie Twojego telefonu, zaszyfrowane przez iOS, i nie
  są kopiowane do iCloud ani do żadnego serwera autora aplikacji.
- **Dane z dziennika** (plan lekcji, oceny, frekwencja, ogłoszenia, wiadomości,
  imiona i nazwiska nauczycieli, nazwa szkoły). Są pobierane bezpośrednio z
  serwerów `*.librus.pl` i przechowywane w pamięci podręcznej na telefonie, żeby
  aplikacja działała także bez sieci. Wylogowanie usuwa pamięć podręczną.
- **Wiadomości, które otworzysz.** Na telefonie zostają treści otwartych
  wiadomości, pobrane załączniki i szkice niewysłanych odpowiedzi. Załącznik jest
  pobierany dopiero wtedy, gdy go stukniesz. Wylogowanie usuwa to wszystko.
- **Widżety.** Dostają z aplikacji imiona dzieci i plan lekcji na najbliższe dni.
  Te dane też zostają na telefonie. Widżet na ekranie blokady widać bez
  odblokowania telefonu; dodajesz go samodzielnie i możesz go w każdej chwili usunąć.
- **Ustawienia** (motyw, kolory przedmiotów, układ zakładek, powiadomienia).
  Tylko na telefonie.
- **Kalendarz** — wyłącznie po włączeniu opcji „Dodawaj wpisy do Kalendarza”.
  Aplikacja tworzy wtedy własny kalendarz i zapisuje w nim wpisy z terminarza;
  Twoich pozostałych wydarzeń nie czyta ani nie zmienia.

## Przykładowe dane

Przycisk „Zobacz przykładowe dane” na ekranie logowania pokazuje aplikację na
zmyślonej szkole. Podgląd nie łączy się z internetem, nie potrzebuje konta i znika
po zamknięciu. Wysłane w nim wiadomości nigdzie nie trafiają.

## Dokąd trafiają dane

Aplikacja łączy się wyłącznie z serwerami Librus (`portal.librus.pl`,
`api.librus.pl`, `synergia.librus.pl`, a po załączniki `sandbox.librus.pl`)
i tylko po to, żeby pobrać Twoje dane lub wysłać napisaną przez Ciebie wiadomość.
Nie ma serwera pośredniczącego, analityki, reklam ani zewnętrznych bibliotek
śledzących. Autor aplikacji nie ma dostępu do Twoich danych.

Linki, numery telefonów i adresy w wiadomościach i ogłoszeniach rozpoznaje sam
telefon. Dopiero gdy któryś stukniesz, otwiera się odpowiednia aplikacja
(przeglądarka, Poczta, Telefon albo Mapy Apple) i dostaje ten link, numer lub adres.

## Powiadomienia

Powiadomienia o nowych ocenach, zmianach w planie i wiadomościach są lokalne,
generowane na telefonie po odświeżeniu danych. Nie ma powiadomień push z
zewnętrznego serwera.

## TestFlight

Podczas testów przez TestFlight Apple może zbierać dane o awariach i
statystyki użycia zgodnie z własną polityką prywatności TestFlight. Aplikacja
sama nie wysyła takich danych.

## Usunięcie danych

Wyloguj się w Ustawieniach aplikacji (usuwa dane logowania i pamięć
podręczną) albo odinstaluj aplikację. Kalendarz „Dzienniczek” usuwasz
osobnym przyciskiem w Ustawieniach lub w aplikacji Kalendarz.

## Kontakt

Przemysław Plewiński, przemyslaw@plewinski.pl

Kod źródłowy aplikacji jest publiczny: https://github.com/PrzemoPle/librus-plus
