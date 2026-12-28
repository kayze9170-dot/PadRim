"""Windows implementations of the desktop actions used by the gesture engine."""

import pythoncom
import win32api
import win32con
from pycaw.pycaw import AudioUtilities
from win32com.client import GetObject

from actions import Commands, bounded
import win32gui
import win32process


def target_level(value, current=0):
    relative = value.startswith(("+", "-"))
    return max(0, min(100, int(value.removesuffix("%")) + (current if relative else 0)))


class WindowsCommands(Commands):
    def __init__(self, report):
        super().__init__(report)
        self.wmi = None

    def run(self):
        pythoncom.CoInitialize()
        try:
            super().run()
        finally:
            self.wmi = None
            pythoncom.CoUninitialize()

    def perform(self, action, value, bounds=(0, 100)):
        try:
            if action == "mic":
                endpoint = AudioUtilities.GetMicrophone().EndpointVolume
                endpoint.SetMute(not endpoint.GetMute(), None)
            elif action == "appVolume":
                _, pid = win32process.GetWindowThreadProcessId(win32gui.GetForegroundWindow())
                matches = [s for s in AudioUtilities.GetAllSessions() if pid and s.ProcessId == pid]
                if not matches:
                    raise RuntimeError("У активного окна нет звукового потока.")
                for session in matches:
                    volume = session.SimpleAudioVolume
                    current = round(volume.GetMasterVolume() * 100)
                    volume.SetMasterVolume(bounded(value, current, bounds) / 100, None)
            elif action == "volume":
                endpoint = AudioUtilities.GetSpeakers().EndpointVolume
                current = round(endpoint.GetMasterVolumeLevelScalar() * 100)
                endpoint.SetMasterVolumeLevelScalar(bounded(value, current, bounds) / 100, None)
            elif action == "brightness":
                self.set_brightness(value, bounds)
            else:
                key = {
                    "Next": win32con.VK_MEDIA_NEXT_TRACK,
                    "Previous": win32con.VK_MEDIA_PREV_TRACK,
                    "PlayPause": win32con.VK_MEDIA_PLAY_PAUSE,
                }[value]
                win32api.keybd_event(key, 0, 0, 0)
                win32api.keybd_event(key, 0, win32con.KEYEVENTF_KEYUP, 0)
        except Exception as error:
            raise RuntimeError(str(error)) from error

    def set_brightness(self, value, bounds):
        if self.wmi is None:
            self.wmi = GetObject(r"winmgmts:root\wmi")
        monitors = self.wmi.ExecQuery("SELECT * FROM WmiMonitorBrightness WHERE Active = TRUE")
        methods = self.wmi.ExecQuery(
            "SELECT * FROM WmiMonitorBrightnessMethods WHERE Active = TRUE"
        )
        levels = {monitor.InstanceName: monitor for monitor in monitors}
        for monitor in methods:
            if monitor.InstanceName not in levels:
                continue
            state = levels[monitor.InstanceName]
            wanted = bounded(value, state.CurrentBrightness, bounds)
            # WMI accepts only the levels reported by this built-in display.
            supported_levels = [n for n in state.Level if bounds[0] <= n <= bounds[1]]
            if not supported_levels:
                raise RuntimeError("Экран не поддерживает уровни в выбранном диапазоне.")
            level = min(supported_levels, key=lambda supported: abs(supported - wanted))
            call = monitor.Methods_("WmiSetBrightness").InParameters.SpawnInstance_()
            call.Timeout = 0
            call.Brightness = level
            if monitor.ExecMethod_("WmiSetBrightness", call).ReturnValue:
                raise RuntimeError("Не удалось изменить яркость экрана.")
            return
        raise RuntimeError("Экран не поддерживает управление яркостью через WMI.")
