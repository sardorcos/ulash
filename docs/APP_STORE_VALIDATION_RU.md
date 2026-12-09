# Проверка Ulash перед App Store

Дата проверки: 7 декабря 2026 г. Репозиторий: `sardorcos/ulash`. База сравнения: `2567fdef96dc974ce611e1d75605e3295286847e` (`main`). Ревизия первичной проверки: `2e3ee4a1f938abaab5eb63b8375ee69d0f92cea1`. Версия в исходниках: `1.0.0+2`.

## Требования Apple

| Требование | Результат проверки |
|---|---|
| SDK для загрузки | Минимум Apple — Xcode 26 и SDK iOS/iPadOS 26. В Codemagic указан Xcode 27.2. Задание сборки без подписи проверяет SDK в готовом `Runner.app`. [Требования Apple](https://developer.apple.com/support/upcoming-requirements/requirement-20260428a/) |
| 2.1 и 2.3.3, полнота и материалы | В Review Notes описана проверка между двумя устройствами в одной сети. Для карточки предусмотрены снимки работы с передачей. Кадры первого запуска служат для сравнения до и после. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) · [Размеры кадров](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) |
| 2.5.5, IPv6-only | Реализованы двухстековый HTTPS и адреса IPv4/IPv6 из Bonjour, NSD и приглашений. Файловый обмен по IPv6 подтверждён автоматическими тестами. Проверка двух физических устройств в IPv6-only Wi‑Fi остаётся открытой. [IPv6-only networks](https://developer.apple.com/support/ipv6/) |
| 5.1, приватность | Локальное сопряжение и передача файлов, локальный журнал по запросу пользователя. В настройках есть ссылка на политику Ulash. Проверены локализованные строки камеры, локальной сети и фото, настройки Bonjour и декларация required reason API. Перед выпуском владелец сверяет форму App Privacy и ссылки карточки с обновлёнными [материалами](APP_STORE_METADATA.md). [App Privacy](https://developer.apple.com/app-store/app-privacy-details/) · [Privacy manifests](https://developer.apple.com/documentation/technotes/tn3183-adding-required-reason-api-entries-to-your-privacy-manifest) |
| 4.8 и 5.1.1(v), вход и аккаунты | Ulash подключает устройства через локальное сопряжение без пользовательских аккаунтов. По проверенным исходникам отдельный вход Apple и удаление аккаунта неприменимы. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) |
| 3.1.1, покупки | В исходниках нет встроенных покупок, подписок и платной разблокировки. Для карточки подготовлено описание бесплатного приложения. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) |
| Доступность | Проверены основные области касания от 44 pt, пять вкладок при тексте 200% и тёмной теме, а также сценарий обучения с уменьшением движения. Проверка VoiceOver, максимального системного размера на устройствах и фактического iPad share sheet остаётся в матрице приёмки. [Apple HIG](https://developer.apple.com/design/human-interface-guidelines/accessibility) |

## Сборка и проверки

- Flutter 3.50.1 / Dart 3.14.0, Linux. `scripts/verify.py` завершился успешно. Анализ ядра и приложения без замечаний. 90 тестов ядра и 65 тестов приложения прошли. Пропущен один опциональный генератор виджетных превью.
- Передача 256 МиБ по HTTPS с перезапуском получателя. Докачка с 4 718 592 байт, SHA‑256 совпали, временные файлы и резервы очищены после подтверждения передачи.
- Проверены синтаксис `codemagic.yaml` и shell-шагов, plist и строки разрешений на трёх языках, публичная доступность страниц политики и поддержки, лимиты полей карточки, включая 100 байт UTF-8 для ключевых слов. Выбор номера сборки проверен на предыдущем номере TestFlight, пустом ответе, неверном ответе и ошибке API.
- [GitHub Actions для PR](https://github.com/sardorcos/ulash/actions/runs/47753466723) и Linux-проверка в [запуске снимков](https://github.com/sardorcos/ulash/actions/runs/47751424273) прошли. Checkout и загрузка артефактов в Verify source обновлены до версий на Node.js 24.
- [Сборка iOS без подписи](https://github.com/sardorcos/ulash/actions/runs/47751424273/job/146405042051) прошла на Xcode 26.6. Получен `Runner.app` (23,2 МБ), SDK `iphoneos26.5`. В собранном приложении проверены `PrivacyInfo.xcprivacy` и номер сборки 2.

## IPv6-регрессия

- Для ревизии `5fd0766` локальная проверка Flutter/Dart прошла без замечаний. Прошли 90 тестов ядра и 68 тестов приложения, пропущен один генератор виджетных превью. Реальные контроллеры прошли сопряжение по тексту QR-приглашения, подтверждение и проверку SHA‑256 по IPv4, IPv6 и IPv4 на двухстековом HTTPS-слушателе.
- Проба `dart run bin/loopback_probe.dart --mib 8` в режимах по умолчанию, `--ipv6` и `--ipv6-link-local` прошла на Linux. Во всех трёх режимах докачка после перезапуска началась с 4 718 592 байт. SHA‑256 совпали, проверены согласие и финальная квитанция. Отдельная локальная проба link-local отклонила неверный SPKI до HTTP-запроса.
- Схема приглашений версии 1 сохранена. При наличии IPv4 первым остаётся предпочтительный IPv4. Для IPv6 link-local исходящий сокет определяет зону по интерфейсу на стороне подключения.
- [CI ревизии `8496e5b`](https://github.com/sardorcos/ulash/actions/runs/47759299144) прошёл. [Неподписанная iOS-сборка](https://github.com/sardorcos/ulash/actions/runs/47759293411/job/146429748547) прошла на Xcode 26.6 с SDK `iphoneos26.5`, проверены номер сборки 2 и `PrivacyInfo.xcprivacy`. В том же запуске iPhone 17 Pro Max в Simulator прошёл полный тест по `::1`: сопряжение из текста приглашения, подтверждение получателя, получение двух файлов и проверка SHA‑256.
- Для iOS Simulator использованы два контроллера в одном процессе с IPv6 loopback. Для проверки Bonjour/NSD между устройствами, системного доступа к локальной сети, QR-камеры и маршрутов IPv6-only Wi‑Fi нужна [физическая матрица](DEVICE_TEST_MATRIX.md#ipv6-only-lan).

## Скриншоты iOS Simulator

Первый экран обучения, английский язык, светлая тема. Приложение запущено в iOS Simulator 26.2 с Xcode 26.6 на обеих ревизиях. Сравнение использует `main` (`2567fde`) и изменённую ревизию (`65db600`). Исходники кадров с SHA‑256 находятся в [артефактах GitHub Actions](https://github.com/sardorcos/ulash/actions/runs/47753399841). Для копий PNG в PR удалён полностью непрозрачный альфа-канал. Размеры и значения RGB сохранены.

| Устройство | До | После |
|---|---|---|
| iPhone 17 Pro Max, 6,9″, 1320 × 2868 | [Снимок](app-store/screenshots/iphone-6-9-before.png) | [Снимок](app-store/screenshots/iphone-6-9-after.png) |
| iPad Pro 13″ (M5), 2064 × 2752 | [Снимок](app-store/screenshots/ipad-13-before.png) | [Снимок](app-store/screenshots/ipad-13-after.png) |

## TestFlight и выпуск

Текущая среда Linux без настроенного токена Codemagic. Панель Codemagic требует входа в существующий аккаунт. Поэтому в этом запуске не подтверждены доступ к `monetniy-mir-asc`, подпись IPA и загрузка новой сборки. В конфигурации сохранены `submit_to_testflight: false` и `submit_to_app_store: false`. Значение «Что нового» подготовлено в репозитории. Статус карточки можно проверить после входа в App Store Connect.

App Review и Beta App Review не запускались. Владелец подтверждает скриншоты, сведения App Store Connect, экспортные формальности и работу на физических устройствах перед отправкой. [Материалы карточки и «Что нового»](APP_STORE_METADATA.md) · [Матрица устройств](DEVICE_TEST_MATRIX.md) · [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
