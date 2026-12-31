"""PadRim desktop settings and live touchpad diagnostics."""

import json
import os
import sys
import subprocess
from pathlib import Path
from threading import Thread
from tempfile import NamedTemporaryFile

from PySide6.QtCore import (
    QLockFile, QMetaObject, QObject, QSettings, Qt, QTimer, Signal, Slot,
    qInstallMessageHandler,
)
from PySide6.QtGui import QGuiApplication, QIcon
from PySide6.QtQml import QQmlApplicationEngine

from gesture import defaults
from locale_text import english_text
from settings import CONFIG, validate

WINDOWS = sys.platform == "win32"
if WINDOWS:
    from hashlib import sha256

    from PySide6.QtNetwork import QLocalServer, QLocalSocket
    from PySide6.QtWidgets import QApplication, QMenu, QSystemTrayIcon

    import windows_startup
    from windows_input import WindowsInput
else:
    import fcntl
    import autostart
    from reader import Reader
    from touchpad import discover
    if sys.version_info < (3, 11):
        import tomli as toml
    else:
        import tomllib as toml

THEME = Path.home() / ".local/state/omarchy/current/theme/colors.toml"
THEME_PREFERENCES = ("system", "light", "dark")


def save(data, configure=None):
    validate(data)
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    file = NamedTemporaryFile("w", dir=CONFIG.parent, delete=False)
    staged = Path(file.name)
    try:
        with file:
            json.dump(data, file, indent=2, ensure_ascii=False)
        if configure is not None:
            configure()
        staged.replace(CONFIG)
    finally:
        staged.unlink(missing_ok=True)


def palette():
    if WINDOWS:
        return {}
    try:
        return toml.loads(THEME.read_text())
    except (OSError, ValueError):
        return {}


class Backend(QObject):
    frame = Signal("QVariantMap")
    state = Signal(bool, str)
    colors = Signal("QVariantMap")
    disconnected = Signal()
    saved = Signal(str, bool)
    saving = False
    save_thread = None

    def __init__(self):
        super().__init__()
        self.reader = None
        self.last = None
        self.last_event = None
        self.last_state = None
        self.devices = []
        self.pending = None
        self.windows_input = WindowsInput() if WINDOWS else None
        self.background_settings = None
        self.background_retry = QTimer(self, interval=2000)
        self.background_retry.timeout.connect(self.connect_background_reader)
        self.ui_settings = QSettings(
            str(CONFIG.with_name("ui.ini")), QSettings.Format.IniFormat, self
        )
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.poll)
        self.timer.start(17)
        self.theme_timer = QTimer(self)
        self.theme_timer.timeout.connect(self.refresh_theme)
        self.theme_timer.start(1500)
        self.theme = None

    @Slot()
    def refresh_theme(self):
        current = palette()
        if not current.get("mode"):
            if QGuiApplication.styleHints().colorScheme() == Qt.ColorScheme.Light:
                current["mode"] = "light"
        if current != self.theme:
            self.theme = current
            self.colors.emit(current)

    @Slot(result=str)
    def loadThemePreference(self):
        preference = self.ui_settings.value("theme", "system", type=str)
        return preference if preference in THEME_PREFERENCES else "system"

    @Slot(str, result=bool)
    def saveThemePreference(self, preference):
        if preference not in THEME_PREFERENCES:
            return False
        self.ui_settings.setValue("theme", preference)
        self.ui_settings.sync()
        return self.ui_settings.status() == QSettings.Status.NoError

    @Slot(result=str)
    def loadLanguage(self):
        return "en" if self.ui_settings.value("language", "ru", type=str) == "en" else "ru"

    @Slot(str, result=bool)
    def saveLanguage(self, language):
        if language not in ("ru", "en"):
            return False
        self.ui_settings.setValue("language", language)
        self.ui_settings.sync()
        return self.ui_settings.status() == QSettings.Status.NoError

    @Slot(str, result=str)
    def englishText(self, text):
        return english_text(text)

    @Slot(result=bool)
    def supportsLinuxOptions(self):
        return not WINDOWS

    @Slot(result="QVariantMap")
    def initial(self):
        return dict(zones=defaults(), exclusive=False)

    @Slot(result="QVariantMap")
    def load(self):
        try:
            return validate(json.loads(CONFIG.read_text()))
        except FileNotFoundError:
            return self.initial()
        except (OSError, ValueError, TypeError, KeyError, AttributeError):
            return dict(
                self.initial(),
                warning="Ошибка чтения настроек. Загружены стандартные значения.",
            )

    @Slot(result=bool)
    def startupEnabled(self):
        try:
            return windows_startup.enabled() if WINDOWS else autostart.enabled()
        except OSError:
            return False

    def background_enabled(self):
        enabled = self.load().get("background")
        return (not WINDOWS and self.startupEnabled()) if enabled is None else enabled

    @Slot(result=bool)
    def keepRunning(self):
        if not WINDOWS or "--smoke-test" in sys.argv:
            return False
        settings = self.load()
        if not settings.get("background"):
            return False
        self.enter_background(settings)
        return True

    def enter_background(self, settings):
        self.close()
        self.background_settings = settings
        self.connect_background_reader()
        self.background_retry.start()

    def leave_background(self):
        self.background_retry.stop()
        self.background_settings = None

    def connect_background_reader(self):
        if self.pending or (self.reader and not self.reader.stop_event.is_set()):
            return
        settings = self.background_settings
        identity = settings.get("identity")
        if not identity:
            return
        pads = [pad for pad in self.windows_input.discover() if pad.identity == identity]
        if len(pads) == 1:
            self.pending = pads[0], settings, True

    def configure_startup(self, wanted, data):
        background = data.get("background", False)
        if WINDOWS:
            if (wanted or background) and not data.get("identity"):
                raise ValueError("Выберите тачпад.")
            if wanted or self.startupEnabled():
                windows_startup.configure(wanted)
        elif wanted or background or self.background_enabled() or self.startupEnabled():
            autostart.configure(wanted, data, background=background)

    @Slot(str, bool)
    def apply(self, settings, wanted):
        if self.saving:
            return
        self.saving = True

        def commit():
            message = ""
            try:
                data = validate(json.loads(settings))
                save(data, lambda: self.configure_startup(wanted, data))
            except (
                OSError,
                ValueError,
                TypeError,
                KeyError,
                RuntimeError,
                subprocess.SubprocessError,
            ) as error:
                message = f"Не удалось сохранить настройки. {error}"
            finally:
                self.saving = False
                self.saved.emit(message, self.startupEnabled())

        self.save_thread = Thread(target=commit, name="PadRim settings", daemon=False)
        self.save_thread.start()

    @Slot(result="QVariantList")
    def scan(self):
        self.devices = list(self.windows_input.discover() if WINDOWS else discover())
        return [
            dict(
                name=pad.name,
                path=str(pad.path),
                identity=pad.identity,
                instance=pad.instance,
            )
            for pad in self.devices
        ]

    @Slot()
    def close(self):
        self.pending = None
        if self.reader:
            self.reader.stop()

    @Slot(int, str, bool)
    def start(self, index, settings, control):
        self.close()
        self.last = self.last_state = None
        if not 0 <= index < len(self.devices):
            self.state.emit(
                False,
                "Выберите тачпад."
                if self.devices
                else "Подключите тачпад и нажмите «Обновить».",
            )
            return
        self.pending = self.devices[index], validate(json.loads(settings)), control
        self.poll()

    def poll(self):
        # Only the newest request may open a device, after the previous grab is gone.
        if self.reader and self.reader.stop_event.is_set():
            if self.reader.is_alive():
                return
            self.reader = None
        if self.pending:
            pad, settings, control = self.pending
            self.pending = None
            if WINDOWS:
                self.reader = self.windows_input.reader(pad, settings, control)
            else:
                self.reader = Reader(pad.path, settings, control, pad)
            self.reader.start()
        if not self.reader:
            return
        if not self.reader.is_alive():
            error = self.reader.error
            lost = self.reader.lost
            self.reader = None
            if self.background_settings is not None:
                return
            if lost:
                self.disconnected.emit()
            self.state.emit(False, error)
            return
        if WINDOWS:
            self.reader.tick()
        if self.background_settings is not None:
            return
        state = self.reader.connected, self.reader.error
        if state != self.last_state:
            self.last_state = state
            self.state.emit(*state)
        snapshot = self.reader.snapshot
        if snapshot and snapshot is not self.last and snapshot != self.last:
            if "--diagnostics" in sys.argv and not self.reader.control:
                event = (snapshot["edge"], snapshot["active"], len(snapshot["points"]))
                if event != self.last_event:
                    print("Gesture", *event, flush=True)
                    self.last_event = event
            self.last = snapshot
            self.frame.emit(snapshot)


def main():
    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    if "--smoke-test" in sys.argv and sys.stderr is not None:
        qInstallMessageHandler(lambda _level, _context, message: print(message, file=sys.stderr))
    app = QApplication(sys.argv) if WINDOWS else QGuiApplication(sys.argv)
    app.setApplicationName("PadRim")
    if not WINDOWS:
        app.setDesktopFileName("padrim")
    app.setWindowIcon(QIcon(str(Path(__file__).parent / "assets" / "padrim.png")))
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", str(CONFIG.parent)))
    runtime.mkdir(parents=True, exist_ok=True)
    if WINDOWS:
        lock = QLockFile(str(runtime / "padrim-win.lock"))
        server_name = "PadRim-" + sha256(str(runtime).casefold().encode()).hexdigest()[:24]
        if not lock.tryLock(0):
            if "--background" not in sys.argv and "--smoke-test" not in sys.argv:
                socket = QLocalSocket()
                socket.connectToServer(server_name)
                socket.waitForConnected(1000)
            return 0
        server = QLocalServer()
        server.setSocketOptions(QLocalServer.SocketOption.UserAccessOption)
        server.listen(server_name)
        return run_window(app, server)
    with (runtime / "padrim-window.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        if "--smoke-test" in sys.argv:
            return run_window(app)
        backend = Backend()
        if autostart.managed() and (backend.startupEnabled() or backend.background_enabled()):
            autostart.systemctl("stop", autostart.UNIT.name)
        try:
            return run_window(app, backend=backend)
        finally:
            if autostart.managed() and backend.background_enabled():
                autostart.systemctl("start", autostart.UNIT.name)


def run_window(app, server=None, backend=None):
    if backend is None:
        backend = Backend()
    hidden = WINDOWS and "--background" in sys.argv and "--smoke-test" not in sys.argv
    engine = QQmlApplicationEngine()
    engine.setInitialProperties({"backend": backend, "startHidden": hidden})
    try:
        engine.load(str(Path(__file__).with_name("Main.qml")))
        if not engine.rootObjects():
            return 1
        window = engine.rootObjects()[0]

        def update_window_icon():
            icon = QIcon(window.property("brandIcon").toLocalFile())
            if not icon.isNull():
                window.setIcon(icon)
                app.setWindowIcon(icon)
                if tray is not None:
                    tray.setIcon(icon)

        tray = None
        if server is not None:
            tray = windows_tray(app, window, backend, server)
        window.brandIconChanged.connect(update_window_icon)
        update_window_icon()
        if hidden:
            backend.enter_background(backend.load())
        if "--smoke-test" in sys.argv:
            if window.icon().isNull():
                print("PadRim could not load its application icon.", file=sys.stderr)
                return 1
            if WINDOWS and backend.windows_input.error:
                print(backend.windows_input.error, file=sys.stderr)
                return 1
            QTimer.singleShot(500, app.quit)
        return app.exec()
    finally:
        backend.close()
        if backend.reader:
            backend.reader.join()
        if backend.save_thread:
            backend.save_thread.join()


def windows_tray(app, window, backend, server):
    tray = QSystemTrayIcon(app.windowIcon(), app)
    tray.setToolTip("PadRim")
    menu = QMenu()

    def show_window():
        if not window.isVisible():
            backend.leave_background()
            QMetaObject.invokeMethod(window, "resumeDiagnostics")
            window.show()
        elif window.visibility() == window.Visibility.Minimized:
            window.showNormal()
        window.raise_()
        window.requestActivate()

    def handle_connections():
        while server.hasPendingConnections():
            connection = server.nextPendingConnection()
            connection.disconnectFromServer()
            connection.deleteLater()
        show_window()

    open_action = menu.addAction("Открыть PadRim", show_window)
    exit_action = menu.addAction("Выход", lambda: app.exit(0))

    def translate_menu():
        english = backend.loadLanguage() == "en"
        open_action.setText("Open PadRim" if english else "Открыть PadRim")
        exit_action.setText("Exit" if english else "Выход")

    menu.aboutToShow.connect(translate_menu)
    tray.setContextMenu(menu)
    tray.activated.connect(
        lambda reason: show_window() if reason == QSystemTrayIcon.ActivationReason.Trigger else None
    )
    server.newConnection.connect(handle_connections)
    tray.menu = menu
    tray.show()
    return tray


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        if "--smoke-test" not in sys.argv:
            raise
        if sys.stderr is not None:
            import traceback

            traceback.print_exc()
        sys.exit(1)
