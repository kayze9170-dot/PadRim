"""English UI strings. Russian source text is also used by the Linux CLI."""

import re

ENGLISH = {
    "Правый край": "Right edge",
    "Левый край": "Left edge",
    "Нижний край": "Bottom edge",
    "Верхний край": "Top edge",
    "Отключено": "Disabled",
    "Громкость": "Volume",
    "Яркость": "Brightness",
    "Переключение треков": "Skip tracks",
    "Следующий трек": "Next track",
    "Предыдущий трек": "Previous track",
    "Пуск / пауза": "Play / pause",
    "Ожидание касания": "Waiting for touch",
    "Сохранение…": "Saving…",
    "После закрытия — в фоне": "Runs in the background after closing",
    "Настройки сохранены": "Settings saved",
    "Устройство недоступно": "Device unavailable",
    "Подключение…": "Connecting…",
    "Не удалось сохранить тему": "Could not save the theme",
    "Не удалось сохранить язык": "Could not save the language",
    "Тачпад": "Touchpad",
    "Выберите тачпад": "Select a touchpad",
    "Выберите тачпад.": "Select a touchpad.",
    "Нет тачпада": "No touchpad",
    "Обновить список устройств": "Refresh device list",
    "Обновить": "Refresh",
    "Диагностика": "Diagnostics",
    "Управление": "Controls",
    "Тема оформления": "Appearance",
    "Системная": "System",
    "Светлая": "Light",
    "Тёмная": "Dark",
    "Карта жестов": "Gesture map",
    "Подключён": "Connected",
    "Нет связи": "Disconnected",
    "Координата X": "X coordinate",
    "Координата Y": "Y coordinate",
    "Подавлять курсор": "Suppress cursor",
    "Экспериментальная функция · только в режиме управления": "Experimental · Controls mode only",
    "Автозапуск": "Start at login",
    "При входе без окна": "Runs in the background at login",
    "Запуск вручную": "Manual launch",
    "После «Применить» жесты работают при входе и после закрытия окна.\nДля правила доступа к тачпаду потребуется подтверждение администратора.":
        "Apply to enable gestures at login and after closing the window.\nThe touchpad access rule needs administrator approval.",
    "Есть изменения": "Unsaved changes",
    "Сбросить": "Reset",
    "Применить": "Apply",
    "Готово": "Done",
    "Действие": "Action",
    "Ширина зоны": "Zone width",
    "Порог движения": "Movement threshold",
    "Время распознавания": "Recognition timeout",
    " мс": " ms",
    "Пошаговый режим": "Step mode",
    "Шаг": "Step",
    "Инверсия направления": "Reverse direction",
    "Ошибка чтения настроек. Загружены стандартные значения.": "Could not read settings. Loaded defaults.",
    "Подключите тачпад и нажмите «Обновить».": "Connect a touchpad and click Refresh.",
    "Запустите PadRim от обычного пользователя.": "Run PadRim as a regular user.",
    "Тачпад отключён. Обновите список устройств.": "Touchpad disconnected. Refresh the device list.",
    "Устройство изменилось. Выберите тачпад заново.": "The device changed. Select it again.",
    "Нет доступа к /dev/uinput. Отключите подавление курсора.": "Cannot access /dev/uinput. Turn off cursor suppression.",
    "Потеря событий. Нажмите «Обновить».": "Input events were lost. Click Refresh.",
    "Откройте проигрыватель с поддержкой MPRIS.": "Open an MPRIS-compatible media player.",
    "Время распознавания истекло": "Recognition timed out",
    "Недостаточное движение": "Too little movement",
    "Несколько пальцев": "Multiple fingers",
    "Кнопка или мультитач": "Button or multitouch",
    "Нет координат": "No coordinates",
    "Вне активных зон": "Outside active zones",
    "Ожидание движения": "Waiting for movement",
    "Смена касания": "Contact changed",
    "Движение поперёк зоны": "Movement across the zone",
    "Доступ не подтверждён. Проверьте права и повторите попытку.": "Access was not approved. Check permissions and retry.",
    "Уже существует сторонняя служба padrim.service.": "An existing padrim.service belongs to another installation.",
    "Выберите тачпад и обновите список устройств.": "Select a touchpad and refresh the device list.",
    "Тачпад недоступен. Обновите список устройств.": "Touchpad unavailable. Refresh the device list.",
    "Не удалось изменить яркость экрана.": "Could not change display brightness.",
    "Экран не поддерживает управление яркостью через WMI.": "This display does not support WMI brightness control.",
}

PREFIXES = {
    "Пальцев   ": "Fingers   ",
    "Палец ": "Finger ",
    "Распознано ": "Recognized ",
    "Порог ": "Threshold ",
    "Громкость  ": "Volume  ",
    "Яркость  ": "Brightness  ",
    "Не удалось сохранить настройки. ": "Could not save settings. ",
    "Не удалось получить ввод Windows. ": "Could not register for Windows touchpad input. ",
}


def english_text(text):
    if text in ENGLISH:
        return ENGLISH[text]
    for native, english in PREFIXES.items():
        if text.startswith(native):
            return english + english_text(text[len(native):])
    match = re.fullmatch(r"Для доступа выполните в терминале (.+) и нажмите «Обновить»\.", text)
    if match:
        return f"To grant access, run {match[1]} in a terminal and click Refresh."
    return text
