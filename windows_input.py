"""Read Windows Precision Touchpad HID reports without installing a driver."""

import ctypes as c
from ctypes import wintypes as w
from dataclasses import dataclass
from hashlib import sha256
from threading import Event
from time import monotonic

from PySide6.QtCore import QAbstractNativeEventFilter
from PySide6.QtGui import QGuiApplication, QWindow

from actions import action_for
from gesture import EdgeSwipe, Mode
from windows_actions import WindowsCommands

DIGITIZER, TOUCHPAD, DESKTOP, BUTTON = 0x0D, 0x05, 0x01, 0x09
X, Y, ID, TIP, CONFIDENCE, COUNT = 0x30, 0x31, 0x51, 0x42, 0x47, 0x54
HID_SUCCESS, HID_INPUT = 0x00110000, 0
RIM_HID, RID_INPUT = 2, 0x10000003
RIDI_PREPARSED_DATA, RIDI_DEVICE_NAME = 0x20000005, 0x20000007
RIDEV_INPUTSINK, RIDEV_DEVNOTIFY = 0x100, 0x2000
WM_INPUT_DEVICE_CHANGE, WM_INPUT, GIDC_REMOVAL = 0x00FE, 0x00FF, 2
UINT_FAILURE = 0xFFFFFFFF
U16, PU16, PU32 = c.c_uint16, c.POINTER(c.c_uint16), c.POINTER(w.UINT)


class DeviceListEntry(c.Structure):
    _fields_ = [("handle", w.HANDLE), ("kind", w.DWORD)]


class Registration(c.Structure):
    _fields_ = [
        ("page", U16), ("usage", U16), ("flags", w.DWORD), ("window", w.HWND)
    ]


class RawHeader(c.Structure):
    _fields_ = [
        ("kind", w.DWORD), ("size", w.DWORD), ("device", w.HANDLE), ("flags", w.WPARAM)
    ]


class RawHid(c.Structure):
    _fields_ = [("header", RawHeader), ("report_size", w.DWORD), ("report_count", w.DWORD)]


class HidCaps(c.Structure):
    _fields_ = [
        ("usage", U16), ("page", U16), ("input_size", U16),
        ("output_size", U16), ("feature_size", U16), ("reserved", U16 * 17),
        ("link_count", U16), ("input_buttons", U16), ("input_values", U16),
        ("input_indices", U16), ("output_buttons", U16), ("output_values", U16),
        ("output_indices", U16), ("feature_buttons", U16), ("feature_values", U16),
        ("feature_indices", U16),
    ]


class ValueCaps(c.Structure):
    _fields_ = [
        ("page", U16), ("report", c.c_ubyte), ("alias", c.c_ubyte),
        ("bits", U16), ("link", U16), ("link_usage", U16), ("link_page", U16),
        ("is_range", c.c_ubyte), ("string_range", c.c_ubyte),
        ("designator_range", c.c_ubyte), ("absolute", c.c_ubyte),
        ("null", c.c_ubyte), ("reserved", c.c_ubyte), ("bit_size", U16),
        ("report_count", U16), ("reserved2", U16 * 5), ("unit_exponent", w.ULONG),
        ("units", w.ULONG), ("minimum", w.LONG), ("maximum", w.LONG),
        ("physical_minimum", w.LONG), ("physical_maximum", w.LONG),
        ("usage_fields", U16 * 8),
    ]

    def has_usage(self, usage):
        first, last = self.usage_fields[:2]
        return first <= usage <= last if self.is_range else first == usage


def bind(library, name, result, *arguments):
    function = getattr(library, name)
    function.restype = result
    function.argtypes = arguments
    return function


user32 = c.WinDLL("user32", use_last_error=True)
hid = c.WinDLL("hid")
device_list = bind(user32, "GetRawInputDeviceList", w.UINT, c.c_void_p, PU32, w.UINT)
device_info = bind(user32, "GetRawInputDeviceInfoW", w.UINT,
                   w.HANDLE, w.UINT, c.c_void_p, PU32)
register = bind(user32, "RegisterRawInputDevices", w.BOOL, c.c_void_p, w.UINT, w.UINT)
raw_data = bind(user32, "GetRawInputData", w.UINT,
                w.HANDLE, w.UINT, c.c_void_p, PU32, w.UINT)
get_caps = bind(hid, "HidP_GetCaps", w.LONG, c.c_void_p, c.POINTER(HidCaps))
get_values = bind(hid, "HidP_GetValueCaps", w.LONG, c.c_int, c.POINTER(ValueCaps),
                  PU16, c.c_void_p)
get_usage = bind(hid, "HidP_GetUsageValue", w.LONG, c.c_int, U16, U16, U16,
                 PU32, c.c_void_p, c.c_char_p, w.ULONG)
get_buttons = bind(hid, "HidP_GetUsages", w.LONG, c.c_int, U16, U16,
                   PU16, PU32, c.c_void_p, c.c_char_p, w.ULONG)


def buffer_for(handle, command):
    length = w.UINT()
    if device_info(handle, command, None, c.byref(length)) == UINT_FAILURE or not length.value:
        raise c.WinError(c.get_last_error())
    buffer = (c.create_unicode_buffer if command == RIDI_DEVICE_NAME else c.create_string_buffer)(
        length.value
    )
    if device_info(handle, command, buffer, c.byref(length)) == UINT_FAILURE:
        raise c.WinError(c.get_last_error())
    return buffer


@dataclass(frozen=True)
class Axis:
    min: int
    max: int


class Descriptor:
    def __init__(self, handle):
        self.data = buffer_for(handle, RIDI_PREPARSED_DATA)
        caps = HidCaps()
        if get_caps(self.data, c.byref(caps)) != HID_SUCCESS:
            raise ValueError("Invalid HID descriptor")
        if (caps.page, caps.usage) != (DIGITIZER, TOUCHPAD) or not caps.input_values:
            raise ValueError("Not a Precision Touchpad")
        values = (ValueCaps * caps.input_values)()
        length = U16(len(values))
        if get_values(HID_INPUT, values, c.byref(length), self.data) != HID_SUCCESS:
            raise ValueError("Cannot read touchpad fields")
        self.layouts = {}
        fields = values[:length.value]
        for field in fields:
            if field.page != DIGITIZER or not field.has_usage(ID):
                continue
            axes = []
            for usage in (X, Y):
                axis = next((candidate for candidate in fields
                             if candidate.page == DESKTOP
                             and (candidate.report, candidate.link) == (field.report, field.link)
                             and candidate.has_usage(usage)), None)
                if axis is None or axis.maximum <= axis.minimum:
                    break
                axes.append(Axis(axis.minimum, axis.maximum))
            if len(axes) == 2:
                self.layouts.setdefault(field.report, {})[field.link] = tuple(axes)
        if not self.layouts:
            raise ValueError("No Precision Touchpad contact coordinates")

    def value(self, page, link, usage, report):
        result = w.UINT()
        status = get_usage(HID_INPUT, page, link, usage, c.byref(result),
                           self.data, report, len(report))
        return result.value if status == HID_SUCCESS else None

    def buttons(self, page, link, report):
        buttons = (U16 * 32)()
        length = w.UINT(len(buttons))
        status = get_buttons(HID_INPUT, page, link, buttons, c.byref(length),
                             self.data, report, len(report))
        return buttons[:length.value] if status == HID_SUCCESS else ()

    def parse(self, report):
        layout = self.layouts.get(report[0])
        if not layout:
            return None
        count = self.value(DIGITIZER, 0, COUNT, report)
        if count is None or count > 32:
            return None
        contacts = []
        for link, axes in sorted(layout.items()):
            key = self.value(DIGITIZER, link, ID, report)
            if key is None:
                continue
            buttons = self.buttons(DIGITIZER, link, report)
            point = None
            if TIP in buttons:
                x = self.value(DESKTOP, link, X, report)
                y = self.value(DESKTOP, link, Y, report)
                if x is not None and y is not None:
                    # Raw usage values are unsigned; the descriptor defines signed axes.
                    x, y = (c.c_int32(raw).value if axis.min < 0 else raw
                            for raw, axis in zip((x, y), axes))
                    point = key, x, y
            contacts.append((point, axes, TIP in buttons and CONFIDENCE not in buttons))
        return count, contacts, bool(self.buttons(BUTTON, 0, report))


@dataclass(frozen=True)
class Pad:
    path: str
    name: str
    identity: str
    instance: str
    handle: int
    descriptor: Descriptor


class WindowsReader:
    def __init__(self, source, pad, settings, control):
        self.source = source
        self.pad = pad
        self.settings = settings
        self.control = control
        self.connected = False
        self.lost = False
        self.error = source.error
        self.snapshot = None
        self.stop_event = Event()
        self.commands = WindowsCommands(self.report)
        self.swipe = None
        self.points = []
        self.pending = []
        self.expected = 0
        self.blocked = False
        self.waiting_for_release = True
        self.active = False

    def start(self):
        if self.error:
            return
        self.active = self.connected = True
        self.source.session = self
        if self.control:
            self.commands.start()

    def report(self, message):
        self.error = message

    def stop(self):
        self.stop_event.set()
        self.connected = self.active = False
        self.commands.stop()
        if self.source.session is self:
            self.source.session = None

    def is_alive(self):
        return self.active or self.commands.is_alive()

    def join(self):
        if self.commands.ident is not None:
            self.commands.join()

    def tick(self):
        if self.swipe and self.swipe.deadline is not None and monotonic() >= self.swipe.deadline:
            self.swipe.expire(monotonic())
            self.publish()

    def feed(self, packet):
        count, contacts, blocked = packet
        if count:
            self.expected = count
            self.pending = []
            self.blocked = blocked
        elif self.expected == 0:
            self.update([], blocked)
            return
        self.pending.extend(contacts[:self.expected - len(self.pending)])
        self.blocked = self.blocked or blocked
        if len(self.pending) == self.expected:
            self.expected = 0
            self.update(self.pending, self.blocked)
            self.pending = []

    def update(self, contacts, blocked):
        active = [(point, axes) for point, axes, _ in contacts if point is not None]
        if self.waiting_for_release:
            # Selection can happen during a touch or click. Begin with an idle report.
            self.waiting_for_release = bool(active) or blocked
            if self.waiting_for_release:
                return
        if not self.swipe:
            if not active:
                return
            self.swipe = EdgeSwipe(*active[0][1], self.settings["zones"])
        if active and self.swipe.mode == Mode.IDLE:
            self.swipe.x_axis, self.swipe.y_axis = active[0][1]
        points = [point for point, _ in active]
        update = self.swipe.update(points, blocked or any(palm for _, _, palm in contacts))
        if update:
            zone = self.swipe.zones[self.swipe.edge]
            self.swipe.result, value = action_for(zone, *update)
            if self.control:
                continuous = zone["action"] in ("volume", "brightness") and not zone["stepped"]
                self.commands.submit(zone["action"], value, continuous)
        self.points = active
        self.publish()

    def publish(self):
        swipe = self.swipe
        points = []
        for (key, x, y), _ in self.points:
            px, py = swipe.normalize(x, y)
            points.append(dict(key=key, x=px, y=py, rawX=x, rawY=y))
        self.snapshot = dict(
            points=points, edge=swipe.edge, status=swipe.status, result=swipe.result,
            active=swipe.mode == Mode.CONSUME and swipe.level is not None,
        )


class WindowsInput(QAbstractNativeEventFilter):
    def __init__(self):
        super().__init__()
        self.session = None
        self.error = ""
        self.window = QWindow()
        hwnd = int(self.window.winId())
        request = Registration(DIGITIZER, TOUCHPAD, RIDEV_INPUTSINK | RIDEV_DEVNOTIFY, hwnd)
        if not register(c.byref(request), 1, c.sizeof(request)):
            self.error = f"Не удалось получить ввод Windows. {c.WinError(c.get_last_error())}"
        QGuiApplication.instance().installNativeEventFilter(self)

    def discover(self):
        count = w.UINT()
        entry_size = c.sizeof(DeviceListEntry)
        # The list can grow between the two calls when a device is plugged in.
        for _ in range(3):
            if device_list(None, c.byref(count), entry_size) == UINT_FAILURE:
                return
            entries = (DeviceListEntry * count.value)()
            actual = device_list(entries, c.byref(count), entry_size)
            if actual != UINT_FAILURE:
                break
        else:
            return
        for entry in entries[:actual]:
            if entry.kind != RIM_HID or not entry.handle:
                continue
            try:
                descriptor = Descriptor(entry.handle)
                path = buffer_for(entry.handle, RIDI_DEVICE_NAME).value
            except (OSError, ValueError):
                continue
            identity = sha256(path.casefold().encode()).hexdigest()
            yield Pad(path, f"Precision Touchpad · {identity[:4].upper()}",
                      identity, str(entry.handle), entry.handle, descriptor)

    def reader(self, pad, settings, control):
        return WindowsReader(self, pad, settings, control)

    def nativeEventFilter(self, event_type, message):
        session = self.session
        if not session or bytes(event_type) != b"windows_generic_MSG":
            return False, 0
        msg = w.MSG.from_address(int(message))
        if (msg.message == WM_INPUT_DEVICE_CHANGE and msg.wParam == GIDC_REMOVAL
                and msg.lParam == session.pad.handle):
            session.lost = True
            session.error = "Тачпад отключён. Обновите список устройств."
            session.connected = session.active = False
            session.commands.stop()
            self.session = None
        elif msg.message == WM_INPUT:
            self.read_raw_input(msg.lParam, session)
        # Let Qt/DefWindowProc perform the WM_INPUT cleanup.
        return False, 0

    def read_raw_input(self, raw_handle, session):
        size = w.UINT()
        header_size = c.sizeof(RawHeader)
        if raw_data(raw_handle, RID_INPUT, None, c.byref(size), header_size) != 0:
            return
        offset = c.sizeof(RawHid)
        if not offset <= size.value <= 65536:
            return
        buffer = c.create_string_buffer(size.value)
        actual = raw_data(raw_handle, RID_INPUT, buffer, c.byref(size), header_size)
        if not offset <= actual <= len(buffer):
            return
        data = RawHid.from_buffer(buffer)
        if data.header.kind != RIM_HID or data.header.device != session.pad.handle:
            return
        if not data.report_size or offset + data.report_count * data.report_size > actual:
            return
        for index in range(data.report_count):
            start = offset + index * data.report_size
            report = bytes(buffer[start:start + data.report_size])
            parsed = session.pad.descriptor.parse(report)
            if parsed is not None:
                session.feed(parsed)
