"""Windows implementations of the desktop actions used by the gesture engine."""

import pythoncom
import win32api
import win32con
from pycaw.pycaw import AudioUtilities
from win32com.client import GetObject

from actions import Commands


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

    def perform(self, action, value):
        try:
            if action == "volume":
                endpoint = AudioUtilities.GetSpeakers().EndpointVolume
                current = round(endpoint.GetMasterVolumeLevelScalar() * 100)
                endpoint.SetMasterVolumeLevelScalar(target_level(value, current) / 100, None)
            elif action == "brightness":
                self.set_brightness(value)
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

    def set_brightness(self, value):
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
            wanted = target_level(value, state.CurrentBrightness)
            # WMI accepts only the levels reported by this built-in display.
            level = min(state.Level, key=lambda supported: abs(supported - wanted))
            call = monitor.Methods_("WmiSetBrightness").InParameters.SpawnInstance_()
            call.Timeout = 0
            call.Brightness = level
            if monitor.ExecMethod_("WmiSetBrightness", call).ReturnValue:
                raise RuntimeError("Не удалось изменить яркость экрана.")
            return
        raise RuntimeError("Экран не поддерживает управление яркостью через WMI.")
