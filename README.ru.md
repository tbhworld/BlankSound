![BlankSound](screenshots/banner.svg)

<p align="center"><b>Управление наушниками Sony 1000X и обработка звука на компьютере</b></p>
<p align="center"><a href="README.md">English</a> · <a href="https://github.com/tbhworld/BlankSound/releases/tag/v0.2">О релизе</a> · <a href="macos/README.md">Руководство для Mac</a> · <a href="https://github.com/tbhworld/BlankSound/issues">Сообщить об ошибке</a></p>

## Скачать BlankSound 0.2

<p align="center">macOS 15+ на Apple Silicon · Экспериментальные сборки для Windows и Linux</p>

<p align="center">
  <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.2/BlankSound-0.2-macos-arm64.zip"><img width="32%" src="screenshots/download-macos.svg" alt="Скачать BlankSound · macOS · ARM64 · ZIP"/></a>
  <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.2/BlankSound-0.2-windows-x64.zip"><img width="32%" src="screenshots/download-windows.svg" alt="Скачать BlankSound · Windows · x64 · ZIP"/></a>
  <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.2/BlankSound-0.2-linux-x64.tar.gz"><img width="32%" src="screenshots/download-linux.svg" alt="Скачать BlankSound · Linux · x64 · tar.gz"/></a>
</p>

<a href="https://github.com/tbhworld/BlankSound/tree/stats"><img width="100%" src="https://raw.githubusercontent.com/tbhworld/BlankSound/stats/downloads-ru.svg" alt="Загрузки приложения по платформам, звёзды и форки"/></a>

<p align="center"><sub>Скачивания архивов всех стабильных версий · <a href="https://github.com/tbhworld/BlankSound/actions/workflows/readme-stats.yml">Обновление каждые 3 часа</a> · <a href="https://github.com/tbhworld/BlankSound/releases/download/v0.2/SHA256SUMS.txt">SHA-256</a></sub></p>

**Новое в 0.2** · Вращайте семь 3D-моделей наушников и выбирайте цвет для каждой. Переключайте шумоподавление и прозрачность, настраивайте эквалайзер и сравнивайте **36 пресетов «Студии»** со своим вариантом звучания. Попробуйте **Hi-Fi** на каждый день, **Velvet** для мягкого вокала или **Crystal** для детализации.

![Тёмная тема «Студии» на Mac с пресетом Crystal в деморежиме](screenshots/graphite.png)

## Первый запуск

| Система | Скачать | Первый запуск |
|---|---|---|
| **macOS 15+** · Apple Silicon | [Скачать ZIP](https://github.com/tbhworld/BlankSound/releases/download/v0.2/BlankSound-0.2-macos-arm64.zip) | Перенесите `BlankSound.app` в папку программ с правом записи. Сборка с локальной подписью, без нотариального заверения Apple. |
| **Windows** · x64 | [Скачать ZIP](https://github.com/tbhworld/BlankSound/releases/download/v0.2/BlankSound-0.2-windows-x64.zip) | Распакуйте всю папку и откройте `BlankSound.exe`. Экспериментальная сборка без подписи. |
| **Linux** · x64, glibc | [Скачать tar.gz](https://github.com/tbhworld/BlankSound/releases/download/v0.2/BlankSound-0.2-linux-x64.tar.gz) | Распакуйте архив и выполните `./blanksound` из папки приложения. Экспериментальная сборка. |

**На Mac** выберите наушники в настройках звука, откройте «Студию», выберите Hi-Fi и включите обработку. Разрешите доступ к системному звуку для обработки и к Bluetooth для управления наушниками. После смены устройства вывода включите обработку заново.

**На Windows и Linux** выберите выход в разделе «Аудио» и откройте файл WAV, FLAC или MP3. Для настройки самих наушников выполните сопряжение в системе и выберите «Наушники» → «Обновить» → «Подключить». На Linux для этого нужны `bluetoothctl` и `sdptool` из BlueZ.

На Mac язык меняется в «Настройках», на Windows и Linux кнопки RU и EN находятся сверху. Выбор сохраняется. Системные диалоги и команды macOS могут следовать языку системы.

## Внешний вид наушников

Поверните наушники мышью, двойным щелчком верните исходный ракурс. Цвет выбирается под изображением и сохраняется на компьютере для каждой модели отдельно. Формы и оттенки приблизительные. На Mac в деморежиме нажмите на название наушников, чтобы сменить модель. На Windows и Linux без подключения остановите воспроизведение и откройте «Наушники» → «Профиль Студии». Выбор профиля также меняет модель для AutoEQ.

## Два эквалайзера

В разделе «Звук» на Mac настройки Sony сначала попадают в черновик. Для записи в наушники нажмите «Применить». В новом клиенте за это отвечает раздел «Наушники».

В «Студии» изменения слышны сразу при работающей обработке. При переключении на «Оригинал» сохраняются лимитер и настройки Sony. Для сравнения двух своих вариантов используйте банки A и B.

**Учитывать эквалайзер Sony** по умолчанию выключено. Переключатель находится в «Студии» → «Основной» → Sony на Mac и в «Студии» → «Эквалайзер» на Windows и Linux. При смене пресетов и банков A/B, правке полос или повторном подключении наушников выбор сохраняется. Сам эквалайзер наушников продолжает работать.

**Прямой EQ** включён по умолчанию. Откройте «Студия» → Pro → EQ на Mac или «Студия» → «Эквалайзер» на Windows и Linux. Когда переключатель включён, автоматическая компенсация Sony оставляет десять полос графического эквалайзера без изменений. При выключенном учёте Sony «Прямой EQ» не меняет звучание.

![Прямой EQ в тестовой сборке для Mac](screenshots/eq-ru.png)

## Отличия платформ

На Mac доступны системный звук, микшер по приложениям, Sound ID, помощник, горячие клавиши и виджет. Закройте предыдущую копию BlankSound перед запуском новой. При первом запуске macOS может повторно запросить доступ к Bluetooth и системному звуку.

Для звука других программ на Windows нужен отдельный виртуальный кабель, на Linux нужны pactl и PulseAudio или pipewire-pulse. Маршрут задаётся вручную. [Пошаговая инструкция](desktop/Start.txt).

## Обновления и конфиденциальность

Версия 0.1 обновляется до 0.2 через приложение. Если в вашей сборке нет проверки обновлений, установите 0.2 вручную. По умолчанию BlankSound проверяет GitHub Releases после запуска и каждые 12 часов. Приложение проверяет подпись Ed25519, загружает новую сборку и сверяет SHA-256. **Вы сами решаете, когда перезапустить приложение.** Сохраните имя `BlankSound.app` на Mac или папки `BlankSound` на Windows и Linux. Для установки нужны права на запись в родительскую папку.

Ручная проверка и отключение автообновлений доступны в «Настройках» на Mac или по кнопке **↻ 0.2** на Windows и Linux. Звук обрабатывается локально. При проверке обновлений GitHub получает номер версии приложения. Аудио, история прослушивания и Bluetooth-адреса остаются на компьютере.

## Совместимость

Проект независим от Sony. В коде описаны MDR-1000X, WH-1000XM2–XM6 и WH-1000XX. Набор функций зависит от прошивки. Для WH-1000XX нет профиля AutoEQ. На реальных XM5 ранее проверялась версия для Mac. Воспроизведение и Bluetooth на Windows и Linux требуют проверки на целевых системах.

[Сборка и тестирование](README.md#build-from-source) · [Компоненты macOS](macos/Resources/Notices.txt) · [Компоненты Windows и Linux](desktop/app/Notices.txt)

Лицензии сторонних компонентов указаны отдельно. Общая лицензия для собственного кода BlankSound пока не выбрана.
